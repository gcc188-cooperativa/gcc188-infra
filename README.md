# gcc188-infra

Ambiente executável do sistema completo da cooperativa de transportes: **Docker Compose**, proxy reverso com **TLS**, backup e restauração, testes ponta a ponta, teste de desempenho e perfil opcional de observabilidade. Não publica artefato de _runtime_: uma **tag** deste repositório significa "um conjunto de versões de imagens que passou nos testes" (`versions.env`, D05).

```text
Navegador ──HTTPS──▶ Caddy (proxy) ──/──────▶ front   (Nginx, estáticos)
                         │  └────────/api/*─▶ backend (Spring Boot, :8080; Actuator :8081 interno)
                         │                         └─JDBC─▶ PostgreSQL ◀── backup (pg_dump agendado)
 rede `edge`: proxy, front, backend      rede `internal` (sem saída): backend, db, backup
```

Somente o proxy publica portas. Banco, backup e a porta de gestão do backend não são alcançáveis de fora.

## Início rápido (desenvolvimento)

Requisitos: Docker com Compose ≥ 2.24, `openssl`; opcional: [mkcert](https://github.com/FiloSottile/mkcert) (evita aviso do navegador).

```bash
scripts/up.sh dev            # gera .env, secrets/ e certificado; sobe tudo e espera os healthchecks
# https://localhost:8443
cat secrets/app.bootstrap.admin.email secrets/app.bootstrap.admin.password   # administrador inicial (troca obrigatória no 1º acesso)
scripts/down.sh dev          # para, preservando volumes
scripts/reset-dev.sh         # DESTRUTIVO: apaga banco e volumes locais
```

### Banco de dados de desenvolvimento (DataGrip)

No ambiente `dev`, o PostgreSQL fica publicado apenas em `127.0.0.1:5432` (`compose.dev.yaml`) e pode ser explorado por ferramentas como DataGrip, DBeaver ou `psql`:

```bash
scripts/db-credentials.sh    # host, porta, banco, usuário, senha e JDBC URL
scripts/seed-dev.sh          # massa de teste com 10 contratos
scripts/seed-dev.sh 1000     # massa do teste de desempenho (RNF-10)
```

O `seed-dev.sh` recria a massa a partir de `e2e/seed.sql` (remove antes somente os registros `seed*`/`Contrato de teste *`) e requer o administrador já criado pelo backend. A senha vem de `secrets/spring.datasource.password`, gerada por `scripts/init-env.sh`; o banco não é acessível fora de `127.0.0.1`.

### Execução local com Podman

Quando não há Docker, mas há Podman, instale o provider de Compose em
`~/.docker/cli-plugins/docker-compose` (qualquer release v2 do Docker Compose serve) e use:

```bash
scripts/up-local.sh          # constrói backend/front dos fontes, sobe tudo e libera o login local
# https://localhost:8443  →  admin@teste.com / admin
```

O overlay `compose.local.yaml` troca apenas o healthcheck do backend (a imagem local não traz
`thc`), reduz a senha mínima para 4 caracteres (credencial `admin@teste.com` / `admin`) e usa um socket da API
do Podman funcional mesmo após reboot da sessão. O build do front usa o `Dockerfile` versionado em
`gcc188-front`, que instala somente as dependências declaradas no `package.json`. O build do backend
continua usando `gcc188-backend/Dockerfile.local`, pois a imagem publicada é gerada via Paketo
(`bootBuildImage`) e não há Dockerfile de produção no repositório da API.

Sem instalar Java nem Node (RNF-15). O backend e o front vêm das imagens publicadas no GHCR nas versões de `versions.env`, que são públicas. O CI baixa o fonte da tag `FRONT_VERSION` e constrói o front localmente (`compose.ci.yaml`) para validar o `Dockerfile` do front; o ambiente local de desenvolvimento também constrói o front via `compose.local.yaml`. Para imagens privadas: `docker login ghcr.io`.

## Estrutura

```text
compose.yaml            # serviços base (sem portas); perfis: local-db (padrão), tools, observability
compose.dev.yaml        # 127.0.0.1:8443→443, Caddyfile.dev, certificado local, perfil Spring dev, db em 127.0.0.1:5432
compose.prod.yaml       # portas 80/443, domínio e ACME obrigatórios
versions.env            # versões das imagens e do PostgreSQL/Caddy (RNF-24/26)
.env.example            # variáveis não secretas → .env
secrets/                # (não versionado) arquivos de secrets
caddy/                  # Caddyfile (prod, ACME) e Caddyfile.dev (certificado local)
backup/                 # imagem com pg_dump agendado, retenção, restore-check, cópia externa opcional
observability/          # Loki + Alloy + Grafana (perfil opcional)
e2e/                    # Playwright (API e UI), k6, seed.sql, backup-test.sh
scripts/                # up, down, init-env, mkcert, backup-now, restore-check, reset-dev
docs/runbook.md         # operação: subir, atualizar, restaurar, rotacionar segredos, nuvem
.github/workflows/      # ci, e2e (reutilizável), e2e-edge (agendado), perf, governance, release
```

## Decisões implementadas

| Tema | Implementação |
|---|---|
| Mesma origem (D28) | `/` → front, `/api/*` → backend; sem CORS. `X-Request-Id` gerado pelo proxy |
| TLS (D29) | dev: mkcert (ou autoassinado); prod: ACME automático do Caddy (`caddy_data` persistente); HSTS só em prod; proxy → apps em HTTP na rede privada; `sslmode` do banco na URL JDBC |
| Cabeçalhos | HSTS, CSP (`frame-ancestors 'none'`), `nosniff`, `Referrer-Policy`; Actuator fora do proxy |
| Endurecimento | `cap_drop: ALL`, `no-new-privileges`, `read_only`, rede `internal: true`, limites de CPU/memória (padrão do RNF-10), _logs_ com rotação (`local`, 20 MB × 5) |
| Segredos (D31) | arquivos em `secrets/` montados em `/run/secrets/` e lidos por `configtree`; nada no Git |
| Backup (D37) | `pg_dump -Fc` diário 02:00 (`America/Sao_Paulo`); 7 diários, 4 semanais, 6 mensais; cópia externa criptografada opcional; `restore-check` em banco descartável |
| Nuvem (D27) | perfil `local-db` desligável + `sslmode=verify-full`; imagens OCI sem estado (ver runbook) |

## Contrato esperado das imagens

Estes pontos precisam ser cumpridos pelos repositórios `gcc188-backend` e `gcc188-front`:

- **backend:** porta 8080 (API) e 8081 (Actuator, `management.server.port`); imagem com `BP_HEALTH_CHECKER_ENABLED=true` (binário `thc`, usado no _healthcheck_ via `THC_PORT`/`THC_PATH`); lê secrets de `/run/secrets/` por `spring.config.import=optional:configtree:/run/secrets/` com os arquivos `spring.datasource.username`, `spring.datasource.password`, `app.auth.jwt-secret`, `app.bootstrap.admin.email`, `app.bootstrap.admin.password`; variáveis `SPRING_DATASOURCE_URL`, `APP_AUTH_COOKIE_SECURE`, `APP_TIMEZONE`; sistema de arquivos somente leitura (usa `/tmp`); aplica Flyway no _boot_; _logs_ JSON na saída padrão.
- **front:** Nginx sem privilégios na **8080** servindo estáticos, `GET /healthz` e retorno a `index.html`; compatível com `read_only` + `/tmp` gravável.
- **UI sob teste (Playwright):** campos rotulados "E-mail" e "Senha", botão "Entrar", rota `/login`, link de menu "Usuários" para o administrador. Ajuste `e2e/tests/sessao.ui.spec.ts` e `e2e/tests/rfweb.ui.spec.ts` se o front adotar outros textos.

## Testes

```bash
scripts/up.sh dev
cd e2e && npm ci && npx playwright install chromium
E2E_ADMIN_EMAIL="$(cat ../secrets/app.bootstrap.admin.email)" \
E2E_ADMIN_PASSWORD="$(cat ../secrets/app.bootstrap.admin.password)" npx playwright test   # projetos: api, ui
e2e/backup-test.sh dev                      # CA-13: semeia, faz backup, restaura em banco descartável e confere
e2e/k6/prepare.sh && set -a && . e2e/k6/.k6.env && set +a && k6 run e2e/k6/perf.js   # RNF-10 (semeie antes com contratos=1000)
```

A suíte promove a senha do administrador para `senha-forte-e2e-2026` no primeiro uso; `E2E_ADMIN_PASSWORD` continua sendo a senha inicial do bootstrap.

| Teste | Cobre |
|---|---|
| `seguranca.api.spec.ts` | CA-11 (CSRF), CA-12 (reuso de _refresh_), CA-15, atributos dos _cookies_, 401 e mensagem única de login, cabeçalhos e Actuator não exposto |
| `fluxo.api.spec.ts` | contrato → aprovação → baixa → repasse; CA-01 a CA-07 (parcial), matriz de papéis, concorrência |
| `sessao.ui.spec.ts` | exibição do _login_ em rotas protegidas, entrada, CA-10 |
| `rfweb.ui.spec.ts` | RF-WEB-03/04/05/06/07/10/11: listagens, filtros e paginação; validação junto ao campo; detalhe e transições do contrato; baixa e repasse; despesas; confirmações; consulta do cliente |
| `backup-test.sh` | CA-13, RN05 sobre o dump restaurado |
| `k6/perf.js` | RNF-10: p95 de listagens 800 ms, comandos 1 s, relatórios 2 s, massa de 1.000/12.000/5.000 |

## CI

- **PR:** `lint` (yamllint, hadolint, shellcheck, `docker compose config` nos 3 ambientes, Trivy, gate estrito de `versions.env`), `e2e` com o backend de `versions.env` e o front construído do fonte da tag `FRONT_VERSION`, `backup` (CA-13), `governance` (título e _commits_).
- **Agendado/manual:** `e2e-edge` roda diariamente com a imagem `edge` do backend e o `develop` do `gcc188-front` para testar o estado mais recente das aplicações.
- **Antes de cada release:** `perf` roda no PR de release do Release Please (ou manualmente).
- **Versão:** Release Please cria a tag `vX.Y.Z` e o `CHANGELOG.md`. Modelo de ramos: _trunk-based_ protegido — um único ramo de longa vida, `master`, com ramos curtos `feat/*`, `fix/*`, `docs/*`, `chore/*`, `ci/*`, `test/*` e `hotfix/*`, PR com revisão e verificações obrigatórias, _squash merge_. Commits: `tipo(escopo): descrição` (escopos em `commitlint.config.cjs`).

## Regras de uso do Git (tarefa #21)

- **Ramos:** _trunk-based_ protegido — `master` como único ramo de longa vida; ramos curtos `feat/*`, `fix/*`, `docs/*`, `chore/*`, `ci/*`, `test/*` e `hotfix/*` (até 2 dias úteis), PR com revisão e verificações obrigatórias, _squash merge_. Release Please cria a tag `vX.Y.Z` em `master`.
- **Commits:** _Conventional Commits_ `tipo(escopo): descrição (RF/RNF-xxx)`; escopos válidos em `commitlint.config.cjs` (`proxy`, `front`, `backend`, `db`, `backup`, `compose`, `e2e`, `perf`, `observabilidade`, `scripts`, `versoes`, `ci`, `deps`, `docs`). Ex.: `fix(proxy): corrigir CSP (RNF-19)`. Referência sugerida na tarefa: [iuricode/padrões-de-commits](https://github.com/iuricode/padroes-de-commits); adotamos Conventional Commits em vez disso por compatibilidade com commitlint, Release Please e geração automática de changelog.
- **Pastas:** Compose, `caddy/`, `backup/`, `observability/`, `e2e/`, `scripts/` e `docs/runbook.md` ficam aqui; a documentação de requisitos e design fica em `gcc188-docs`. `secrets/`, `certs/` e `.env` nunca são versionados.
- **`.gitignore`:** ignora artefatos locais, segredos e saídas de teste para evitar vazamento e ruído no repositório.
  - `.env`, `.env.*` (exceto `.env.example`), `secrets/`, `certs/`: segredos e configuração local sensível.
  - `node_modules/`: dependências do tooling Node.
  - `e2e/playwright-report/`, `e2e/test-results/`, `e2e/k6/.k6.env`: relatórios/resultados de testes e credenciais geradas pelo k6.
  - `.idea/`, `.vscode/`, `*.iml`, `*.log`, `.DS_Store`, `Thumbs.db`: metadados de IDE, logs e arquivos de SO.
- **Verificação:** `lefthook` executa `pre-commit` (yamllint, shellcheck, hadolint, `docker compose config`) e `commit-msg` (commitlint); o workflow `governance` valida título de PR e commits no CI.

## Limites desta entrega

Nada aqui foi executado contra Docker (o ambiente de desenvolvimento deste repositório não o tinha): a sintaxe YAML, o `yamllint`, o `shellcheck`, `bash -n` e o `init-env.sh` foram verificados, mas **`docker compose config`/`up`, o `restore-check`, o `seed.sql`, os testes Playwright e o k6 precisam do primeiro _run_ real** (o CI faz isso). Os testes de API também dependem de o backend cumprir o contrato `gcc188-api-contract`.
