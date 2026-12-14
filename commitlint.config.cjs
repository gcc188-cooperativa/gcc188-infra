// Conventional Commits com o componente como escopo, ex.: fix(proxy): corrigir CSP (RNF-19)
module.exports = {
  extends: ['@commitlint/config-conventional'],
  rules: {
    'scope-enum': [2, 'always', [
      'proxy', 'front', 'backend', 'db', 'backup', 'compose', 'e2e', 'perf',
      'observabilidade', 'scripts', 'versoes', 'ci', 'deps', 'docs',
      // Release Please usa o branch de destino como escopo (`chore(master): release ...`).
      'master', 'release',
    ]],
    'header-max-length': [2, 'always', 100],
    // Dependabot inclui tabelas e URLs no corpo; não há limite de largura no
    // Conventional Commits e o wrap manual quebra a renderização no GitHub.
    'body-max-line-length': [0, 'always'],
  },
};
