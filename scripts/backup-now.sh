#!/usr/bin/env bash
# Backup imediato (fora do agendamento): scripts/backup-now.sh [dev|prod]
source "$(dirname "$0")/lib.sh"; compose_for "${1:-dev}"
# Opções do rclone exportadas no host (ex.: RCLONE_CONFIG_TESTE_TYPE=local no teste) chegam ao contêiner.
rclone_env=()
while IFS= read -r var; do
  case "$var" in
    RCLONE_CONFIG*) rclone_env+=(-e "$var") ;;
  esac
done < <(compgen -e)
"${COMPOSE[@]}" run --rm --no-deps "${rclone_env[@]}" --entrypoint resticprofile backup --config /etc/resticprofile/profiles.yaml --name db backup
backup_remote="${BACKUP_REMOTE-$(env_value BACKUP_REMOTE)}"
if [ -n "$backup_remote" ]; then
  "${COMPOSE[@]}" run --rm --no-deps "${rclone_env[@]}" --entrypoint resticprofile backup --config /etc/resticprofile/profiles.yaml --name db copy
fi
