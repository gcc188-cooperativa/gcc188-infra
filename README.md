# gcc188-infra

Ambiente executável do sistema completo da cooperativa de transportes: **Docker Compose**, proxy reverso com **TLS**, backup e restauração, testes ponta a ponta, teste de desempenho e perfil opcional de observabilidade. Não publica artefato de _runtime_: uma **tag** deste repositório representa um conjunto testado de versões de imagens fixadas em `versions.env` (D05).

```text
Navegador ──HTTPS──▶ Caddy (proxy) ──/──────▶ front   (Nginx, estáticos)
                         │  └────────/api/*─▶ backend (Spring Boot, :8080; Actuator :8081 interno)
                         │                         └─JDBC─▶ PostgreSQL ◀── backup (restic agendado)
 rede `edge`: proxy, front, backend      rede `internal` (sem saída): backend, db, backup
```

Somente o proxy publica portas; banco, backup e a porta de gestão do backend não são acessíveis de fora.

## Início rápido (desenvolvimento)

Requisitos: Docker com Compose ≥ 2.24 ou Podman com o provider Compose em `~/.docker/cli-plugins/docker-compose`, e `openssl`; opcional: [mkcert](https://github.com/FiloSottile/mkcert) para evitar o aviso de certificado local.

```bash
scripts/up.sh dev            # gera .env, secrets/ e certificado; sobe tudo e espera os healthchecks
# https://localhost:8443  →  administrador inicial em secrets/app.bootstrap.admin.email
# senha inicial em secrets/app.bootstrap.admin.password (troca obrigatória no primeiro acesso)
scripts/down.sh dev          # para preservando volumes
scripts/reset-dev.sh         # DESTRUTIVO: apaga banco e volumes locais
```

Todos os ambientes usam as credenciais geradas em `secrets/` por `scripts/init-env.sh`, com senha mínima de 12 caracteres e troca obrigatória no primeiro acesso. O administrador inicial é criado pelo bootstrap do backend no primeiro boot.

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

O caminho padrão não exige Java nem Node (RNF-15) e sobe as imagens públicas do GHCR fixadas em `versions.env`, sem token. O `scripts/up.sh` valida `GHCR_OWNER` antes do pull: um `.env` antigo com `GHCR_OWNER=org` falha com a correção sugerida. Para imagens privadas, use `docker login ghcr.io` ou `podman login ghcr.io`. O CI baixa o fonte da tag `FRONT_VERSION` e constrói o front localmente (`compose.ci.yaml`) para validar o `Dockerfile`; exceto no `e2e-edge`, que usa as imagens `edge` publicadas.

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
backup/                 # imagem com pg_dump, restic/resticprofile, retenção, restore-check e cópia externa opcional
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
| Segredos (D31) | arquivos em `secrets/` (diretório `0700`, arquivos `0444` para leitura pelo contêiner) montados em `/run/secrets/` e lidos por `configtree` ou pelos serviços (`pg_service.conf`, `backup.passphrase`); nada no Git. Em execução a passphrase do restic fica em `secrets/backup.passphrase` no host, não nos repositórios; uma cópia de recuperação é mantida fora do host, em local de acesso restrito |
| Backup (D37) | `pg_dump -Fc` diário às `BACKUP_HOUR` (02:00, `America/Sao_Paulo`) para repositório restic criptografado; retenção 7 diários, 4 semanais, 6 mensais; cópia externa opcional (`BACKUP_REMOTE`); `restore-check` restaura o último snapshot em banco descartável e valida RN05 (`invariants.sql`) |
| Nuvem (D27) | perfil `local-db` desligável + `sslmode=verify-full`; imagens OCI sem estado (ver runbook) |

A imagem `backup/` fixa `restic` e `resticprofile` por tag literal no `FROM` (`0.18.1` e `0.33.1`), formato que o Dependabot (`docker`, diretório `/backup`) pode atualizar por PR, e recebe `POSTGRES_MAJOR` de `versions.env` como argumento de build. `rclone` e `supercronic` são instalados via `apk add` sem versão fixa: o Alpine pode retirar versões antigas e quebrar um `apk add` fixado; não se usa digest, pois o restante do projeto fixa versões por tag. Todo PR que altera `backup/**` executa o teste de backup do CI, inclusive os abertos pelo Dependabot.

## Contrato esperado das imagens

Pontos que precisam ser cumpridos por `gcc188-backend` e `gcc188-front`:

- **Backend:** portas 8080 (API) e 8081 (Actuator); imagem com `BP_HEALTH_CHECKER_ENABLED=true` (binário `thc`, usado no healthcheck via `THC_PORT`/`THC_PATH`); lê secrets de `/run/secrets/` por `spring.config.import=optional:configtree:/run/secrets/` (`spring.datasource.username`, `spring.datasource.password`, `app.auth.jwt-secret`, `app.bootstrap.admin.email`, `app.bootstrap.admin.password`); variáveis `SPRING_DATASOURCE_URL`, `APP_AUTH_COOKIE_SECURE` e `APP_TIMEZONE`; sistema de arquivos somente leitura (usa `/tmp`); aplica Flyway no boot; logs JSON na saída padrão.
- **Front:** Nginx sem privilégios na **8080** servindo estáticos, `GET /healthz` e fallback para `index.html`; compatível com `read_only` + `/tmp` gravável.
- **UI sob teste (Playwright):** campos rotulados "E-mail" e "Senha", botão "Entrar", rota `/login` e link de menu "Usuários" para o administrador; barra superior com botão "Alternar tema claro/escuro" (refletido em `data-theme` no `<html>`) e botão "Menu do usuário <nome>" com itens "Mudar senha" e "Sair"; modal "Mudar senha" com campos "Senha atual", "Nova senha (mínimo de 12 caracteres)" e "Repita a nova senha", botões "Cancelar" e "Mudar senha" e aviso "Senha alterada." Ajuste `e2e/tests/sessao.ui.spec.ts` e `e2e/tests/rfweb.ui.spec.ts` se o front mudar esses textos.

## Testes

```bash
scripts/up.sh dev
cd e2e && npm ci && npx playwright install chromium
E2E_ADMIN_EMAIL="$(cat ../secrets/app.bootstrap.admin.email)" \
E2E_ADMIN_PASSWORD="$(cat ../secrets/app.bootstrap.admin.password)" npx playwright test   # projetos: api, ui
e2e/backup-test.sh dev                      # CA-13: semeia, faz backup, restaura, compara origem x restaurado e testa BACKUP_REMOTE (rclone local) em /backups/remote-test
e2e/k6/prepare.sh && set -a && . e2e/k6/.k6.env && set +a && k6 run e2e/k6/perf.js   # RNF-10 (semeie antes com 1000 contratos)
```

A suíte troca a senha inicial do administrador por uma senha efêmera derivada da senha de bootstrap (ou definida em `E2E_ADMIN_FINAL_PASSWORD` pelo ambiente); `E2E_ADMIN_PASSWORD` continua sendo a senha inicial do bootstrap. `e2e/k6/prepare.sh` gera senhas aleatórias e as guarda apenas em `e2e/k6/.k6.env` (`0600`), reutilizando-as nas execuções seguintes.

| Teste | Cobre |
| --- | --- |
| `seguranca.api.spec.ts` | CA-11 (CSRF), CA-12 (reuso de refresh), CA-15, atributos dos cookies, 401 e mensagem única de login, cabeçalhos e Actuator não exposto |
| `fluxo.api.spec.ts` | contrato → aprovação → baixa → repasse; CA-01 a CA-07 (parcial), matriz de papéis e concorrência |
| `sessao.ui.spec.ts` | exibição do login em rotas protegidas, entrada, CA-10, menu do usuário, tema claro/escuro e troca de senha pelo modal |
| `rfweb.ui.spec.ts` | RF-WEB-03/04/05/06/07/10/11: listagens, filtros, paginação, validação junto ao campo, transições do contrato, baixa e repasse, despesas, confirmações e consulta do cliente |
| `backup-test.sh` | CA-13: compara contagens/somas entre origem e restauração, valida RN05 (`invariants.sql`), cópia externa via `BACKUP_REMOTE` (rclone local em `/backups/remote-test`), retenção remota, agenda condicional e restauração do repositório secundário; sem rede externa, o diretório de teste é removido por `trap` |
| `k6/perf.js` | RNF-10: p95 de listagens 800 ms, comandos 1 s e relatórios 2 s com massa de 1.000/12.000/5.000 |

## CI e releases

- **PR:** `lint` (yamllint, hadolint, shellcheck, gate estrito de `versions.env`, `docker compose config` em dev/ci/source/prod e Trivy), `e2e` (Playwright com backend de `versions.env` e front construído do fonte da tag `FRONT_VERSION`, e backup/restauração CA-13), `perf` (somente no PR de release ou manual) e `governance` (título e commits).
- **Agendado/manual:** `e2e-edge` roda diariamente (ou sob demanda) com as imagens `edge` de backend e front no GHCR, testando o estado mais recente das aplicações.
- **Versão:** o Release Please abre o PR de release (`VERSION` e `CHANGELOG.md`) a cada push em `master`; ao integrá-lo, cria a tag `vX.Y.Z`. O workflow `release.yml` executa antes o gate de `versions.env`. Alterações de versão entram por PR em `versions.env`.
- **Validação:** o CI valida sintaxe, compose, hardening e versões e executa o sistema em Docker Compose nos testes Playwright e de backup/restauração, além de agendar o `e2e-edge` e rodar o k6 antes das releases.

## Fluxo de trabalho

Regras de uso do Git (item #21 da lista de tarefas da disciplina):

- **Ramos:** _trunk-based_ protegido — `master` como único ramo de longa vida; ramos curtos `docs/*`, `feat/*`, `fix/*`, `chore/*`, `ci/*`, `test/*` e `hotfix/*` (até 2 dias úteis), PR revisado, verificações obrigatórias e _squash merge_. Release Please cria a tag `vX.Y.Z` em `master`.
- **Commits:** Conventional Commits `tipo(escopo): descrição (RF/RNF-xxx)`, com escopos válidos em `commitlint.config.cjs` (`proxy`, `front`, `backend`, `db`, `backup`, `compose`, `e2e`, `perf`, `observabilidade`, `scripts`, `versoes`, `ci`, `deps`, `docs`). Exemplo: `fix(proxy): corrigir CSP (RNF-19)`.
- **Pastas e segredos:** Compose, `caddy/`, `backup/`, `observability/`, `e2e/`, `scripts/` e `docs/runbook.md` ficam aqui; requisitos e Design ficam em `gcc188-docs`. `secrets/`, `certs/` e `.env` nunca são versionados.
- **Verificação local:** `lefthook` executa `pre-commit` (yamllint, shellcheck, hadolint e `docker compose config`) e `commit-msg` (commitlint); o CI repete as verificações e valida título de PR e commits.
