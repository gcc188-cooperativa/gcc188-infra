#!/bin/sh
set -eu
# Backup na partida: cobre o horário perdido com o contêiner parado. A falha fica visível no healthcheck.
resticprofile --name db backup || echo "ERRO: backup inicial falhou" >&2
rm -f /tmp/crontab
resticprofile schedule --all
exec supercronic /tmp/crontab
