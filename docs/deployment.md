# Deployment

## Server Safety

Do not install Docker, create `/opt/fif-im`, open firewall ports, or modify existing reverse proxy files without explicit confirmation. The included Compose setup is isolated but still changes server state when started.

## Server Check And Deployment State

- Current server user: `fif`
- Current server path: `/home/fif`
- OS: Ubuntu 22.04.5 LTS
- Docker: installed during deployment
- Docker Compose: installed during deployment
- Project path: `/opt/fif-im`
- Public homepage: `https://fiforz.duckdns.org`
- Backend public endpoint through Nginx: `https://fiforz.duckdns.org/fif-im`
- Occupied existing port before deployment: `80`
- Project ports: `8000`, `5432`, and `6379` bound to `127.0.0.1`
- TLS certificate: Let's Encrypt, `/etc/letsencrypt/live/fiforz.duckdns.org/`

## Deploy Commands

```bash
cd /opt/fif-im
bash deploy/init.sh
sudo docker compose --env-file deploy/.env -p fif-im -f deploy/docker-compose.yml up -d --build
sudo bash deploy/healthcheck.sh
```

The deployed `.env` contains generated secrets and is intentionally not printed in logs.

## Reverse Proxy

Use `deploy/nginx.example.conf` as a template. Do not overwrite an existing Nginx, Apache, 1Panel, or BaoTa configuration automatically.

## Firewall

No firewall command is executed by this project. If direct backend exposure is required, review a command like this first:

```bash
sudo ufw allow 8000/tcp
```

Prefer reverse proxy access through an existing 80/443 entry instead.

## Rollback

Stop services:

```bash
sudo docker compose --env-file deploy/.env -p fif-im -f deploy/docker-compose.yml down
```

Restore database from a backup:

```bash
cat backups/<timestamp>/postgres.sql | sudo docker compose --env-file deploy/.env -p fif-im -f deploy/docker-compose.yml exec -T postgres psql -U "$POSTGRES_USER" "$POSTGRES_DB"
```
