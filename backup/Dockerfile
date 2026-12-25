ARG POSTGRES_MAJOR=18

FROM docker.io/restic/restic:0.18.1 AS restic
FROM docker.io/creativeprojects/resticprofile:0.33.1 AS resticprofile

FROM postgres:${POSTGRES_MAJOR}-alpine
# tzdata: agenda em America/Sao_Paulo; rclone: repositório remoto do restic; supercronic: executa a agenda gerada
RUN apk add --no-cache tzdata rclone supercronic \
 && mkdir -p /backups /resticprofile /etc/resticprofile \
 && chmod 0755 /etc/resticprofile && chown postgres:postgres /backups /resticprofile
COPY --from=restic /usr/bin/restic /usr/bin/restic
COPY --from=resticprofile /usr/bin/resticprofile /usr/bin/resticprofile
COPY --chmod=0644 profiles.yaml invariants.sql /etc/resticprofile/
COPY --chmod=0755 entrypoint.sh restore-check.sh /usr/local/bin/

ENV PGSERVICEFILE=/run/secrets/pg_service.conf \
    BACKUP_HOUR=02
USER postgres
VOLUME /backups
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 CMD ["sh", "-c", "find /backups/last-success -mmin -1560 | grep -q ."]
ENTRYPOINT ["entrypoint.sh"]
