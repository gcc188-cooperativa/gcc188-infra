#!/usr/bin/env bash
# Prepara credenciais para o k6: troca a senha inicial do administrador e cria um usuário FINANCEIRO.
# Saída: arquivo e2e/k6/.k6.env com ADMIN_EMAIL, ADMIN_SENHA, FIN_EMAIL, FIN_SENHA.
# Uso: e2e/k6/prepare.sh [https://localhost:8443]
set -euo pipefail
cd "$(dirname "$0")/../.."
BASE="${1:-https://localhost:8443}"; API="$BASE/api/v1"
JAR="$(mktemp)"; CORPO="$(mktemp)"
trap 'rm -f "$JAR" "$CORPO"' EXIT
umask 077
ADMIN_EMAIL="$(cat secrets/app.bootstrap.admin.email)"; INICIAL="$(cat secrets/app.bootstrap.admin.password)"
NOVA="perf-senha-forte-2026"; FIN_EMAIL="perf-fin@e2e.local"; FIN_SENHA="perf-senha-forte-2026"
post() { # url json -> imprime o status HTTP; corpo fica em $CORPO
  local xsrf
  xsrf="$(awk '$6=="XSRF-TOKEN"{print $7}' "$JAR" | tail -1)"
  curl -sk -b "$JAR" -c "$JAR" -H 'Content-Type: application/json' -H "X-XSRF-TOKEN: $xsrf" \
    -o "$CORPO" -w '%{http_code}' -X POST "$API$1" -d "$2"
}
login() { # email senha -> imprime o status HTTP
  rm -f "$JAR"
  curl -sk -c "$JAR" -H 'Content-Type: application/json' -o "$CORPO" -w '%{http_code}' \
    -X POST "$API/auth/login" -d "{\"email\":\"$1\",\"senha\":\"$2\"}"
}
falhar() { echo "ERRO: $1 (HTTP $2): $(cat "$CORPO")" >&2; exit 1; }

http="$(login "$ADMIN_EMAIL" "$NOVA")"
if [ "$http" != 200 ]; then
  http="$(login "$ADMIN_EMAIL" "$INICIAL")"
  [ "$http" = 200 ] || falhar "login do administrador falhou" "$http"
  http="$(post /auth/alterar-senha "{\"senha_atual\":\"$INICIAL\",\"nova_senha\":\"$NOVA\"}")"
  [ "$http" = 204 ] || falhar "troca de senha do administrador falhou" "$http"
  http="$(login "$ADMIN_EMAIL" "$NOVA")"
  [ "$http" = 200 ] || falhar "login do administrador com a nova senha falhou" "$http"
fi

http="$(post /usuarios "{\"nome\":\"Perf Financeiro\",\"email\":\"$FIN_EMAIL\",\"senha\":\"senha-temporaria-perf\",\"papel\":\"FINANCEIRO\"}")"
case "$http" in
  201) ;;
  409) echo "Usuário financeiro já existe; reutilizando." >&2 ;;
  *) falhar "criação do usuário financeiro falhou" "$http" ;;
esac

http="$(login "$FIN_EMAIL" "senha-temporaria-perf")"
if [ "$http" = 200 ]; then
  http="$(post /auth/alterar-senha "{\"senha_atual\":\"senha-temporaria-perf\",\"nova_senha\":\"$FIN_SENHA\"}")"
  [ "$http" = 204 ] || falhar "troca de senha do financeiro falhou" "$http"
elif [ "$http" = 401 ] || [ "$http" = 403 ]; then
  http="$(login "$FIN_EMAIL" "$FIN_SENHA")"
  [ "$http" = 200 ] || falhar "login do financeiro com a senha final falhou" "$http"
else
  falhar "login do financeiro com a senha temporária falhou" "$http"
fi
http="$(login "$FIN_EMAIL" "$FIN_SENHA")"
[ "$http" = 200 ] || falhar "login do financeiro falhou" "$http"

install -m 600 /dev/null e2e/k6/.k6.env
printf 'ADMIN_EMAIL=%s\nADMIN_SENHA=%s\nFIN_EMAIL=%s\nFIN_SENHA=%s\n' "$ADMIN_EMAIL" "$NOVA" "$FIN_EMAIL" "$FIN_SENHA" > e2e/k6/.k6.env
chmod 600 e2e/k6/.k6.env
echo "credenciais gravadas em e2e/k6/.k6.env"
