# Architecture

## First Principles

The MVP needs four things before anything else: identity, friendship, one-to-one messaging, and safe deployment. Everything else is intentionally left as an extension point.

## Components

- Flutter client: Windows and Android UI, token storage, REST calls, WebSocket chat.
- FastAPI backend: REST API, JWT auth, WebSocket endpoint, OpenAPI docs.
- PostgreSQL: durable users, friend requests, friendships, conversations, and messages.
- Redis: deployment dependency for cache/online-state expansion and health checks.
- Docker Compose: isolated network, isolated volumes, no changes to existing host Nginx or databases.

## Runtime Flow

1. User registers or logs in and receives a JWT.
2. Client calls REST APIs with `Authorization: Bearer <token>`.
3. Client connects to `/ws?token=<token>` for realtime messages.
4. Messages are always stored in PostgreSQL first.
5. If the recipient has an active WebSocket connection, the backend pushes the message immediately.
6. If the recipient is offline, the message remains available through history APIs.

## Extension Points

- Group chat: `conversations.type='group'` and multiple `conversation_members`.
- Media messages: `messages.message_type` plus upload metadata table.
- Read receipts: `messages.read_at` and a future per-recipient receipt table.
- Multi-device login: token/session table and device registry.
- Admin backend: add role columns and admin routers without changing chat tables.

