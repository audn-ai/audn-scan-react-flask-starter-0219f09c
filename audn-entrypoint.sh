#!/bin/bash
# Single-container entrypoint for the React+Flask starter backend.
# Brings up the cooperating services the app expects (postgres on 5432,
# an S3-compatible endpoint on 4566), runs migrations, then serves the Flask
# app on $PORT.
set -uo pipefail

PORT="${PORT:-8080}"

echo "audn-entrypoint: starting on port ${PORT}"

# 1. compose hostnames -> 127.0.0.1 (works for C-level resolvers too)
for h in postgres redis localstack; do
  if ! grep -qE "(^|[[:space:]])${h}([[:space:]]|$)" /etc/hosts 2>/dev/null; then
    echo "127.0.0.1 ${h}" >> /etc/hosts 2>/dev/null || echo "audn: /etc/hosts not writable for ${h}"
  fi
done

# 1b. libpq (psycopg2) resolves hostnames via the C library, so it does NOT see the
#     python-level sitecustomize alias and /etc/hosts may be read-only on the
#     platform. Rewrite the compose service host in the DSN to 127.0.0.1 so the
#     connection actually reaches the in-container postgres. Value is otherwise
#     left untouched.
if [ -n "${DATABASE_URL:-}" ]; then
  export DATABASE_URL="$(printf '%s' "${DATABASE_URL}" \
    | sed -e 's#@postgres:#@127.0.0.1:#g' -e 's#@postgres/#@127.0.0.1/#g' -e 's#@postgres$#@127.0.0.1#g')"
  echo "audn: DATABASE_URL host normalised for libpq"
fi
export REDIS_HOST="${REDIS_HOST:-127.0.0.1}"
case "${REDIS_HOST}" in
  redis) export REDIS_HOST="127.0.0.1" ;;
esac

# 2. PostgreSQL (satisfies the hard boot-time TCP probe of postgres:5432)
/usr/local/bin/audn-pg-init.sh || echo "audn: postgres bootstrap reported an error (continuing)"

# 3. S3-compatible endpoint on :4566 for /api/v1/files* (moto, isolated venv)
if command -v moto_server >/dev/null 2>&1; then
  moto_server -H 0.0.0.0 -p 4566 >/tmp/moto.log 2>&1 &
  echo "audn: moto_server (s3 on :4566) pid $!"
else
  echo "audn: moto_server not found"
fi

cd /srv

# 4. Schema migration (without it every /api/v1/* call 500s: relation "counter" does not exist)
if [ -n "${DATABASE_URL:-}" ]; then
  flask db upgrade || echo "audn: flask db upgrade failed"
fi

# 5. Serve. DEV=true -> the template's flask dev server (honours $PORT and
#    FLASK_DEBUG, which is what docker-compose.yml ships);
#    otherwise uWSGI. Never the hardcoded 8080 from entrypoints/web.sh.
if [ "${DEV:-false}" = "true" ]; then
  exec flask run --host 0.0.0.0 --port "${PORT}"
else
  exec uwsgi --http "0.0.0.0:${PORT}" \
             --manage-script-name \
             --mount /=src/entry.py \
             --callable flask_app \
             --processes 2 --threads 4
fi
