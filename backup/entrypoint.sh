#!/bin/sh
set -eu
# Backup na partida: cobre o horário perdido com o contêiner parado. A falha fica visível no healthcheck.
resticprofile --config /etc/resticprofile/profiles.yaml --name db backup || echo "ERRO: backup inicial falhou" >&2
rm -f /tmp/crontab
resticprofile --config /etc/resticprofile/profiles.yaml schedule --all
exec supercronic /tmp/crontab
