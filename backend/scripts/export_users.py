import argparse
import csv
from pathlib import Path

from sqlalchemy import select

from fif_im.database import SessionLocal
from fif_im.models import User


def main() -> None:
    parser = argparse.ArgumentParser(description="Export registered Chat-now users.")
    parser.add_argument("output", help="CSV output path")
    args = parser.parse_args()

    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)

    with SessionLocal() as db, output.open("w", newline="", encoding="utf-8-sig") as handle:
        writer = csv.writer(handle)
        writer.writerow(["id", "username", "nickname", "qq_number", "phone_number", "created_at"])
        for user in db.scalars(select(User).order_by(User.id.asc())):
            writer.writerow(
                [
                    user.id,
                    user.username,
                    user.nickname,
                    user.qq_number or "",
                    user.phone_number or "",
                    user.created_at.isoformat() if user.created_at else "",
                ]
            )


if __name__ == "__main__":
    main()
