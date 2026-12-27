#!/bin/bash
# Initialise and start a local PostgreSQL on 127.0.0.1:5432 so the app's hard
# boot-time TCP probe of `postgres:5432` (src/utils.wait_for_service) succeeds,
# and create the role/database named in DATABASE_URL.
set -uo pipefail

PGBIN="$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | head -n1)"
PGDATA=/var/lib/postgresql/data

if [ -z "${PGBIN}" ]; then
  echo "audn-pg-init: no postgres binaries found"
  exit 1
fi

mkdir -p "${PGDATA}" /var/run/postgresql /var/log/postgresql
chown -R postgres:postgres "${PGDATA}" /var/run/postgresql /var/log/postgresql
chmod 700 "${PGDATA}"

if [ ! -s "${PGDATA}/PG_VERSION" ]; then
  su postgres -c "${PGBIN}/initdb -D ${PGDATA} -A trust -U postgres" \
    >/tmp/pg-initdb.log 2>&1 || { cat /tmp/pg-initdb.log; exit 1; }
  cat >> "${PGDATA}/postgresql.conf" <<'CONF'
listen_addresses = '127.0.0.1'
port = 5432
unix_socket_directories = '/var/run/postgresql'
logging_collector = off
CONF
  cat > "${PGDATA}/pg_hba.conf" <<'HBA'
local   all   all                 trust
host    all   all   127.0.0.1/32  trust
host    all   all   ::1/128       trust
HBA
  chown postgres:postgres "${PGDATA}/postgresql.conf" "${PGDATA}/pg_hba.conf"
fi

su postgres -c "${PGBIN}/pg_ctl -D ${PGDATA} -l /tmp/postgres.log -w -t 60 start" \
  >/tmp/pg-start.log 2>&1 || { cat /tmp/pg-start.log /tmp/postgres.log 2>/dev/null; exit 1; }

for _ in $(seq 1 60); do
  if (echo > /dev/tcp/127.0.0.1/5432) >/dev/null 2>&1; then break; fi
  sleep 1
done

cat > /tmp/audn-role.sql <<'SQL'
DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'obscure-user') THEN
    CREATE ROLE "obscure-user" LOGIN SUPERUSER PASSWORD 'obscure-password';
  END IF;
END
$$;
SQL

cat > /tmp/audn-db.sql <<'SQL'
SELECT 'CREATE DATABASE app OWNER "obscure-user"'
 WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'app')\gexec
SQL

su postgres -c "${PGBIN}/psql -h 127.0.0.1 -p 5432 -U postgres -v ON_ERROR_STOP=0 -f /tmp/audn-role.sql"
su postgres -c "${PGBIN}/psql -h 127.0.0.1 -p 5432 -U postgres -v ON_ERROR_STOP=0 -f /tmp/audn-db.sql"

echo "audn-pg-init: postgres ready on 127.0.0.1:5432"
