# gcc188-infra

Ambiente executável do sistema completo da cooperativa de transportes: **Docker Compose**, proxy reverso com **TLS**, backup e restauração, testes ponta a ponta, teste de desempenho e perfil opcional de observabilidade. Não publica artefato de _runtime_: uma **tag** deste repositório representa um conjunto testado de versões de imagens fixadas em `versions.env` (D05).

```text
Navegador ──HTTPS──▶ Caddy (proxy) ──/──────▶ front   (Nginx, estáticos)
                         │  └────────/api/*─▶ backend (Spring Boot, :8080; Actuator :8081 interno)
                         │                         └─JDBC─▶ PostgreSQL ◀── backup (pg_dump agendado)
 rede `edge`: proxy, front, backend      rede `internal` (sem saída): backend, db, backup
```

Somente o proxy publica portas; banco, backup e a porta de gestão do backend não são acessíveis de fora.

## Início rápido (desenvolvimento)

Requisitos: Docker com Compose ≥ 2.24 ou Podman com o provider Compose em `~/.docker/cli-plugins/docker-compose`, e `openssl`; opcional: [mkcert](https://github.com/FiloSottile/mkcert) para evitar o aviso de certificado local.

```bash
scripts/up.sh dev            # gera .env, secrets/ e certificado; sobe tudo e espera os healthchecks
# https://localhost:8443  →  admin@teste.com / admin (credencial local de desenvolvimento)
scripts/down.sh dev          # para preservando volumes
scripts/reset-dev.sh         # DESTRUTIVO: apaga banco e volumes locais
```

O ambiente `dev` usa a credencial local fixa `admin@teste.com` / `admin`, sem troca obrigatória e com senha mínima reduzida apenas nesse fluxo; os demais ambientes usam as credenciais geradas em `secrets/` por `scripts/init-env.sh`.

## Operação em desenvolvimento

### Banco de dados (DataGrip, DBeaver ou `psql`)

No ambiente `dev`, o PostgreSQL é publicado apenas em `127.0.0.1:5432` (`compose.dev.yaml`):

```bash
scripts/db-credentials.sh    # host, porta, banco, usuário, senha e JDBC URL
scripts/seed-dev.sh          # massa de teste com 10 contratos
scripts/seed-dev.sh 1000     # massa do teste de desempenho (RNF-10)
```

O `seed-dev.sh` recria a massa a partir de `e2e/seed.sql` (removendo antes apenas registros `seed*`/`Contrato de teste *`) e exige o administrador já criado pelo backend. A senha vem de `secrets/spring.datasource.password`; o banco não é acessível fora de `127.0.0.1`.

### Docker ou Podman

`scripts/up.sh` detecta Docker ou Podman automaticamente. Sem Docker, instale o provider de Compose em `~/.docker/cli-plugins/docker-compose` (qualquer release v2 serve). Com Podman, `scripts/lib.sh` aplica `compose.local.yaml` (driver de log compatível, `oom_score_adj` e tmpfs de `/run/secrets`), usa o socket em `$XDG_RUNTIME_DIR/podman/podman.sock` (iniciando o serviço quando necessário) e ajusta rótulos SELinux dos diretórios montados.

O caminho padrão não exige Java nem Node (RNF-15) e sobe as imagens públicas do GHCR fixadas em `versions.env`, sem token. Para imagens privadas, use `docker login ghcr.io` ou `podman login ghcr.io`. O CI baixa o fonte da tag `FRONT_VERSION` e constrói o front localmente (`compose.ci.yaml`) para validar o `Dockerfile`; exceto no `e2e-edge`, que usa as imagens `edge` publicadas.

### Construir backend e front dos fontes (opcional)

Clone `gcc188-backend` e `gcc188-front` ao lado deste repositório e rode:

```bash
export GITHUB_ACTOR=seu-usuario
export GITHUB_TOKEN=...              # PAT com read:packages
scripts/up.sh dev --source           # constrói as imagens locais e sobe com compose.source.yaml
```

O modo `--source` usa `gcc188-backend/Dockerfile.local` e `gcc188-front/Dockerfile`, passando tokens como segredos de build (não ficam na imagem nem no repositório). O backend usa `Dockerfile.local` porque a imagem publicada é gerada por Paketo (`bootBuildImage`). Se o token do npm for diferente, defina `NODE_AUTH_TOKEN` ou grave-o em `secrets/npm_token` (ignorado pelo Git). O modo é exclusivo de `dev`; o caminho padrão permanece sem tokens.

## Estrutura

```text
compose.yaml            # serviços base (sem portas); perfis: local-db (padrão), tools, observability
compose.dev.yaml        # 127.0.0.1:8443→443, Caddyfile.dev, certificado local, perfil Spring dev, db em 127.0.0.1:5432
compose.local.yaml      # overlay automático do Podman (logging, oom_score_adj, tmpfs /run/secrets)
compose.source.yaml     # overlay do modo --source (imagens locais de backend/front)
compose.ci.yaml         # overlay do CI que constrói o front do fonte
compose.prod.yaml       # portas 80/443, domínio e ACME obrigatórios
versions.env            # versões das imagens e do PostgreSQL/Caddy (RNF-24/26)
.env.example            # variáveis não secretas → .env
secrets/, certs/        # (não versionados) credenciais e certificado local
caddy/                  # Caddyfile (prod, ACME) e Caddyfile.dev (certificado local)
backup/                 # imagem com pg_dump agendado, retenção, restore-check e cópia externa opcional
observability/          # Loki + Alloy + Grafana (perfil opcional)
e2e/                    # Playwright (API e UI), k6, seed.sql e backup-test.sh
scripts/                # up, down, init-env, mkcert, build-source, backup-now, restore-check, reset-dev, seed-dev
docs/runbook.md         # operação: subir, atualizar, restaurar, rotacionar segredos e nuvem
.github/workflows/      # ci, e2e, e2e-edge, perf, governance e release
```

## Decisões implementadas

| Tema | Implementação |
| --- | --- |
| Mesma origem (D28) | `/` → front, `/api/*` → backend; sem CORS; `X-Request-Id` gerado pelo proxy |
| TLS (D29) | dev: mkcert ou autoassinado; prod: ACME automático do Caddy (`caddy_data` persistente); HSTS só em prod; proxy → apps em HTTP na rede privada; `sslmode` na URL JDBC |
| Cabeçalhos e Actuator | HSTS, CSP (`frame-ancestors 'none'`), `nosniff`, `Referrer-Policy`; Actuator fora do proxy |
| Endurecimento | `cap_drop: ALL`, `no-new-privileges`, `read_only`, rede `internal: true`, limites de CPU/memória (RNF-10) e logs rotacionados (`local`, 20 MB × 5) |
| Segredos (D31) | arquivos em `secrets/` montados em `/run/secrets/` e lidos por `configtree`; nada no Git |
| Backup (D37) | `pg_dump -Fc` diário 02:00 (`America/Sao_Paulo`); 7 diários, 4 semanais, 6 mensais; cópia externa criptografada opcional; `restore-check` em banco descartável |
| Nuvem (D27) | perfil `local-db` desligável + `sslmode=verify-full`; imagens OCI sem estado (ver runbook) |
