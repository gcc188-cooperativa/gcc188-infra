#!/usr/bin/env bash
# Mostra as credenciais do banco de desenvolvimento para clientes como DataGrip/DBeaver/psql.
# Uso: scripts/db-credentials.sh
source "$(dirname "$0")/lib.sh"
if [ ! -f .env ] || [ ! -f secrets/spring.datasource.username ]; then
  "$ROOT/scripts/init-env.sh" >/dev/null
fi

DB_NAME="$(db_name)"
HOST="${DB_HOST:-127.0.0.1}"
PORT="${DB_PORT:-5432}"

cat <<EOF
Host:       $HOST
Port:       $PORT
Database:   $DB_NAME
User:       $(cat secrets/spring.datasource.username)
Password:   $(cat secrets/spring.datasource.password)
JDBC URL:   jdbc:postgresql://$HOST:$PORT/$DB_NAME?sslmode=disable
EOF
