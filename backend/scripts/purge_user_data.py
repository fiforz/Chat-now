import argparse
import os
import shutil
from pathlib import Path

from sqlalchemy import text

from fif_im.database import SessionLocal


UPLOAD_ROOT = Path(os.getenv("UPLOAD_ROOT", "/app/uploads"))


def purge_uploads() -> None:
    UPLOAD_ROOT.mkdir(parents=True, exist_ok=True)
    for child in UPLOAD_ROOT.iterdir():
        if child.is_dir():
            shutil.rmtree(child)
        else:
            child.unlink(missing_ok=True)


def purge_database() -> None:
    with SessionLocal() as db:
        try:
            db.execute(
                text(
                    "TRUNCATE TABLE users, friend_requests, friendships, "
                    "conversations, conversation_members, messages, uploaded_files "
                    "RESTART IDENTITY CASCADE"
                )
            )
        except Exception:
            db.rollback()
            for table in (
                "messages",
                "conversation_members",
                "conversations",
                "friendships",
                "friend_requests",
                "uploaded_files",
                "users",
            ):
                db.execute(text(f"DELETE FROM {table}"))
        db.commit()


def main() -> None:
    parser = argparse.ArgumentParser(description="Permanently delete all Chat-now user data.")
    parser.add_argument("--yes", action="store_true", help="Required confirmation flag")
    args = parser.parse_args()
    if not args.yes:
        raise SystemExit("Refusing to purge user data without --yes")
    purge_database()
    purge_uploads()
    print("All Chat-now user data and uploaded files have been permanently deleted.")


if __name__ == "__main__":
    main()
