#!/usr/bin/env bash
# Teste de backup (CA-13): semeia dados, executa backup imediato, restaura e compara origem x restaurado.
# Requer o sistema no ar (scripts/up.sh dev).
set -euo pipefail
source "$(dirname "$0")/../scripts/lib.sh"
compose_for "${1:-dev}"
USER_DB="$(cat secrets/spring.datasource.username)"; DB_NAME="$(db_name)"
TMP="$(mktemp -d)"
BACKEND_RODANDO=0
limpar() {
  local rc=$?
  trap - EXIT
  "${COMPOSE[@]}" --profile tools rm -sf db-restore >/dev/null 2>&1 || true
  if [ "$BACKEND_RODANDO" = 1 ]; then
    "${COMPOSE[@]}" start backend >/dev/null 2>&1 || true
  fi
  rm -rf "$TMP"
  exit "$rc"
}
trap limpar EXIT

# Sem escritas do backend na origem entre o seed/backup e a comparação.
if "${COMPOSE[@]}" ps --status running --services | grep -qx backend; then
  BACKEND_RODANDO=1
  "${COMPOSE[@]}" stop backend >/dev/null
fi

echo "== semeando dados =="
"${COMPOSE[@]}" exec -T db psql -v ON_ERROR_STOP=1 -U "$USER_DB" -d "$DB_NAME" -v contratos=10 -f - < e2e/seed.sql

echo "== backup =="
scripts/backup-now.sh "${1:-dev}"

echo "== impressão digital da origem =="
"${COMPOSE[@]}" exec -T db psql -At -v ON_ERROR_STOP=1 -U "$USER_DB" -d "$DB_NAME" -f - < e2e/fingerprint.sql > "$TMP/origem.txt"
grep -Eq '^soma:[0-9]+\|[0-9]+(\.[0-9]+)?$' "$TMP/origem.txt" || {
  echo "ERRO: fingerprint sem soma de pagamentos; o seed deve ter ao menos um contrato com pagamentos" >&2
  exit 1
}

echo "== restauração em banco descartável =="
"${COMPOSE[@]}" --profile tools up -d --wait db-restore
"${COMPOSE[@]}" --profile tools run --rm restore-check

echo "== impressão digital da restauração =="
"${COMPOSE[@]}" --profile tools exec -T db-restore psql -At -v ON_ERROR_STOP=1 -U postgres -d restore -f - < e2e/fingerprint.sql > "$TMP/restaurado.txt"
diff -u "$TMP/origem.txt" "$TMP/restaurado.txt"
echo "COMPARAÇÃO VÁLIDA: origem e restauração conferem"
