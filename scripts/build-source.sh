#!/usr/bin/env bash
# Constrói as imagens locais de backend e front a partir dos repositórios irmãos.
# Requer ../gcc188-backend, ../gcc188-front e um PAT do GitHub com read:packages.
# Variáveis: GITHUB_ACTOR (usuário GitHub), GITHUB_TOKEN (PAT) e, opcionalmente,
# NODE_AUTH_TOKEN (se omitido, usa GITHUB_TOKEN ou secrets/npm_token).
set -euo pipefail
source "$(dirname "$0")/lib.sh"

BACKEND_DIR="${GCC188_BACKEND_DIR:-$ROOT/../gcc188-backend}"
FRONT_DIR="${GCC188_FRONT_DIR:-$ROOT/../gcc188-front}"
for dir in "$BACKEND_DIR" "$FRONT_DIR"; do
  if [ ! -d "$dir" ]; then
    echo "ERRO: repositório não encontrado: $dir (o modo --source espera os clones irmãos)." >&2
    exit 1
  fi
done
if [ ! -f "$BACKEND_DIR/Dockerfile.local" ] || [ ! -f "$FRONT_DIR/Dockerfile" ]; then
  echo "ERRO: Dockerfile.local do backend ou Dockerfile do front ausente nos repositórios irmãos." >&2
  exit 1
fi

if [ -z "${NODE_AUTH_TOKEN:-}" ] && [ -s secrets/npm_token ]; then
  NODE_AUTH_TOKEN="$(tr -d '\r\n' < secrets/npm_token)"
fi
if [ -z "${GITHUB_TOKEN:-}" ]; then
  GITHUB_TOKEN="${NODE_AUTH_TOKEN:-}"
fi
if [ -z "${NODE_AUTH_TOKEN:-}" ]; then
  NODE_AUTH_TOKEN="${GITHUB_TOKEN:-}"
fi
if [ -z "${GITHUB_TOKEN:-}" ] || [ -z "${NODE_AUTH_TOKEN:-}" ]; then
  cat >&2 <<'EOF'
ERRO: falta o token para baixar o pacote do contrato no GitHub Packages.
Crie um PAT com permissão read:packages e exporte:
  export GITHUB_ACTOR=seu-usuario
  export GITHUB_TOKEN=...
  # opcional: export NODE_AUTH_TOKEN=...  (ou grave em secrets/npm_token)
EOF
  exit 1
fi
if [ -z "${GITHUB_ACTOR:-}" ]; then
  echo "ERRO: defina GITHUB_ACTOR com seu usuário do GitHub (usado pelo Gradle no GitHub Packages)." >&2
  exit 1
fi

rt="$(runtime)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
umask 077
printf '%s' "$GITHUB_ACTOR" > "$tmp/github_actor"
printf '%s' "$GITHUB_TOKEN" > "$tmp/github_token"
printf '%s' "$NODE_AUTH_TOKEN" > "$tmp/npm_token"
chmod 600 "$tmp/github_actor" "$tmp/github_token" "$tmp/npm_token"

echo "Construindo backend (cooperativa-backend:source)..."
if [ "$rt" = docker ]; then
  DOCKER_BUILDKIT=1 docker build \
    --secret "id=github_actor,src=$tmp/github_actor" \
    --secret "id=github_token,src=$tmp/github_token" \
    -f "$BACKEND_DIR/Dockerfile.local" -t cooperativa-backend:source "$BACKEND_DIR"
else
  podman build \
    --secret "id=github_actor,src=$tmp/github_actor" \
    --secret "id=github_token,src=$tmp/github_token" \
    -f "$BACKEND_DIR/Dockerfile.local" -t cooperativa-backend:source "$BACKEND_DIR"
fi

echo "Construindo front (cooperativa-front:source)..."
if [ "$rt" = docker ]; then
  DOCKER_BUILDKIT=1 docker build \
    --secret "id=npm_token,src=$tmp/npm_token" \
    -f "$FRONT_DIR/Dockerfile" -t cooperativa-front:source "$FRONT_DIR"
else
  podman build \
    --secret "id=npm_token,src=$tmp/npm_token" \
    -f "$FRONT_DIR/Dockerfile" -t cooperativa-front:source "$FRONT_DIR"
fi
