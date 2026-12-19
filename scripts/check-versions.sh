#!/usr/bin/env bash
# Gate de versões (D5/D6): uma tag deste repositório só representa "um sistema que
# funciona" se versions.env fixar tags publicadas, e não flutuantes como `edge`.
#
# Bloqueante:
#   - BACKEND_VERSION ou FRONT_VERSION vazio;
#   - BACKEND_VERSION ou FRONT_VERSION em tag flutuante (edge, latest, branch);
#   - existência das imagens no GHCR (as imagens publicadas são públicas).
# Para conferir apenas as versões, sem consultar o GHCR (uso local pontual):
#   CHECK_VERSIONS_STRICT_IMAGES=false scripts/check-versions.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSIONS_FILE="${VERSIONS_FILE:-versions.env}"
STRICT_IMAGES="${CHECK_VERSIONS_STRICT_IMAGES:-true}"
FLUTUANTES=" edge latest master main develop "

erros=0
avisos=0

erro() { echo "ERRO: $*" >&2; erros=$((erros + 1)); }
aviso() { echo "AVISO: $*" >&2; avisos=$((avisos + 1)); }

valor() { sed -n "s/^$1=//p" "$VERSIONS_FILE" | tail -n 1; }

[ -f "$VERSIONS_FILE" ] || { echo "ERRO: $VERSIONS_FILE não encontrado" >&2; exit 1; }

# Fixa o dono do GHCR como o Compose faz: GHCR_OWNER do ambiente, do .env ou o padrão.
owner() {
  local o="${GHCR_OWNER:-}"
  if [ -z "$o" ] && [ -f .env ]; then
    o="$(sed -n 's/^GHCR_OWNER=//p' .env | tail -n 1)"
  fi
  echo "${o:-gcc188-cooperativa}"
}

# 0 = existe; 1 = não existe/ilegível; 2 = ferramenta ausente.
imagem_existe() {
  local ref="$1"
  if command -v skopeo >/dev/null 2>&1; then
    skopeo inspect "docker://$ref" >/dev/null 2>&1
  elif command -v docker >/dev/null 2>&1; then
    docker manifest inspect "$ref" >/dev/null 2>&1
  else
    return 2
  fi
}

validar() { # $1 = variável, $2 = imagem
  local var="$1" imagem="$2" v
  v="$(valor "$var")"
  if [ -z "$v" ]; then
    erro "$var vazio em $VERSIONS_FILE"
    return
  fi
  case "$FLUTUANTES" in
    *" $v "*) erro "$var=$v é uma tag flutuante; fixe uma versão publicada (X.Y.Z ou vX.Y.Z)"; return ;;
  esac
  if ! [[ "$v" =~ ^v?[0-9]+(\.[0-9]+){1,2}([-+][0-9A-Za-z.-]+)?$ ]]; then
    aviso "$var=$v não segue X.Y.Z/vX.Y.Z; confirme que é uma tag de release"
  fi

  local ref rc=0
  ref="ghcr.io/$(owner)/$imagem:$v"
  imagem_existe "$ref" || rc=$?
  case "$rc" in
    0) echo "ok: $ref" ;;
    2)
      if [ "$STRICT_IMAGES" = true ]; then
        erro "sem skopeo/docker para conferir $ref"
      else
        aviso "sem skopeo/docker para conferir $ref (conferência estrita desativada)"
      fi
      ;;
    *)
      if [ "$STRICT_IMAGES" = true ]; then
        erro "imagem $ref não encontrada no GHCR (confirme a publicação ou o acesso)"
      else
        aviso "imagem $ref não encontrada; conferência estrita desativada por CHECK_VERSIONS_STRICT_IMAGES=false"
      fi
      ;;
  esac
}

validar BACKEND_VERSION gcc188-backend
validar FRONT_VERSION gcc188-front

if [ "$erros" -gt 0 ]; then
  echo "check-versions: $erros erro(s), $avisos aviso(s)" >&2
  exit 1
fi
echo "check-versions: versions.env válido ($avisos aviso(s))"
