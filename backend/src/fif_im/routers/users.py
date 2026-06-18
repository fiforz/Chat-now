from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from ..deps import get_current_user, get_db
from ..models import User
from ..schemas import UserPublic, UserUpdateRequest

router = APIRouter()


@router.get("/search", response_model=list[UserPublic])
def search_users(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
    keyword: str = Query(min_length=1, max_length=64),
):
    like = f"%{keyword}%"
    users = db.scalars(
        select(User)
        .where(or_(User.username.ilike(like), User.nickname.ilike(like)))
        .where(User.id != current_user.id)
        .limit(20)
    ).all()
    return list(users)


@router.get("/{user_id}", response_model=UserPublic)
def get_user(user_id: int, db: Annotated[Session, Depends(get_db)]):
    user = db.get(User, user_id)
    if user is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="User not found")
    return user


@router.put("/me", response_model=UserPublic)
def update_me(
    body: UserUpdateRequest,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    if body.nickname is not None:
        current_user.nickname = body.nickname
    if body.avatar_url is not None:
        current_user.avatar_url = body.avatar_url
    db.add(current_user)
    db.commit()
    db.refresh(current_user)
    return current_user

