FROM python:3.8-slim

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    CRYPTOGRAPHY_DONT_BUILD_RUST=1 \
    PYTHONPATH=/srv \
    FLASK_APP=src/entry:flask_app \
    POETRY_VIRTUALENVS_CREATE=false \
    POETRY_NO_INTERACTION=1

# postgresql server satisfies the app's hard boot-time TCP probe of postgres:5432
RUN apt-get update && apt-get install -y --no-install-recommends \
      postgresql postgresql-contrib \
      curl ca-certificates \
      build-essential libpq-dev libffi-dev libssl-dev \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /srv

COPY backend/pyproject.toml backend/poetry.lock ./
RUN pip install --no-cache-dir "poetry==1.8.5"

COPY backend/src ./src
COPY backend/migrations ./migrations
COPY backend/filesystem/ ./

RUN poetry install --no-root --no-interaction

# S3-compatible endpoint on :4566 for /api/v1/files* (isolated venv so the app's
# pinned Flask 1.1.1 / Werkzeug 1.0.1 are never touched)
RUN python -m venv /opt/s3 && \
    /opt/s3/bin/pip install --no-cache-dir "moto[server]==4.2.14" && \
    ln -sf /opt/s3/bin/moto_server /usr/local/bin/moto_server

# alias compose hostnames (postgres/redis/localstack) -> 127.0.0.1 for every python process
COPY audn-sitecustomize.py /usr/local/lib/python3.8/site-packages/sitecustomize.py
COPY audn-entrypoint.sh /usr/local/bin/audn-entrypoint.sh
COPY audn-pg-init.sh /usr/local/bin/audn-pg-init.sh
RUN chmod +x /usr/local/bin/audn-entrypoint.sh /usr/local/bin/audn-pg-init.sh

EXPOSE 8080
CMD ["/usr/local/bin/audn-entrypoint.sh"]
