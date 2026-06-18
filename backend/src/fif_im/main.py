import redis
import asyncio

from fastapi import Depends, FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import text
from sqlalchemy.orm import Session

from .config import get_settings
from .database import SessionLocal
from .deps import get_db
from .routers import auth, friends, messages, uploads, users, ws
from .upload_cleanup import cleanup_expired_uploads_forever

settings = get_settings()

app = FastAPI(
    title=settings.app_name,
    version="0.1.0",
    description="FIF IM MVP backend with REST APIs and WebSocket private chat.",
    root_path=settings.root_path,
)
app.state.session_factory = SessionLocal

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origin_list,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(auth.router, prefix="/api/auth", tags=["auth"])
app.include_router(users.router, prefix="/api/users", tags=["users"])
app.include_router(friends.router, prefix="/api/friends", tags=["friends"])
app.include_router(messages.router, prefix="/api", tags=["messages"])
app.include_router(uploads.router)
app.include_router(ws.router, tags=["websocket"])


@app.on_event("startup")
async def start_upload_cleanup_task():
    app.state.upload_cleanup_task = asyncio.create_task(cleanup_expired_uploads_forever())


@app.on_event("shutdown")
async def stop_upload_cleanup_task():
    task = getattr(app.state, "upload_cleanup_task", None)
    if task is not None:
        task.cancel()


@app.get("/health", tags=["health"])
def health():
    return {"status": "ok", "service": settings.app_name}


@app.get("/health/db", tags=["health"])
def health_db(db: Session = Depends(get_db)):
    db.execute(text("SELECT 1"))
    return {"status": "ok"}


@app.get("/health/redis", tags=["health"])
def health_redis():
    client = redis.Redis.from_url(settings.redis_url, socket_connect_timeout=2, socket_timeout=2)
    client.ping()
    return {"status": "ok"}
