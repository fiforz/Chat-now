from typing import Annotated
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..deps import get_current_user, get_db
from ..models import Conversation, ConversationMember, Message, User
from ..realtime import manager
from ..schemas import ConversationOut, MarkReadResponse, MessageCreate, MessageOut, OkResponse, UserPublic
from ..services import create_and_dispatch_message, delete_conversation_forever, latest_message, require_conversation_member

router = APIRouter()


def conversation_to_schema(db: Session, conversation: Conversation) -> ConversationOut:
    members = db.scalars(
        select(User)
        .join(ConversationMember, ConversationMember.user_id == User.id)
        .where(ConversationMember.conversation_id == conversation.id)
        .order_by(User.id.asc())
    ).all()
    last = latest_message(db, conversation.id)
    return ConversationOut(
        id=conversation.id,
        type=conversation.type,
        members=[UserPublic.model_validate(user) for user in members],
        last_message=MessageOut.model_validate(last) if last else None,
        created_at=conversation.created_at,
        updated_at=conversation.updated_at,
    )


@router.get("/conversations", response_model=list[ConversationOut])
def list_conversations(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    conversations = db.scalars(
        select(Conversation)
        .join(ConversationMember, ConversationMember.conversation_id == Conversation.id)
        .where(ConversationMember.user_id == current_user.id)
        .order_by(Conversation.updated_at.desc(), Conversation.id.desc())
    ).all()
    return [conversation_to_schema(db, conversation) for conversation in conversations]


@router.get("/conversations/{conversation_id}/messages", response_model=list[MessageOut])
def list_messages(
    conversation_id: int,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    require_conversation_member(db, conversation_id, current_user.id)
    messages = db.scalars(
        select(Message)
        .where(Message.conversation_id == conversation_id)
        .order_by(Message.created_at.asc(), Message.id.asc())
        .limit(100)
    ).all()
    return list(messages)


@router.post("/messages", response_model=MessageOut)
async def send_message(
    body: MessageCreate,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    return await create_and_dispatch_message(db, current_user.id, body)


@router.post("/messages/{message_id}/recall", response_model=MessageOut)
async def recall_message(
    message_id: int,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    message = db.get(Message, message_id)
    if message is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Message not found")
    require_conversation_member(db, message.conversation_id, current_user.id)
    if message.sender_id != current_user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Only sender can recall this message")
    if message.status == "recalled":
        return message

    now = datetime.now(timezone.utc)
    created_at = message.created_at
    if created_at.tzinfo is None:
        created_at = created_at.replace(tzinfo=timezone.utc)
    if now - created_at > timedelta(minutes=2):
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Recall window has expired")

    message.status = "recalled"
    message.message_type = "recalled"
    message.content = "消息已撤回"
    message.attachment_id = None
    db.add(message)
    db.commit()
    db.refresh(message)

    payload = {
        "type": "message_recalled",
        "message": MessageOut.model_validate(message).model_dump(mode="json"),
    }
    for user_id in require_conversation_member(db, message.conversation_id, current_user.id):
        await manager.send_to_user(user_id, payload)
    return message


@router.post("/conversations/{conversation_id}/read", response_model=MarkReadResponse)
async def mark_conversation_read(
    conversation_id: int,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    require_conversation_member(db, conversation_id, current_user.id)
    now = datetime.now(timezone.utc)
    messages = db.scalars(
        select(Message).where(
            Message.conversation_id == conversation_id,
            Message.sender_id != current_user.id,
            Message.read_at.is_(None),
            Message.status != "recalled",
        )
    ).all()
    for message in messages:
        message.read_at = now
        db.add(message)
    db.commit()
    for message in messages:
        db.refresh(message)

    payload = {
        "type": "messages_read",
        "conversation_id": conversation_id,
        "reader_id": current_user.id,
        "message_ids": [message.id for message in messages],
        "read_at": now.isoformat(),
    }
    sender_ids = {message.sender_id for message in messages}
    for user_id in sender_ids:
        await manager.send_to_user(user_id, payload)
    return MarkReadResponse(updated=len(messages), messages=list(messages))


@router.delete("/conversations/{conversation_id}", response_model=OkResponse)
async def delete_conversation(
    conversation_id: int,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    conversation = db.get(Conversation, conversation_id)
    if conversation is None:
        return OkResponse()
    member_ids = require_conversation_member(db, conversation_id, current_user.id)
    delete_conversation_forever(db, conversation)
    db.commit()
    payload = {"type": "conversation_deleted", "conversation_id": conversation_id}
    for user_id in member_ids:
        await manager.send_to_user(user_id, payload)
    return OkResponse()
