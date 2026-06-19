import os

os.environ.setdefault("JWT_SECRET", "test-secret-value-with-at-least-32-chars")
os.environ.setdefault("DATABASE_URL", "sqlite:///:memory:")
os.environ.setdefault("REDIS_URL", "redis://localhost:6379/0")

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from fif_im.database import Base
from fif_im.deps import get_db
from fif_im.main import app


engine = create_engine(
    "sqlite:///:memory:",
    connect_args={"check_same_thread": False},
    poolclass=StaticPool,
    future=True,
)
TestingSessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False, future=True)


def override_get_db():
    db = TestingSessionLocal()
    try:
        yield db
    finally:
        db.close()


app.dependency_overrides[get_db] = override_get_db
app.state.session_factory = TestingSessionLocal


def auth_headers(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def setup_function():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)


def test_friend_and_message_flow():
    client = TestClient(app)

    user_a = client.post(
        "/api/auth/register",
        json={
            "username": "alice",
            "password": "secret123",
            "nickname": "Alice",
            "qq_number": "12345678",
            "phone_number": "13800000001",
        },
    )
    user_b = client.post(
        "/api/auth/register",
        json={
            "username": "bob",
            "password": "secret123",
            "nickname": "Bob",
            "qq_number": "12345679",
            "phone_number": "13800000002",
        },
    )
    assert user_a.status_code == 201
    assert user_b.status_code == 201
    token_a = user_a.json()["access_token"]
    token_b = user_b.json()["access_token"]
    bob_id = user_b.json()["user"]["id"]

    search = client.get("/api/users/search?keyword=bob", headers=auth_headers(token_a))
    assert search.status_code == 200
    assert search.json()[0]["id"] == bob_id

    request = client.post(
        "/api/friends/requests",
        json={"to_user_id": bob_id},
        headers=auth_headers(token_a),
    )
    assert request.status_code == 201
    request_id = request.json()["id"]

    accept = client.post(
        f"/api/friends/requests/{request_id}/accept",
        headers=auth_headers(token_b),
    )
    assert accept.status_code == 200

    friends = client.get("/api/friends", headers=auth_headers(token_a))
    assert friends.status_code == 200
    assert friends.json()[0]["username"] == "bob"
    assert friends.json()[0]["display_name"] == "Bob"

    remark = client.put(
        f"/api/friends/{bob_id}/remark",
        json={"remark": "产品同学"},
        headers=auth_headers(token_a),
    )
    assert remark.status_code == 200
    assert remark.json()["remark"] == "产品同学"
    assert remark.json()["display_name"] == "产品同学"

    bob_friends = client.get("/api/friends", headers=auth_headers(token_b))
    assert bob_friends.status_code == 200
    assert bob_friends.json()[0]["display_name"] == "Alice"

    with client.websocket_connect(f"/ws?token={token_b}") as websocket:
        sent = client.post(
            "/api/messages",
            json={"receiver_id": bob_id, "content": "hello online"},
            headers=auth_headers(token_a),
        )
        assert sent.status_code == 200
        pushed = websocket.receive_json()
        assert pushed["type"] == "message"
        assert pushed["message"]["content"] == "hello online"
        assert pushed["message"]["status"] == "delivered"

    offline = client.post(
        "/api/messages",
        json={"receiver_id": bob_id, "content": "hello offline"},
        headers=auth_headers(token_a),
    )
    assert offline.status_code == 200
    assert offline.json()["status"] == "sent"

    conversations = client.get("/api/conversations", headers=auth_headers(token_b))
    assert conversations.status_code == 200
    conversation_id = conversations.json()[0]["id"]

    messages = client.get(
        f"/api/conversations/{conversation_id}/messages",
        headers=auth_headers(token_b),
    )
    assert messages.status_code == 200
    contents = [message["content"] for message in messages.json()]
    assert "hello online" in contents
    assert "hello offline" in contents

    reset = client.post(
        "/api/auth/reset-password",
        json={
            "username": "bob",
            "nickname": "Bob",
            "qq_number": "12345679",
            "phone_number": "13800000002",
            "new_password": "changed123",
        },
    )
    assert reset.status_code == 200
    assert client.post(
        "/api/auth/login",
        json={"username": "bob", "password": "changed123"},
    ).status_code == 200

    delete_conversation = client.delete(
        f"/api/conversations/{conversation_id}",
        headers=auth_headers(token_a),
    )
    assert delete_conversation.status_code == 200
    assert (
        client.get(
            f"/api/conversations/{conversation_id}/messages",
            headers=auth_headers(token_b),
        ).status_code
        == 403
    )

    delete_friend = client.delete(f"/api/friends/{bob_id}", headers=auth_headers(token_a))
    assert delete_friend.status_code == 200
    assert client.get("/api/friends", headers=auth_headers(token_a)).json() == []
