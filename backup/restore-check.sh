#!/bin/sh
# Restaura o último snapshot no banco VAZIO do serviço "restore" e valida as regras (CA-13).
set -eu
dump=$(mktemp)
trap 'rm -f "$dump"' EXIT
resticprofile --config /etc/resticprofile/profiles.yaml --quiet --name db dump latest /cooperativa.dump > "$dump"
if [ ! -s "$dump" ]; then
  echo "ERRO: resticprofile dump não produziu dados" >&2
  exit 1
fi
pg_restore --no-owner --exit-on-error --dbname=service=restore "$dump"
psql --quiet service=restore --set=ON_ERROR_STOP=1 --file=/etc/resticprofile/invariants.sql
echo "RESTAURAÇÃO VÁLIDA"
