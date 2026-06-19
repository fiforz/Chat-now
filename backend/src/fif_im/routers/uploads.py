import os
import re
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Annotated
from uuid import uuid4

from fastapi import APIRouter, Depends, File, HTTPException, Request, UploadFile, status
from fastapi.responses import FileResponse
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..crud import conversation_member_ids
from ..deps import get_current_user, get_db, get_user_from_token
from ..models import Message, UploadedFile, User
from ..schemas import MessageUploadReuseRequest, UploadedFileOut

router = APIRouter(prefix="/api/uploads", tags=["uploads"])

UPLOAD_ROOT = Path(os.getenv("UPLOAD_ROOT", "/app/uploads"))
AVATAR_MAX_BYTES = 5 * 1024 * 1024
MESSAGE_MAX_BYTES = 50 * 1024 * 1024
MESSAGE_RETENTION_DAYS = int(os.getenv("MESSAGE_UPLOAD_RETENTION_DAYS", "7"))


def _safe_filename(name: str | None) -> str:
    cleaned = re.sub(r"[^a-zA-Z0-9._ -]+", "_", name or "file")
    cleaned = cleaned.strip(" .")[:180]
    return cleaned or "file"


def _extension(filename: str, content_type: str | None) -> str:
    suffix = Path(filename).suffix.lower()
    if suffix and len(suffix) <= 16:
        return suffix
    if content_type == "image/png":
        return ".png"
    if content_type == "image/jpeg":
        return ".jpg"
    if content_type == "image/gif":
        return ".gif"
    if content_type == "image/webp":
        return ".webp"
    return ".bin"


def _file_type(content_type: str | None) -> str:
    return "image" if (content_type or "").startswith("image/") else "file"


async def _save_upload(file: UploadFile, target: Path, max_bytes: int) -> int:
    target.parent.mkdir(parents=True, exist_ok=True)
    size = 0
    with target.open("wb") as output:
        while True:
            chunk = await file.read(1024 * 1024)
            if not chunk:
                break
            size += len(chunk)
            if size > max_bytes:
                output.close()
                target.unlink(missing_ok=True)
                raise HTTPException(status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, detail="File is too large")
            output.write(chunk)
    if size == 0:
        target.unlink(missing_ok=True)
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="File is empty")
    return size


def _delete_asset_file(asset: UploadedFile) -> None:
    try:
        Path(asset.storage_path).unlink(missing_ok=True)
    except OSError:
        pass


def _mark_deleted(db: Session, asset: UploadedFile, now: datetime | None = None) -> None:
    if asset.deleted_at is None:
        asset.deleted_at = now or datetime.now(timezone.utc)
        db.add(asset)
    _delete_asset_file(asset)


def _download_url(asset_id: int) -> str:
    return f"/api/uploads/files/{asset_id}"


@router.post("/avatar", response_model=UploadedFileOut)
async def upload_avatar(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
    file: UploadFile = File(...),
):
    if not (file.content_type or "").startswith("image/"):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Avatar must be an image")

    now = datetime.now(timezone.utc)
    old_assets = db.scalars(
        select(UploadedFile).where(
            UploadedFile.owner_id == current_user.id,
            UploadedFile.purpose == "avatar",
            UploadedFile.deleted_at.is_(None),
        )
    ).all()
    for asset in old_assets:
        _mark_deleted(db, asset, now)

    original_name = _safe_filename(file.filename)
    storage_name = f"avatar_{uuid4().hex}{_extension(original_name, file.content_type)}"
    storage_path = UPLOAD_ROOT / "avatars" / f"user_{current_user.id}" / storage_name
    size = await _save_upload(file, storage_path, AVATAR_MAX_BYTES)

    asset = UploadedFile(
        owner_id=current_user.id,
        purpose="avatar",
        file_type="image",
        original_name=original_name,
        storage_path=str(storage_path),
        download_url="pending",
        mime_type=file.content_type,
        size_bytes=size,
    )
    db.add(asset)
    db.flush()
    asset.download_url = _download_url(asset.id)
    current_user.avatar_url = asset.download_url
    db.add(current_user)
    db.commit()
    db.refresh(asset)
    return asset


@router.post("/messages", response_model=UploadedFileOut)
async def upload_message_file(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
    file: UploadFile = File(...),
):
    original_name = _safe_filename(file.filename)
    file_type = _file_type(file.content_type)
    day = datetime.now(timezone.utc).strftime("%Y%m%d")
    storage_name = f"{uuid4().hex}{_extension(original_name, file.content_type)}"
    storage_path = UPLOAD_ROOT / "messages" / day / storage_name
    size = await _save_upload(file, storage_path, MESSAGE_MAX_BYTES)
    expires_at = datetime.now(timezone.utc) + timedelta(days=MESSAGE_RETENTION_DAYS)

    asset = UploadedFile(
        owner_id=current_user.id,
        purpose="message",
        file_type=file_type,
        original_name=original_name,
        storage_path=str(storage_path),
        download_url="pending",
        mime_type=file.content_type,
        size_bytes=size,
        expires_at=expires_at,
    )
    db.add(asset)
    db.flush()
    asset.download_url = _download_url(asset.id)
    db.commit()
    db.refresh(asset)
    return asset


@router.post("/messages/reuse", response_model=UploadedFileOut)
def reuse_message_file_by_name(
    body: MessageUploadReuseRequest,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    original_name = _safe_filename(body.filename)
    now = datetime.now(timezone.utc)
    asset = db.scalar(
        select(UploadedFile)
        .where(
            UploadedFile.owner_id == current_user.id,
            UploadedFile.purpose == "message",
            UploadedFile.original_name == original_name,
            UploadedFile.deleted_at.is_(None),
        )
        .order_by(UploadedFile.created_at.desc(), UploadedFile.id.desc())
        .limit(1)
    )
    if asset is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Reusable file not found")
    if asset.expires_at is not None and asset.expires_at <= now:
        _mark_deleted(db, asset, now)
        db.commit()
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Reusable file not found")
    if not Path(asset.storage_path).exists():
        _mark_deleted(db, asset, now)
        db.commit()
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Reusable file not found")

    asset.expires_at = now + timedelta(days=MESSAGE_RETENTION_DAYS)
    db.add(asset)
    db.commit()
    db.refresh(asset)
    return asset


def _optional_user(request: Request, db: Session) -> User | None:
    authorization = request.headers.get("authorization") or ""
    prefix = "Bearer "
    if not authorization.startswith(prefix):
        return None
    return get_user_from_token(db, authorization[len(prefix) :].strip())


def _ensure_can_download(request: Request, db: Session, asset: UploadedFile) -> None:
    if asset.purpose == "avatar":
        return

    user = _optional_user(request, db)
    if user is None:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Authentication required")
    if asset.owner_id == user.id:
        return

    messages = db.scalars(select(Message).where(Message.attachment_id == asset.id)).all()
    if not messages:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="File is not shared")
    for message in messages:
        if user.id in conversation_member_ids(db, message.conversation_id):
            return
    raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to download this file")


@router.get("/files/{file_id}")
def download_file(
    file_id: int,
    request: Request,
    db: Annotated[Session, Depends(get_db)],
):
    asset = db.get(UploadedFile, file_id)
    if asset is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="File not found")

    now = datetime.now(timezone.utc)
    if asset.deleted_at is not None or (asset.expires_at is not None and asset.expires_at <= now):
        _mark_deleted(db, asset, now)
        db.commit()
        raise HTTPException(status_code=status.HTTP_410_GONE, detail="File has expired")

    _ensure_can_download(request, db, asset)
    path = Path(asset.storage_path)
    if not path.exists():
        _mark_deleted(db, asset, now)
        db.commit()
        raise HTTPException(status_code=status.HTTP_410_GONE, detail="File has expired")

    return FileResponse(
        path,
        media_type=asset.mime_type or "application/octet-stream",
        filename=asset.original_name,
    )
