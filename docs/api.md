# API

Swagger UI is available at `/docs` locally and at `https://fiforz.duckdns.org/fif-im/docs` on the deployed server. OpenAPI JSON is available at `/openapi.json` locally and `/fif-im/openapi.json` through Nginx.

## Auth

- `POST /api/auth/register`
- `POST /api/auth/login`
- `POST /api/auth/logout`
- `GET /api/auth/me`

Auth uses JWT bearer tokens:

```http
Authorization: Bearer <token>
```

## Users

- `GET /api/users/search?keyword=alice`
- `GET /api/users/{id}`
- `PUT /api/users/me`

## Friends

- `POST /api/friends/requests`
- `GET /api/friends/requests`
- `POST /api/friends/requests/{id}/accept`
- `POST /api/friends/requests/{id}/reject`
- `GET /api/friends`

## Messages

- `GET /api/conversations`
- `GET /api/conversations/{id}/messages`
- `POST /api/messages`
- `WebSocket /ws?token=<jwt>`

REST message body:

```json
{
  "receiver_id": 2,
  "conversation_id": null,
  "content": "hello",
  "client_message_id": "optional-client-id"
}
```

WebSocket send body:

```json
{
  "type": "message",
  "receiver_id": 2,
  "conversation_id": null,
  "content": "hello"
}
```

WebSocket receive body:

```json
{
  "type": "message",
  "message": {
    "id": 1,
    "conversation_id": 1,
    "sender_id": 1,
    "content": "hello",
    "message_type": "text",
    "status": "delivered"
  }
}
```
