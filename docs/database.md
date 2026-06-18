# Database

## Tables

`users`

- `id`
- `username`
- `password_hash`
- `nickname`
- `avatar_url`
- `created_at`
- `updated_at`

`friend_requests`

- `id`
- `from_user_id`
- `to_user_id`
- `status`: `pending`, `accepted`, `rejected`
- `created_at`
- `updated_at`

`friendships`

- `id`
- `user_id`
- `friend_id`
- `created_at`

The backend stores two rows per friendship so friend-list queries stay simple.

`conversations`

- `id`
- `type`: `direct` now, `group` later
- `direct_key`: deterministic pair key for one-to-one chats
- `created_at`
- `updated_at`

`conversation_members`

- `id`
- `conversation_id`
- `user_id`
- `joined_at`

`messages`

- `id`
- `conversation_id`
- `sender_id`
- `content`
- `message_type`
- `status`
- `client_message_id`
- `delivered_at`
- `read_at`
- `created_at`
- `updated_at`

## Future Expansion

The schema supports group chat by adding more conversation members. Media messages can use `message_type` plus a future attachments table. Read receipts can move from message-level timestamps to per-recipient receipt rows when group chat lands.

