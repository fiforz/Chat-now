FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONPATH=/app/src

WORKDIR /app

RUN useradd --create-home --shell /usr/sbin/nologin appuser

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY src ./src
COPY migrations ./migrations
COPY scripts ./scripts

RUN mkdir -p /app/uploads && chown -R appuser:appuser /app

USER appuser
EXPOSE 8000

CMD ["sh", "-c", "python scripts/migrate.py && uvicorn fif_im.main:app --host 0.0.0.0 --port 8000"]

