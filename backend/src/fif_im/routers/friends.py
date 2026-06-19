from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import and_, or_, select
from sqlalchemy.orm import Session

from ..crud import are_friends, direct_key, ensure_direct_conversation
from ..deps import get_current_user, get_db
from ..models import Conversation, FriendRequest, Friendship, User
from ..realtime import manager
from ..schemas import FriendOut, FriendRemarkUpdate, FriendRequestCreate, FriendRequestOut, OkResponse
from ..services import delete_conversation_forever

router = APIRouter()


@router.post("/requests", response_model=FriendRequestOut, status_code=status.HTTP_201_CREATED)
def create_friend_request(
    body: FriendRequestCreate,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    if body.to_user_id == current_user.id:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Cannot add yourself")
    target = db.get(User, body.to_user_id)
    if target is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Target user not found")
    if are_friends(db, current_user.id, target.id):
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Already friends")

    existing = db.scalar(
        select(FriendRequest).where(
            FriendRequest.from_user_id == current_user.id,
            FriendRequest.to_user_id == target.id,
            FriendRequest.status == "pending",
        )
    )
    if existing is not None:
        return existing

    friend_request = FriendRequest(from_user_id=current_user.id, to_user_id=target.id)
    db.add(friend_request)
    db.commit()
    db.refresh(friend_request)
    return friend_request


@router.get("/requests", response_model=list[FriendRequestOut])
def list_friend_requests(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    requests = db.scalars(
        select(FriendRequest)
        .where(
            or_(
                FriendRequest.from_user_id == current_user.id,
                FriendRequest.to_user_id == current_user.id,
            )
        )
        .order_by(FriendRequest.created_at.desc(), FriendRequest.id.desc())
    ).all()
    return list(requests)


@router.post("/requests/{request_id}/accept", response_model=FriendRequestOut)
def accept_friend_request(
    request_id: int,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    friend_request = db.get(FriendRequest, request_id)
    if friend_request is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Friend request not found")
    if friend_request.to_user_id != current_user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Cannot accept this request")
    if friend_request.status != "pending":
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Request is not pending")

    friend_request.status = "accepted"
    for user_id, friend_id in (
        (friend_request.from_user_id, friend_request.to_user_id),
        (friend_request.to_user_id, friend_request.from_user_id),
    ):
        if not are_friends(db, user_id, friend_id):
            db.add(Friendship(user_id=user_id, friend_id=friend_id))
    ensure_direct_conversation(db, friend_request.from_user_id, friend_request.to_user_id)
    db.commit()
    db.refresh(friend_request)
    return friend_request


@router.post("/requests/{request_id}/reject", response_model=FriendRequestOut)
def reject_friend_request(
    request_id: int,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    friend_request = db.get(FriendRequest, request_id)
    if friend_request is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Friend request not found")
    if friend_request.to_user_id != current_user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Cannot reject this request")
    if friend_request.status != "pending":
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Request is not pending")

    friend_request.status = "rejected"
    db.commit()
    db.refresh(friend_request)
    return friend_request


@router.get("", response_model=list[FriendOut])
def list_friends(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    rows = db.execute(
        select(Friendship, User)
        .join(Friendship, Friendship.friend_id == User.id)
        .where(Friendship.user_id == current_user.id)
        .order_by(Friendship.remark.asc().nulls_last(), User.nickname.asc())
    ).all()
    return [_friend_out(friendship, user) for friendship, user in rows]


@router.put("/{friend_id}/remark", response_model=FriendOut)
def update_friend_remark(
    friend_id: int,
    body: FriendRemarkUpdate,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    friendship = db.scalar(
        select(Friendship).where(
            Friendship.user_id == current_user.id,
            Friendship.friend_id == friend_id,
        )
    )
    if friendship is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Friend not found")
    friend = db.get(User, friend_id)
    if friend is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Friend not found")

    remark = body.remark.strip() if body.remark is not None else None
    friendship.remark = remark or None
    db.commit()
    db.refresh(friendship)
    db.refresh(friend)
    return _friend_out(friendship, friend)


@router.delete("/{friend_id}", response_model=OkResponse)
async def delete_friend(
    friend_id: int,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    if friend_id == current_user.id:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Cannot delete yourself")
    if not are_friends(db, current_user.id, friend_id):
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Friend not found")

    friendship_rows = db.scalars(
        select(Friendship).where(
            or_(
                and_(Friendship.user_id == current_user.id, Friendship.friend_id == friend_id),
                and_(Friendship.user_id == friend_id, Friendship.friend_id == current_user.id),
            )
        )
    ).all()
    for friendship in friendship_rows:
        db.delete(friendship)

    request_rows = db.scalars(
        select(FriendRequest).where(
            or_(
                and_(FriendRequest.from_user_id == current_user.id, FriendRequest.to_user_id == friend_id),
                and_(FriendRequest.from_user_id == friend_id, FriendRequest.to_user_id == current_user.id),
            )
        )
    ).all()
    for friend_request in request_rows:
        db.delete(friend_request)

    conversation_id = None
    conversation = db.scalar(
        select(Conversation).where(Conversation.direct_key == direct_key(current_user.id, friend_id))
    )
    if conversation is not None:
        conversation_id = conversation.id
        delete_conversation_forever(db, conversation)

    db.commit()
    payload = {"type": "friend_deleted", "friend_id": current_user.id}
    await manager.send_to_user(friend_id, payload)
    await manager.send_to_user(current_user.id, {"type": "friend_deleted", "friend_id": friend_id})
    if conversation_id is not None:
        delete_payload = {"type": "conversation_deleted", "conversation_id": conversation_id}
        await manager.send_to_user(friend_id, delete_payload)
        await manager.send_to_user(current_user.id, delete_payload)
    return OkResponse()


def _friend_out(friendship: Friendship, user: User) -> dict:
    return {
        "id": user.id,
        "username": user.username,
        "nickname": user.nickname,
        "display_name": friendship.remark or user.nickname,
        "remark": friendship.remark,
        "avatar_url": user.avatar_url,
        "created_at": user.created_at,
    }
