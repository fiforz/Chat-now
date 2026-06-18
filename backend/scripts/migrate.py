from pathlib import Path

from sqlalchemy import create_engine, text

from fif_im.config import get_settings


MIGRATIONS_DIR = Path(__file__).resolve().parents[1] / "migrations"


def main() -> None:
    settings = get_settings()
    engine = create_engine(settings.database_url, pool_pre_ping=True, future=True)
    files = sorted(MIGRATIONS_DIR.glob("*.sql"))
    with engine.begin() as conn:
        conn.execute(
            text(
                """
                CREATE TABLE IF NOT EXISTS schema_migrations (
                    version VARCHAR(255) PRIMARY KEY,
                    applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
                )
                """
            )
        )
        applied = set(conn.scalars(text("SELECT version FROM schema_migrations")).all())
        for file in files:
            if file.name in applied:
                continue
            sql = file.read_text(encoding="utf-8")
            conn.exec_driver_sql(sql)
            conn.execute(text("INSERT INTO schema_migrations (version) VALUES (:version)"), {"version": file.name})
            print(f"applied migration {file.name}")


if __name__ == "__main__":
    main()

