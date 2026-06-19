from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field


class UserPublic(BaseModel):
    id: int
    username: str
    nickname: str
    avatar_url: str | None = None
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class CurrentUserOut(UserPublic):
    qq_number: str | None = None
    phone_number: str | None = None


class RegisterRequest(BaseModel):
    username: str = Field(min_length=3, max_length=64, pattern=r"^[a-zA-Z0-9_@.-]+$")
    password: str = Field(min_length=6, max_length=128)
    nickname: str | None = Field(default=None, max_length=64)
    qq_number: str = Field(min_length=5, max_length=12, pattern=r"^[1-9][0-9]{4,11}$")
    phone_number: str = Field(min_length=11, max_length=11, pattern=r"^1[3-9][0-9]{9}$")


class LoginRequest(BaseModel):
    username: str
    password: str


class PasswordResetRequest(BaseModel):
    username: str = Field(min_length=3, max_length=64)
    nickname: str = Field(min_length=1, max_length=64)
    qq_number: str = Field(min_length=5, max_length=12, pattern=r"^[1-9][0-9]{4,11}$")
    phone_number: str = Field(min_length=11, max_length=11, pattern=r"^1[3-9][0-9]{9}$")
    new_password: str = Field(min_length=6, max_length=128)


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    user: CurrentUserOut


class UserUpdateRequest(BaseModel):
    nickname: str | None = Field(default=None, min_length=1, max_length=64)
    avatar_url: str | None = Field(default=None, max_length=500)


class UploadedFileOut(BaseModel):
    id: int
    purpose: str
    file_type: str
    original_name: str
    download_url: str
    mime_type: str | None = None
    size_bytes: int
    expires_at: datetime | None = None
    deleted_at: datetime | None = None
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class MessageUploadReuseRequest(BaseModel):
    filename: str = Field(min_length=1, max_length=255)


class FriendRequestCreate(BaseModel):
    to_user_id: int


class FriendRequestOut(BaseModel):
    id: int
    status: str
    from_user: UserPublic
    to_user: UserPublic
    created_at: datetime
    updated_at: datetime

    model_config = ConfigDict(from_attributes=True)


class FriendOut(BaseModel):
    id: int
    username: str
    nickname: str
    display_name: str
    remark: str | None = None
    avatar_url: str | None = None
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class FriendRemarkUpdate(BaseModel):
    remark: str | None = Field(default=None, max_length=64)


class MessageCreate(BaseModel):
    conversation_id: int | None = None
    receiver_id: int | None = None
    content: str = Field(default="", max_length=4000)
    message_type: str = Field(default="text", max_length=20)
    attachment_id: int | None = None
    client_message_id: str | None = Field(default=None, max_length=80)


class MessageOut(BaseModel):
    id: int
    conversation_id: int
    sender_id: int
    attachment_id: int | None = None
    content: str
    message_type: str
    status: str
    client_message_id: str | None = None
    attachment: UploadedFileOut | None = None
    delivered_at: datetime | None = None
    read_at: datetime | None = None
    created_at: datetime
    updated_at: datetime

    model_config = ConfigDict(from_attributes=True)


class ConversationOut(BaseModel):
    id: int
    type: str
    members: list[UserPublic]
    last_message: MessageOut | None = None
    created_at: datetime
    updated_at: datetime


class OkResponse(BaseModel):
    ok: bool = True


class MarkReadResponse(BaseModel):
    updated: int
    messages: list[MessageOut]
