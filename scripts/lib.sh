#!/usr/bin/env bash
# Funções comuns: runtime (Docker/Podman), socket do Podman, rótulos SELinux e Compose.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

runtime() {
  if [ -n "${GCC188_RUNTIME:-}" ]; then
    case "$GCC188_RUNTIME" in
      docker|podman)
        if ! command -v "$GCC188_RUNTIME" >/dev/null 2>&1; then
          echo "ERRO: GCC188_RUNTIME=$GCC188_RUNTIME, mas '$GCC188_RUNTIME' não está no PATH" >&2
          exit 1
        fi
        printf '%s\n' "$GCC188_RUNTIME"
        return
        ;;
      *)
        echo "ERRO: GCC188_RUNTIME inválido: $GCC188_RUNTIME (use docker ou podman)" >&2
        exit 1
        ;;
    esac
  fi
  if command -v docker >/dev/null 2>&1; then
    printf 'docker\n'
  elif command -v podman >/dev/null 2>&1; then
    printf 'podman\n'
  else
    echo "ERRO: Docker ou Podman não encontrado no PATH." >&2
    exit 1
  fi
}

env_value() { # $1 = nome da variável em .env
  [ -f .env ] || return 0
  sed -n "s/^$1=//p" .env | tail -n 1
}

DEFAULT_GHCR_OWNER="gcc188-cooperativa"

ghcr_owner() { # GHCR_OWNER do ambiente ou do .env (o ambiente tem precedência no Compose)
  local owner="${GHCR_OWNER:-}"
  if [ -z "$owner" ]; then
    owner="$(env_value GHCR_OWNER)"
  fi
  printf '%s\n' "$owner"
}

ghcr_owner_ok() {
  case "$(ghcr_owner)" in
    ""|org) return 1 ;;
    *) return 0 ;;
  esac
}

validate_ghcr_owner() {
  local owner
  owner="$(ghcr_owner)"
  case "$owner" in
    "")
      echo "ERRO: GHCR_OWNER não definido em .env nem no ambiente." >&2
      ;;
    org)
      echo "ERRO: GHCR_OWNER=org é o valor de exemplo antigo e não contém as imagens publicadas." >&2
      ;;
    *) return 0 ;;
  esac
  echo "Defina GHCR_OWNER=$DEFAULT_GHCR_OWNER em .env (ou exporte GHCR_OWNER):" >&2
  echo "  sed -i 's/^GHCR_OWNER=.*/GHCR_OWNER=$DEFAULT_GHCR_OWNER/' .env" >&2
  return 1
}

db_name() {
  local nome
  nome="$(env_value DB_NAME)"
  printf '%s\n' "${nome:-cooperativa}"
}

podman_api_ok() {
  local sock="$1"
  [ -S "$sock" ] || return 1
  if command -v curl >/dev/null 2>&1; then
    curl -fsS --max-time 2 --unix-socket "$sock" http://d/_ping >/dev/null 2>&1
  fi
}

ensure_podman_api() {
  if [ -n "${DOCKER_HOST:-}" ]; then
    return 0
  fi

  local runtime_dir sock candidate
  if [ "$(id -u)" -eq 0 ] && [ -z "${XDG_RUNTIME_DIR:-}" ]; then
    runtime_dir=/run/podman
  else
    runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/podman"
  fi
  sock="$runtime_dir/podman.sock"

  for candidate in "$sock" /run/podman/podman.sock; do
    if podman_api_ok "$candidate"; then
      export DOCKER_HOST="unix://$candidate"
      return 0
    fi
  done

  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user start podman.socket >/dev/null 2>&1 || true
    for _ in {1..25}; do
      if podman_api_ok "$sock"; then
        export DOCKER_HOST="unix://$sock"
        return 0
      fi
      sleep 0.2
    done
  fi

  mkdir -p "$runtime_dir"
  chmod 700 "$runtime_dir" 2>/dev/null || true
  rm -f "$sock"
  nohup podman system service --time=0 "unix://$sock" >"$runtime_dir/podman-service.log" 2>&1 &
  for _ in {1..50}; do
    if podman_api_ok "$sock"; then
      export DOCKER_HOST="unix://$sock"
      return 0
    fi
    sleep 0.2
  done

  echo "ERRO: API do Podman indisponível em $sock (veja $runtime_dir/podman-service.log); inicie 'systemctl --user start podman.socket' ou defina DOCKER_HOST." >&2
  exit 1
}

ensure_selinux_labels() {
  if [ ! -r /sys/fs/selinux/enforce ] || [ "$(cat /sys/fs/selinux/enforce)" != 1 ]; then
    return 0
  fi
  if ! command -v chcon >/dev/null 2>&1; then
    return 0
  fi

  local paths=() path
  for path in secrets certs caddy; do
    if [ -e "$path" ]; then
      paths+=("$path")
    fi
  done
  if [ "${#paths[@]}" -eq 0 ]; then
    return 0
  fi
  if ! chcon -R -t container_file_t "${paths[@]}" 2>/dev/null; then
    echo "AVISO: não foi possível aplicar o rótulo SELinux container_file_t em: ${paths[*]}" >&2
  fi
}

compose_for() {
  local env="${1:-dev}" rt
  if [ ! -f .env ]; then
    echo "Falta .env: execute scripts/init-env.sh" >&2
    exit 1
  fi
  rt="$(runtime)"
  if [ "$rt" = docker ]; then
    COMPOSE=(docker compose --env-file versions.env --env-file .env -f compose.yaml)
  else
    ensure_podman_api
    COMPOSE=(podman compose --env-file versions.env --env-file .env -f compose.yaml)
  fi
  case "$env" in
    dev) COMPOSE+=(-f compose.dev.yaml) ;;
    ci)
      COMPOSE+=(-f compose.dev.yaml)
      # No e2e-edge o front vem da imagem `edge` do GHCR; nos demais fluxos de CI
      # construímos do fonte da tag para validar o Dockerfile do front.
      if [ "${GCC188_CI_EDGE:-false}" != true ]; then
        COMPOSE+=(-f compose.ci.yaml)
      fi
      ;;
    prod) COMPOSE+=(-f compose.prod.yaml) ;;
    *) echo "Ambiente inválido: $env (use dev, prod ou ci)" >&2; exit 1 ;;
  esac
  if [ "$rt" = podman ]; then
    COMPOSE+=(-f compose.local.yaml)
  fi
  ensure_selinux_labels
}
