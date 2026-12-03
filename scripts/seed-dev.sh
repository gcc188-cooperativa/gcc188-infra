#!/usr/bin/env bash
# Semeia o banco de desenvolvimento com a massa de teste de e2e/seed.sql.
# Uso: scripts/seed-dev.sh [contratos]   (padrão: 10; ex.: 1000 para o teste de desempenho)
# Requer o sistema no ar (scripts/up.sh dev ou scripts/up-local.sh) e o administrador já criado pelo backend.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
compose_for dev
# O Podman não suporta o driver de log `local`; o overlay local usa json-file.
if ! command -v docker >/dev/null 2>&1 && [ -f compose.local.yaml ]; then
  COMPOSE+=(-f compose.local.yaml)
fi

contratos="${1:-10}"
if ! [[ "$contratos" =~ ^[1-9][0-9]*$ ]]; then
  echo "Número de contratos inválido: $contratos" >&2
  exit 1
fi

DB_USER="$(cat secrets/spring.datasource.username)"
DB_PASSWORD="$(cat secrets/spring.datasource.password)"
DB_NAME="$(grep -E '^DB_NAME=' .env | cut -d= -f2)"
DB_NAME="${DB_NAME:-cooperativa}"

# `run` (em vez de `exec`) evita depender do exec do runtime e funciona igual em Docker e Podman.
if ! "${COMPOSE[@]}" run --rm --no-deps -T -e PGPASSWORD="$DB_PASSWORD" db \
  psql -h db -U "$DB_USER" -d "$DB_NAME" -tAc \
  "SELECT 1 FROM usuario WHERE papel = 'ADMINISTRADOR' LIMIT 1" | grep -q 1; then
  echo "Administrador não encontrado: suba o backend e aguarde o bootstrap (scripts/up.sh dev)." >&2
  exit 1
fi

echo "Semeando $contratos contrato(s) de teste em $DB_NAME..."
"${COMPOSE[@]}" run --rm --no-deps -T -e PGPASSWORD="$DB_PASSWORD" db \
  psql -v ON_ERROR_STOP=1 -h db -U "$DB_USER" -d "$DB_NAME" \
  -v contratos="$contratos" -f - < "$ROOT/e2e/seed.sql"
echo "Massa de teste pronta."
