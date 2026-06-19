from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..crud import get_user_by_username
from ..deps import get_current_user, get_db
from ..models import User
from ..schemas import CurrentUserOut, LoginRequest, OkResponse, PasswordResetRequest, RegisterRequest, TokenResponse
from ..security import create_access_token, hash_password, verify_password

router = APIRouter()


def qq_avatar_url(qq_number: str) -> str:
    return f"https://q1.qlogo.cn/g?b=qq&nk={qq_number}&s=100"


def _user_matches_reset_info(user: User, body: PasswordResetRequest) -> bool:
    return (
        user.nickname == body.nickname
        and user.qq_number == body.qq_number
        and user.phone_number == body.phone_number
    )


@router.post("/register", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
def register(body: RegisterRequest, db: Annotated[Session, Depends(get_db)]):
    if get_user_by_username(db, body.username) is not None:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Username already exists")
    if db.scalar(select(User).where(User.qq_number == body.qq_number)) is not None:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="QQ already exists")
    if db.scalar(select(User).where(User.phone_number == body.phone_number)) is not None:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Phone already exists")

    user = User(
        username=body.username,
        password_hash=hash_password(body.password),
        nickname=body.nickname or body.username,
        qq_number=body.qq_number,
        phone_number=body.phone_number,
        avatar_url=qq_avatar_url(body.qq_number),
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    return TokenResponse(access_token=create_access_token(user.id), user=CurrentUserOut.model_validate(user))


@router.post("/login", response_model=TokenResponse)
def login(body: LoginRequest, db: Annotated[Session, Depends(get_db)]):
    user = get_user_by_username(db, body.username)
    if user is None or not verify_password(body.password, user.password_hash):
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid credentials")
    return TokenResponse(access_token=create_access_token(user.id), user=CurrentUserOut.model_validate(user))


@router.post("/reset-password", response_model=OkResponse)
def reset_password(body: PasswordResetRequest, db: Annotated[Session, Depends(get_db)]):
    user = get_user_by_username(db, body.username)
    if user is None or not _user_matches_reset_info(user, body):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Account verification failed")
    user.password_hash = hash_password(body.new_password)
    db.add(user)
    db.commit()
    return OkResponse()


@router.post("/change-password", response_model=OkResponse)
def change_password(
    body: PasswordResetRequest,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    if current_user.username != body.username or not _user_matches_reset_info(current_user, body):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Account verification failed")
    current_user.password_hash = hash_password(body.new_password)
    db.add(current_user)
    db.commit()
    return OkResponse()


@router.post("/logout", response_model=OkResponse)
def logout():
    return OkResponse()


@router.get("/me", response_model=CurrentUserOut)
def me(current_user: Annotated[User, Depends(get_current_user)]):
    return current_user
