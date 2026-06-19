import os
from datetime import datetime, timedelta, timezone
from pathlib import Path

from fastapi import HTTPException, status
from sqlalchemy import desc, select
from sqlalchemy.orm import Session

from .crud import are_friends, conversation_member_ids, ensure_direct_conversation
from .models import Conversation, ConversationMember, Message, UploadedFile
from .realtime import manager
from .schemas import MessageCreate, MessageOut

MESSAGE_RETENTION_DAYS = int(os.getenv("MESSAGE_UPLOAD_RETENTION_DAYS", "7"))


def get_conversation_or_404(db: Session, conversation_id: int) -> Conversation:
    conversation = db.get(Conversation, conversation_id)
    if conversation is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Conversation not found")
    return conversation


def require_conversation_member(db: Session, conversation_id: int, user_id: int) -> list[int]:
    member_ids = conversation_member_ids(db, conversation_id)
    if user_id not in member_ids:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not a conversation member")
    return member_ids


def latest_message(db: Session, conversation_id: int) -> Message | None:
    return db.scalar(
        select(Message)
        .where(Message.conversation_id == conversation_id)
        .order_by(desc(Message.created_at), desc(Message.id))
        .limit(1)
    )


def _delete_asset_file(asset: UploadedFile) -> None:
    try:
        Path(asset.storage_path).unlink(missing_ok=True)
    except OSError:
        pass


def delete_unreferenced_assets(db: Session, attachment_ids: list[int]) -> None:
    for attachment_id in set(attachment_ids):
        remaining = db.scalar(
            select(Message.id).where(Message.attachment_id == attachment_id).limit(1)
        )
        if remaining is not None:
            continue
        asset = db.get(UploadedFile, attachment_id)
        if asset is None:
            continue
        _delete_asset_file(asset)
        db.delete(asset)


def delete_conversation_forever(db: Session, conversation: Conversation) -> list[int]:
    member_ids = conversation_member_ids(db, conversation.id)
    attachment_ids = list(
        db.scalars(
            select(Message.attachment_id).where(
                Message.conversation_id == conversation.id,
                Message.attachment_id.is_not(None),
            )
        )
    )
    db.delete(conversation)
    db.flush()
    delete_unreferenced_assets(db, [item for item in attachment_ids if item is not None])
    return member_ids


def _user_can_reuse_attachment(db: Session, attachment_id: int, user_id: int) -> bool:
    messages = db.scalars(select(Message).where(Message.attachment_id == attachment_id)).all()
    return any(user_id in conversation_member_ids(db, message.conversation_id) for message in messages)


def validate_message_attachment(db: Session, attachment_id: int, sender_id: int) -> UploadedFile:
    attachment = db.get(UploadedFile, attachment_id)
    if attachment is None or attachment.deleted_at is not None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Attachment not found")
    if attachment.owner_id != sender_id and not _user_can_reuse_attachment(db, attachment.id, sender_id):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Attachment owner mismatch")
    if attachment.purpose != "message":
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Invalid attachment purpose")
    now = datetime.now(timezone.utc)
    if attachment.expires_at is not None and attachment.expires_at <= now:
        raise HTTPException(status_code=status.HTTP_410_GONE, detail="Attachment has expired")
    attachment.expires_at = now + timedelta(days=MESSAGE_RETENTION_DAYS)
    db.add(attachment)
    return attachment


async def create_and_dispatch_message(
    db: Session,
    sender_id: int,
    message_in: MessageCreate,
) -> Message:
    if message_in.conversation_id is None and message_in.receiver_id is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="conversation_id or receiver_id is required",
        )
    attachment = None
    if message_in.attachment_id is not None:
        attachment = validate_message_attachment(db, message_in.attachment_id, sender_id)
    content = message_in.content.strip()
    if attachment is None and not content:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="content or attachment_id is required")
    if attachment is not None and not content:
        content = attachment.original_name

    if message_in.conversation_id is not None:
        conversation = get_conversation_or_404(db, message_in.conversation_id)
        member_ids = require_conversation_member(db, conversation.id, sender_id)
    else:
        if message_in.receiver_id == sender_id:
            raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Cannot message yourself")
        if not are_friends(db, sender_id, int(message_in.receiver_id)):
            raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Users are not friends")
        conversation = ensure_direct_conversation(db, sender_id, int(message_in.receiver_id))
        member_ids = conversation_member_ids(db, conversation.id)

    recipient_ids = [user_id for user_id in member_ids if user_id != sender_id]
    delivered_now = any(manager.is_online(user_id) for user_id in recipient_ids)
    now = datetime.now(timezone.utc)

    message = Message(
        conversation_id=conversation.id,
        sender_id=sender_id,
        attachment_id=attachment.id if attachment else None,
        content=content,
        message_type=attachment.file_type if attachment else message_in.message_type,
        status="delivered" if delivered_now else "sent",
        client_message_id=message_in.client_message_id,
        delivered_at=now if delivered_now else None,
    )
    db.add(message)
    db.flush()
    db.refresh(message)
    db.commit()
    db.refresh(message)

    payload = {
        "type": "message",
        "message": MessageOut.model_validate(message).model_dump(mode="json"),
    }
    for user_id in recipient_ids:
        await manager.send_to_user(user_id, payload)
    return message
