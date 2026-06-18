import asyncio
from datetime import datetime, timezone
from pathlib import Path

from sqlalchemy import select

from .database import SessionLocal
from .models import UploadedFile


async def cleanup_expired_uploads_forever(interval_seconds: int = 3600) -> None:
    while True:
        try:
            cleanup_expired_uploads_once()
        except Exception:
            # Cleanup must never bring down the API process.
            pass
        await asyncio.sleep(interval_seconds)


def cleanup_expired_uploads_once() -> int:
    now = datetime.now(timezone.utc)
    removed = 0
    db = SessionLocal()
    try:
        assets = db.scalars(
            select(UploadedFile).where(
                UploadedFile.purpose == "message",
                UploadedFile.expires_at.is_not(None),
                UploadedFile.expires_at <= now,
                UploadedFile.deleted_at.is_(None),
            )
        ).all()
        for asset in assets:
            try:
                Path(asset.storage_path).unlink(missing_ok=True)
            except OSError:
                pass
            asset.deleted_at = now
            db.add(asset)
            removed += 1
        db.commit()
        return removed
    finally:
        db.close()
