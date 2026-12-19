#!/usr/bin/env bash
# Sobe o sistema: scripts/up.sh [dev|prod] [--source]  (padrão: dev). Espera os healthchecks ficarem saudáveis.
# Detecta Docker ou Podman automaticamente. Em dev usa a credencial local admin@teste.com / admin.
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

LOCAL_ADMIN_EMAIL='admin@teste.com'
LOCAL_ADMIN_PASSWORD='admin'
# Hash bcrypt (custo 12) de LOCAL_ADMIN_PASSWORD. O bootstrap do backend só cria o administrador no
# primeiro boot, então um banco já existente mantém a senha antiga; o UPDATE abaixo realinha
# a credencial local com a documentada. Mantenha este hash em sincronia com LOCAL_ADMIN_PASSWORD.
LOCAL_ADMIN_SENHA_HASH='{bcrypt}$2y$12$KurKHn.P7zlaDY1Qcdpaeeo8VdYpXZ64AOMuZgX9tWpzCQba/NjYC'

if [ ! -f .env ] || [ ! -d secrets ] || [ ! -f secrets/app.bootstrap.admin.email ] || [ ! -f secrets/app.bootstrap.admin.password ]; then
  if [ "$ENV" = dev ]; then
    ADMIN_EMAIL="$LOCAL_ADMIN_EMAIL" ADMIN_PASSWORD="$LOCAL_ADMIN_PASSWORD" "$ROOT/scripts/init-env.sh"
  else
    "$ROOT/scripts/init-env.sh"
  fi
fi
[ "$ENV" = prod ] || "$ROOT/scripts/mkcert.sh"

set_local_admin_secrets() {
  umask 077
  chmod u+w secrets/app.bootstrap.admin.email secrets/app.bootstrap.admin.password
  printf '%s' "$LOCAL_ADMIN_EMAIL" > secrets/app.bootstrap.admin.email
  printf '%s' "$LOCAL_ADMIN_PASSWORD" > secrets/app.bootstrap.admin.password
  chmod 444 secrets/app.bootstrap.admin.email secrets/app.bootstrap.admin.password
}

if [ "$ENV" = dev ]; then
  # Senha local curta documentada; a política de 12 caracteres continua valendo nos demais ambientes.
  export APP_AUTH_SENHA_MINIMA=4
  set_local_admin_secrets
fi

compose_for "$ENV"

if [ "$SOURCE" = true ]; then
  "$ROOT/scripts/build-source.sh"
  COMPOSE+=(-f compose.source.yaml)
else
  "${COMPOSE[@]}" pull --ignore-buildable
fi

"${COMPOSE[@]}" up -d --build --wait --wait-timeout 300

if [ "$ENV" = dev ]; then
  if [[ ",$(env_value COMPOSE_PROFILES)," == *",local-db,"* ]]; then
    # O administrador inicial nasce com troca de senha obrigatória; libera o acesso direto neste ambiente
    # local e garante a credencial documentada mesmo quando o banco já existia com outro e-mail/senha.
    DB_NAME="$(db_name)"
    DB_USER="$(cat secrets/spring.datasource.username)"
    DB_PASSWORD="$(cat secrets/spring.datasource.password)"
    "${COMPOSE[@]}" exec -T -e PGPASSWORD="$DB_PASSWORD" db \
      psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" -c \
      "UPDATE usuario SET email = '$LOCAL_ADMIN_EMAIL', senha_hash = '$LOCAL_ADMIN_SENHA_HASH', deve_trocar_senha = false, falhas_login = 0, bloqueado_ate = NULL WHERE id = (SELECT id FROM usuario WHERE papel = 'ADMINISTRADOR' ORDER BY id LIMIT 1)" >/dev/null
  else
    echo "AVISO: COMPOSE_PROFILES sem local-db; a credencial local não pôde ser ajustada no banco gerenciado." >&2
  fi
fi

"${COMPOSE[@]}" ps
if [ "$ENV" = prod ]; then
  echo "Acesse: https://$(env_value APP_DOMAIN)"
else
  echo "Acesse: https://localhost:8443"
fi
if [ "$ENV" = dev ]; then
  echo "Login local: $LOCAL_ADMIN_EMAIL / $LOCAL_ADMIN_PASSWORD"
fi
