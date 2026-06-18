from fastapi import APIRouter, Query, WebSocket
from pydantic import ValidationError
from starlette.websockets import WebSocketDisconnect

from ..database import SessionLocal
from ..deps import get_user_from_token
from ..realtime import manager
from ..schemas import MessageCreate, MessageOut
from ..services import create_and_dispatch_message

router = APIRouter()


@router.websocket("/ws")
async def websocket_endpoint(websocket: WebSocket, token: str | None = Query(default=None)):
    if not token:
        await websocket.close(code=1008)
        return

    session_factory = getattr(websocket.app.state, "session_factory", SessionLocal)
    db = session_factory()
    user = get_user_from_token(db, token)
    db.close()
    if user is None:
        await websocket.close(code=1008)
        return

    await manager.connect(user.id, websocket)
    try:
        while True:
            data = await websocket.receive_json()
            event_type = data.get("type", "message")
            if event_type == "ping":
                await websocket.send_json({"type": "pong"})
                continue
            if event_type == "read":
                await websocket.send_json({"type": "read_ack", "conversation_id": data.get("conversation_id")})
                continue

            try:
                message_in = MessageCreate.model_validate(data)
            except ValidationError as exc:
                await websocket.send_json({"type": "error", "detail": exc.errors()})
                continue

            db = session_factory()
            try:
                message = await create_and_dispatch_message(db, user.id, message_in)
                await websocket.send_json(
                    {
                        "type": "message_ack",
                        "message": MessageOut.model_validate(message).model_dump(mode="json"),
                    }
                )
            except Exception as exc:
                await websocket.send_json({"type": "error", "detail": str(exc)})
            finally:
                db.close()
    except WebSocketDisconnect:
        manager.disconnect(user.id, websocket)
