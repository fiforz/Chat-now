from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..deps import get_current_user, get_db
from ..models import Conversation, ConversationMember, Message, User
from ..schemas import ConversationOut, MessageCreate, MessageOut, UserPublic
from ..services import create_and_dispatch_message, latest_message, require_conversation_member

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

