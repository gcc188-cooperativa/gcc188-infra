#!/usr/bin/env bash
# Teste de backup (CA-13): semeia dados, executa backup imediato, restaura e compara origem x restaurado.
# Segundo cenário: BACKUP_REMOTE (cópia externa via rclone local), retenção remota, agenda condicional
# e restauração a partir do repositório secundário.
# Requer o sistema no ar (scripts/up.sh dev).
set -euo pipefail
source "$(dirname "$0")/../scripts/lib.sh"
ENV="${1:-dev}"
compose_for "$ENV"
USER_DB="$(cat secrets/spring.datasource.username)"; DB_NAME="$(db_name)"
TMP="$(mktemp -d)"
BACKEND_RODANDO=0
REMOTE_REPO="/backups/remote-test"
unset BACKUP_REMOTE RCLONE_CONFIG_TESTE_TYPE
limpar() {
  local rc=$?
  trap - EXIT
  "${COMPOSE[@]}" run --rm --no-deps --entrypoint sh backup -c "rm -rf '$REMOTE_REPO'" >/dev/null 2>&1 || true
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

echo "== cenário sem BACKUP_REMOTE =="
"${COMPOSE[@]}" run --rm --no-deps --entrypoint sh backup -c '
  set -eu
  rm -f /tmp/crontab
  resticprofile --config /etc/resticprofile/profiles.yaml schedule --all >/dev/null
  grep -Eq "^00 02 \* \* \*.*backup@db$" /tmp/crontab
  ! grep -Eq "copy@db|forget@externo" /tmp/crontab
'
echo "== backup =="
scripts/backup-now.sh "$ENV"

echo "== impressão digital da origem =="
"${COMPOSE[@]}" exec -T db psql -At -v ON_ERROR_STOP=1 -U "$USER_DB" -d "$DB_NAME" -f - < e2e/fingerprint.sql > "$TMP/origem.txt"
grep -Eq '^soma:[0-9]+\|[0-9]+(\.[0-9]+)?$' "$TMP/origem.txt" || {
  echo "ERRO: fingerprint sem soma de pagamentos; o seed deve ter ao menos um contrato com pagamentos" >&2
  exit 1
}

echo "== dump via resticprofile =="
"${COMPOSE[@]}" run --rm --no-deps --entrypoint sh backup -c '
  set -eu
  dump=/tmp/backup.dump
  resticprofile --config /etc/resticprofile/profiles.yaml --quiet --name db dump latest /cooperativa.dump > "$dump"
  test -s "$dump"
  pg_restore --list "$dump" >/dev/null
  rm -f "$dump"
'

echo "== restauração em banco descartável =="
"${COMPOSE[@]}" --profile tools rm -sf db-restore >/dev/null 2>&1 || true
"${COMPOSE[@]}" --profile tools up -d --wait db-restore
"${COMPOSE[@]}" --profile tools run --rm restore-check

echo "== impressão digital da restauração =="
"${COMPOSE[@]}" --profile tools exec -T db-restore psql -At -v ON_ERROR_STOP=1 -U postgres -d restore -f - < e2e/fingerprint.sql > "$TMP/restaurado.txt"
diff -u "$TMP/origem.txt" "$TMP/restaurado.txt"
echo "COMPARAÇÃO VÁLIDA: origem e restauração conferem"

echo "== cenário com BACKUP_REMOTE =="
export BACKUP_REMOTE="rclone:teste:$REMOTE_REPO"
export RCLONE_CONFIG_TESTE_TYPE=local
"${COMPOSE[@]}" config > "$TMP/compose-config.yaml" 2>/dev/null
grep -F "BACKUP_REMOTE: $BACKUP_REMOTE" "$TMP/compose-config.yaml" >/dev/null || {
  echo "ERRO: BACKUP_REMOTE exportado não prevaleceu sobre o .env" >&2
  exit 1
}
"${COMPOSE[@]}" run --rm --no-deps --entrypoint sh backup -c "rm -rf '$REMOTE_REPO'"

echo "== backup com cópia externa =="
scripts/backup-now.sh "$ENV"

echo "== conferindo snapshot copiado =="
"${COMPOSE[@]}" run --rm --no-deps -e RCLONE_CONFIG_TESTE_TYPE=local --entrypoint sh backup -c '
  set -eu
  pass=/run/secrets/backup.passphrase
  id=$(restic -r /backups/repo -p "$pass" --cache-dir /backups/cache snapshots --latest 1 --json \
    | grep -o "\"id\":\"[0-9a-f]*\"" | tail -n1 | cut -d"\"" -f4)
  test -n "$id"
  restic -r "$BACKUP_REMOTE" -p "$pass" --cache-dir /backups/cache snapshots --json \
    | grep -q "\"original\":\"$id\""
  echo "snapshot local $id copiado para $BACKUP_REMOTE"
'

echo "== retenção remota =="
"${COMPOSE[@]}" run --rm --no-deps -e RCLONE_CONFIG_TESTE_TYPE=local --entrypoint resticprofile backup \
  --config /etc/resticprofile/profiles.yaml --name externo forget

echo "== agenda com BACKUP_REMOTE =="
"${COMPOSE[@]}" run --rm --no-deps --entrypoint sh backup -c '
  set -eu
  rm -f /tmp/crontab
  resticprofile --config /etc/resticprofile/profiles.yaml schedule --all >/dev/null
  grep -Eq "^00 02 \* \* \*.*backup@db$" /tmp/crontab
  grep -Eq "^30 02 \* \* \*.*copy@db$" /tmp/crontab
  grep -Eq "^00 03 \* \* \*.*forget@externo$" /tmp/crontab
'

echo "== restauração a partir do repositório secundário =="
"${COMPOSE[@]}" --profile tools rm -sf db-restore >/dev/null 2>&1 || true
"${COMPOSE[@]}" --profile tools up -d --wait db-restore
"${COMPOSE[@]}" run --rm --no-deps -e RCLONE_CONFIG_TESTE_TYPE=local --entrypoint sh backup -c '
  set -eu
  restic -r "$BACKUP_REMOTE" -p /run/secrets/backup.passphrase --cache-dir /backups/cache dump latest /cooperativa.dump > /tmp/remoto.dump
  pg_restore --no-owner --exit-on-error --dbname=service=restore /tmp/remoto.dump
  psql --quiet service=restore --set=ON_ERROR_STOP=1 --file=/etc/resticprofile/invariants.sql
  rm -f /tmp/remoto.dump
'
"${COMPOSE[@]}" --profile tools exec -T db-restore psql -At -v ON_ERROR_STOP=1 -U postgres -d restore -f - < e2e/fingerprint.sql > "$TMP/remoto.txt"
diff -u "$TMP/origem.txt" "$TMP/remoto.txt"
echo "CÓPIA EXTERNA VÁLIDA: snapshot secundário confere com a origem"
