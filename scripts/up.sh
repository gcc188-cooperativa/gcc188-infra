#!/usr/bin/env bash
# Sobe o sistema: scripts/up.sh [dev|prod] [--source]  (padrão: dev). Espera os healthchecks ficarem saudáveis.
# Detecta Docker ou Podman automaticamente. O administrador inicial vem do bootstrap com senha gerada.
# --source (somente dev): constrói backend e front a partir dos repositórios irmãos; exige token read:packages.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

ENV="dev"
SOURCE=false
for arg in "$@"; do
  case "$arg" in
    dev|prod|ci) ENV="$arg" ;;
    --source) SOURCE=true ;;
    -h|--help) echo "Uso: scripts/up.sh [dev|prod] [--source]"; exit 0 ;;
    *) echo "Argumento inválido: $arg (uso: scripts/up.sh [dev|prod] [--source])" >&2; exit 1 ;;
  esac
done
if [ "$SOURCE" = true ] && [ "$ENV" != dev ]; then
  echo "ERRO: --source só é suportado no ambiente dev." >&2
  exit 1
fi

if [ ! -f .env ] || [ ! -d secrets ] || [ ! -f secrets/app.bootstrap.admin.email ] || [ ! -f secrets/app.bootstrap.admin.password ]; then
  "$ROOT/scripts/init-env.sh"
fi
[ "$ENV" = prod ] || "$ROOT/scripts/mkcert.sh"

if [ "$SOURCE" != true ]; then
  validate_ghcr_owner
fi
compose_for "$ENV"

if [ "$SOURCE" = true ]; then
  "$ROOT/scripts/build-source.sh"
  COMPOSE+=(-f compose.source.yaml)
else
  if ! "${COMPOSE[@]}" pull --ignore-buildable; then
    echo "ERRO: não foi possível baixar as imagens de ghcr.io/$(ghcr_owner)/gcc188-{front,backend}." >&2
    echo "Confira GHCR_OWNER (padrão: $DEFAULT_GHCR_OWNER), as tags em versions.env e a conectividade; para imagens privadas, use docker login ghcr.io ou podman login ghcr.io." >&2
    exit 1
  fi
fi

"${COMPOSE[@]}" up -d --build --wait --wait-timeout 300

"${COMPOSE[@]}" ps
if [ "$ENV" = prod ]; then
  echo "Acesse: https://$(env_value APP_DOMAIN)"
else
  echo "Acesse: https://localhost:8443"
fi
if [ "$ENV" = dev ]; then
  echo "Administrador inicial: $(cat secrets/app.bootstrap.admin.email) (senha em secrets/app.bootstrap.admin.password; troca obrigatória no 1º acesso)"
fi
