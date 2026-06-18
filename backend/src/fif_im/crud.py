from sqlalchemy import and_, exists, select
from sqlalchemy.orm import Session

from .models import Conversation, ConversationMember, Friendship, User


def get_user_by_username(db: Session, username: str) -> User | None:
    return db.scalar(select(User).where(User.username == username))


def are_friends(db: Session, user_id: int, friend_id: int) -> bool:
    stmt = select(
        exists().where(and_(Friendship.user_id == user_id, Friendship.friend_id == friend_id))
    )
    return bool(db.scalar(stmt))


def direct_key(user_a_id: int, user_b_id: int) -> str:
    first, second = sorted((user_a_id, user_b_id))
    return f"{first}:{second}"


def ensure_direct_conversation(db: Session, user_a_id: int, user_b_id: int) -> Conversation:
    key = direct_key(user_a_id, user_b_id)
    conversation = db.scalar(select(Conversation).where(Conversation.direct_key == key))
    if conversation is not None:
        return conversation

    conversation = Conversation(type="direct", direct_key=key)
    db.add(conversation)
    db.flush()
    db.add_all(
        [
            ConversationMember(conversation_id=conversation.id, user_id=user_a_id),
            ConversationMember(conversation_id=conversation.id, user_id=user_b_id),
        ]
    )
    db.flush()
    return conversation


def conversation_member_ids(db: Session, conversation_id: int) -> list[int]:
    return list(
        db.scalars(
            select(ConversationMember.user_id).where(
                ConversationMember.conversation_id == conversation_id
            )
        )
    )

