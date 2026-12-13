## O que muda

<!-- Descreva a alteração de infraestrutura e o ambiente afetado (dev/ci/prod). -->

## Rastreabilidade

- **Requisitos:** RNF-NN / RF-XXX-NN
- **Cartão do Kanban:**
- **Design:** seção afetada

## Checklist

- [ ] `versions.env` aponta para versões fixas publicadas (sem `edge`/`latest`).
- [ ] `scripts/check-versions.sh` passa.
- [ ] `yamllint`, `shellcheck`, `hadolint` e `docker compose config` passam.
- [ ] e2e/backup verdes quando o compose ou as versões mudarem.
- [ ] Sem segredos, `.env` ou `secrets/` no diff.
- [ ] README/runbook atualizados quando o comportamento operacional mudar.
