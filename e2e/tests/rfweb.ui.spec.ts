import { test, expect, type Page } from '@playwright/test';
import {
  Sessao,
  admin,
  criarCliente,
  criarCooperado,
  cnpjValido,
  cpfValido,
  ADMIN_EMAIL,
  ADMIN_FINAL_PASSWORD,
  senhaTemporaria,
} from './api';

// Testes de caixa-preta dos requisitos RF-WEB-03, 04, 05, 06, 07, 10 e 11.
// A massa é criada pela API (setup) e o comportamento é verificado só pela interface, como um usuário faria.
// O banco é compartilhado entre os testes: cada execução usa nomes/e-mails/datas únicos para não colidir.

const uid = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
const pad = (id: number) => String(id).padStart(4, '0');
const hoje = () => new Date().toISOString().slice(0, 10);

let admP: Promise<Sessao> | undefined;
const getAdm = () => (admP ??= admin());

type Cooperado = { id: number; matricula: string; nome: string };
type Cliente = { id: number; nome: string };
type Fixtures = {
  adm: Sessao;
  mot: Sessao;
  cooperado: Cooperado;
  emailMot: string;
  cliente: Cliente;
  emailCli: string;
};
let fixturesP: Promise<Fixtures> | undefined;

/** Cooperado, cliente e sessões de motorista/cliente compartilhados pelos testes. */
function fixtures(): Promise<Fixtures> {
  return (fixturesP ??= (async () => {
    const adm = await getAdm();
    const { cooperado, email: emailMot, senha: senhaMot } = await criarCooperado(adm);
    const { cliente, email: emailCli, senha: senhaCli } = await criarCliente(adm);
    const mot = await Sessao.entrar(emailMot, senhaMot);
    // Conclui a troca obrigatória para que o login pela interface use a senha final.
    await Sessao.entrar(emailCli, senhaCli);
    return { adm, mot, cooperado, emailMot, cliente, emailCli };
  })());
}

/** Cria um contrato como motorista (permite a aprovação posterior pelo administrador). */
async function criarContrato(opts: {
  descricao: string;
  inicio?: string;
  parcelas?: number;
  valorTotal?: number;
  taxaValor?: number;
  clienteId?: number;
  submeter?: boolean;
  aprovar?: boolean;
}) {
  const f = await fixtures();
  const r = await f.mot.enviar('post', '/contratos', {
    cooperado_id: f.cooperado.id,
    cliente_id: opts.clienteId ?? f.cliente.id,
    descricao: opts.descricao,
    valor_total: opts.valorTotal ?? 3000,
    modalidade: 'MENSAL',
    num_parcelas: opts.parcelas ?? 3,
    dia_vencimento: 10,
    data_inicio: opts.inicio ?? '2030-01-01',
    taxa_tipo: 'PERCENTUAL',
    taxa_valor: opts.taxaValor ?? 10,
  });
  expect(r.status(), await r.text()).toBe(201);
  const contrato = await r.json();
  if (opts.submeter !== false) {
    const s = await f.mot.enviar('post', `/contratos/${contrato.id}/submissao`);
    expect(s.status(), await s.text()).toBe(200);
  }
  if (opts.aprovar) {
    const a = await f.adm.enviar('post', `/contratos/${contrato.id}/aprovacao`);
    expect(a.status(), await a.text()).toBe(200);
  }
  return contrato as { id: number };
}

/** Cria um usuário com e-mail conhecido e devolve a sessão já com a senha final. */
async function criarUsuarioComSenha(papel: 'FINANCEIRO' | 'ADMINISTRADOR', email: string) {
  const adm = await getAdm();
  const senha = senhaTemporaria();
  const r = await adm.enviar('post', '/usuarios', {
    nome: `E2E ${papel} ${uid()}`,
    email,
    senha,
    papel,
  });
  expect(r.status(), await r.text()).toBe(201);
  return Sessao.entrar(email, senha);
}

const menuUsuario = (page: Page) => page.getByRole('button', { name: /^Menu do usuário / });

async function entrar(page: Page, email: string, senha = ADMIN_FINAL_PASSWORD) {
  await page.goto('/login');
  await page.getByLabel(/e-mail/i).fill(email);
  await page.getByLabel(/senha/i).fill(senha);
  await page.getByRole('button', { name: /^entrar$/i }).click();
  await expect(page.getByRole('button', { name: 'Sair' }).or(menuUsuario(page))).toBeVisible();
}

async function sair(page: Page) {
  const direto = page.getByRole('button', { name: 'Sair' });
  if (await direto.isVisible().catch(() => false)) {
    await direto.click();
  } else {
    await menuUsuario(page).click();
    await page.getByRole('menuitem', { name: 'Sair' }).click();
  }
  await expect(page.getByRole('button', { name: /^entrar$/i })).toBeVisible();
}

const linha = (page: Page, texto: string) => page.locator('tbody tr').filter({ hasText: texto }).first();
const badge = (page: Page, texto: string) => page.locator('.badge').filter({ hasText: texto }).first();

/**
 * Troca um filtro de servidor e espera a listagem recarregar, para não ler linhas da consulta anterior.
 */
async function filtrar(page: Page, rotulo: string, valor: string, url: RegExp) {
  const resposta = page.waitForResponse((r) => url.test(r.url()) && r.request().method() === 'GET');
  await page.getByLabel(rotulo, { exact: true }).selectOption(valor);
  await resposta;
}

/**
 * Procura uma linha na listagem paginada. Espera a consulta atual renderizar, volta para a primeira
 * página e avança até encontrá-la: a massa criada em execuções anteriores pode ocupar outras páginas.
 */
async function procurarLinha(page: Page, texto: string, url: RegExp) {
  const alvo = () => page.locator('tbody tr').filter({ hasText: texto });

  // Após navegar/salvar, a tabela monta vazia e só depois recebe a resposta: espere o primeiro estado.
  await expect(
    page.locator('tbody tr').first().or(page.getByText(/Nenhum[ao]? /).first()),
  ).toBeVisible({ timeout: 15000 });

  // Garante que a busca parte da primeira página (um filtro pode ter mantido uma página antiga).
  const anterior = page.getByRole('button', { name: 'Anterior' });
  for (let i = 0; i < 100; i++) {
    if (!(await anterior.isVisible().catch(() => false))) break;
    if (!(await anterior.isEnabled())) break;
    const resposta = page.waitForResponse((r) => url.test(r.url()) && r.request().method() === 'GET');
    await anterior.click();
    await resposta;
  }

  const proxima = page.getByRole('button', { name: 'Próxima' });
  for (let i = 0; i < 100; i++) {
    if (await alvo().count()) return alvo().first();
    if (!(await proxima.isVisible().catch(() => false))) break;
    if (!(await proxima.isEnabled())) break;
    const resposta = page.waitForResponse((r) => url.test(r.url()) && r.request().method() === 'GET');
    await proxima.click();
    await resposta;
  }
  await expect(alvo().first()).toBeVisible();
  return alvo().first();
}

// ---------------------------------------------------------------------------------------------
// RF-WEB-03 — listagens com paginação, filtros e ordenação
// ---------------------------------------------------------------------------------------------

test('RF-WEB-03: despesas paginam, filtram por categoria e buscam na descrição', async ({ page }) => {
  const adm = await getAdm();
  const run = uid();
  // Data no futuro distante: garante que a massa desta execução fique nas primeiras páginas.
  const data = new Date(4102444800000 + (Date.now() % 1_000_000_000)).toISOString().slice(0, 10);
  const criadas: number[] = [];
  for (let i = 1; i <= 21; i++) {
    const r = await adm.enviar('post', '/despesas', {
      origem: 'COOPERATIVA',
      categoria: i % 2 ? 'COMBUSTIVEL' : 'PEDAGIO',
      descricao: `E2E ${run} despesa ${String(i).padStart(2, '0')}`,
      valor: 10 + i,
      data_despesa: data,
    });
    expect(r.status(), await r.text()).toBe(201);
    criadas.push((await r.json()).id);
  }

  try {
    await entrar(page, ADMIN_EMAIL);
    await page.goto('/despesas');
    await expect(page.getByRole('heading', { name: 'Despesas', exact: true })).toBeVisible();

    // 21 registros novos → pelo menos duas páginas de 20.
    await expect(page.getByText(/Página 1 de \d+/)).toBeVisible();
    await expect(page.locator('tbody tr')).toHaveCount(20);
    await page.getByRole('button', { name: 'Próxima' }).click();
    await expect(page.getByText(/Página 2 de \d+/)).toBeVisible();
    expect(await page.locator('tbody tr').count()).toBeGreaterThan(0);
    await page.getByRole('button', { name: 'Anterior' }).click();
    await expect(page.getByText(/Página 1 de \d+/)).toBeVisible();

    // Filtro de categoria: todas as linhas passam a ser da categoria escolhida.
    await filtrar(page, 'Categoria', 'COMBUSTIVEL', /\/api\/v1\/despesas\?/);
    await expect(page.getByText(`E2E ${run} despesa 01`)).toBeVisible();
    const categorias = page.locator('tbody td[data-l="Categoria"]');
    const n = await categorias.count();
    expect(n).toBeGreaterThan(0);
    for (let i = 0; i < n; i++) expect(await categorias.nth(i).innerText()).toBe('Combustível');

    await filtrar(page, 'Categoria', 'PEDAGIO', /\/api\/v1\/despesas\?/);
    await expect(page.getByText(`E2E ${run} despesa 02`)).toBeVisible();
    const pedagio = page.locator('tbody td[data-l="Categoria"]');
    await expect
      .poll(async () => {
        const textos = await pedagio.allInnerTexts();
        return textos.length > 0 && textos.every((t) => t === 'Pedágio');
      })
      .toBe(true);

    // Busca na descrição (filtro local da listagem).
    await filtrar(page, 'Categoria', '', /\/api\/v1\/despesas\?/);
    await page.getByLabel('Buscar na descrição').fill(`E2E ${run} despesa 07`);
    await expect(page.locator('tbody tr')).toHaveCount(1);
    await expect(linha(page, `E2E ${run} despesa 07`)).toBeVisible();
  } finally {
    // Remove a massa para não deslocar as listagens dos testes seguintes.
    for (const id of criadas) await adm.enviar('delete', `/despesas/${id}`);
  }
});

test('RF-WEB-03: pagamentos ordenam por vencimento e filtram por situação', async ({ page }) => {
  const atrasado = await criarContrato({ descricao: `Atrasado ${uid()}`, inicio: '2020-01-01', aprovar: true });
  await criarContrato({ descricao: `Futuro ${uid()}`, inicio: '2030-01-01', aprovar: true });

  await entrar(page, ADMIN_EMAIL);
  await page.goto('/pagamentos');
  await expect(page.getByRole('heading', { name: 'Pagamentos' })).toBeVisible();
  // Administrador consulta, mas não registra baixa/repasse.
  await expect(page.getByText('Parcelas dos contratos.')).toBeVisible();

  // Ordenação pela coluna Vencimento (crescente → decrescente).
  const th = page.locator('th', { hasText: 'Vencimento' });
  await th.getByRole('button', { name: /Vencimento/ }).click();
  await expect(th).toHaveAttribute('aria-sort', 'ascending');
  await th.getByRole('button', { name: /Vencimento/ }).click();
  await expect(th).toHaveAttribute('aria-sort', 'descending');

  // Pagamentos vencidos aparecem destacados como "Em atraso".
  await filtrar(page, 'Situação', 'ATRASO', /\/api\/v1\/pagamentos\?/);
  await procurarLinha(page, pad(atrasado.id), /\/api\/v1\/pagamentos\?/);
  const atrasos = page.locator('tbody .badge');
  await expect
    .poll(async () => {
      const textos = await atrasos.allInnerTexts();
      return textos.length > 0 && textos.every((t) => t === 'Em atraso');
    })
    .toBe(true);

  // Filtro por situação: só restam pagamentos PREVISTO (exibidos como "Em atraso" se vencidos).
  await filtrar(page, 'Situação', 'PREVISTO', /\/api\/v1\/pagamentos\?/);
  const previstos = page.locator('tbody .badge');
  await expect
    .poll(async () => {
      const textos = await previstos.allInnerTexts();
      return textos.length > 0 && textos.every((t) => ['Previsto', 'Em atraso'].includes(t));
    })
    .toBe(true);
});

test('RF-WEB-03: cooperados, clientes e usuários filtram por nome e papel', async ({ page }) => {
  const adm = await getAdm();
  const run = uid();
  const nomeCoop = `E2E Coop ${run}`;
  const emailCoop = `coop-${run}@e2e.local`;
  const senha = senhaTemporaria();
  const coop = await adm.enviar('post', '/cooperados', {
    matricula: `E2E-${run}`.slice(0, 20),
    nome: nomeCoop,
    cpf: cpfValido(Math.floor(Math.random() * 1e9).toString().padStart(9, '0')),
    data_ingresso: '2024-01-01',
    usuario: { email: emailCoop, senha },
  });
  expect(coop.status(), await coop.text()).toBe(201);

  const nomeCli = `E2E Cli ${run}`;
  const cli = await adm.enviar('post', '/clientes', {
    nome: nomeCli,
    documento: cnpjValido(),
    usuario: { email: `cli-${run}@e2e.local`, senha },
  });
  expect(cli.status(), await cli.text()).toBe(201);

  const emailUsuario = `fin-${run}@e2e.local`;
  const usuario = await adm.enviar('post', '/usuarios', {
    nome: `E2E Fin ${run}`,
    email: emailUsuario,
    senha,
    papel: 'FINANCEIRO',
  });
  expect(usuario.status(), await usuario.text()).toBe(201);

  await entrar(page, ADMIN_EMAIL);

  await page.goto('/cooperados');
  await page.getByLabel('Buscar por nome ou matrícula').fill(nomeCoop);
  await expect(linha(page, nomeCoop)).toBeVisible();
  await filtrar(page, 'Situação', 'false', /\/api\/v1\/cooperados\?/);
  await expect(page.getByText(nomeCoop)).toHaveCount(0);

  await page.goto('/clientes');
  await page.getByLabel('Buscar por nome ou documento').fill(nomeCli);
  await expect(linha(page, nomeCli)).toBeVisible();

  await page.goto('/usuarios');
  await filtrar(page, 'Papel', 'FINANCEIRO', /\/api\/v1\/usuarios\?/);
  await expect
    .poll(async () => {
      const textos = await page.locator('tbody td[data-l="Papel"]').allInnerTexts();
      return textos.length > 0 && textos.every((t) => t === 'Financeiro');
    })
    .toBe(true);
  await procurarLinha(page, emailUsuario, /\/api\/v1\/usuarios\?/);
  const papeis = page.locator('tbody td[data-l="Papel"]');
  for (let i = 0; i < (await papeis.count()); i++) {
    expect(await papeis.nth(i).innerText()).toBe('Financeiro');
  }
});

test('RF-WEB-03: contratos filtram por situação', async ({ page }) => {
  const run = uid();
  const rascunho = await criarContrato({ descricao: `Rascunho ${run}`, submeter: false });
  const ativo = await criarContrato({ descricao: `Ativo ${run}`, aprovar: true });

  await entrar(page, ADMIN_EMAIL);
  await page.goto('/contratos');

  await filtrar(page, 'Situação', 'RASCUNHO', /\/api\/v1\/contratos\?/);
  await procurarLinha(page, pad(rascunho.id), /\/api\/v1\/contratos\?/);
  const situacoes = page.locator('tbody .badge');
  await expect
    .poll(async () => {
      const textos = await situacoes.allInnerTexts();
      return textos.length > 0 && textos.every((t) => t === 'Rascunho');
    })
    .toBe(true);

  await filtrar(page, 'Situação', 'ATIVO', /\/api\/v1\/contratos\?/);
  await procurarLinha(page, pad(ativo.id), /\/api\/v1\/contratos\?/);
  const ativos = page.locator('tbody .badge');
  await expect
    .poll(async () => {
      const textos = await ativos.allInnerTexts();
      return textos.length > 0 && textos.every((t) => t === 'Ativo');
    })
    .toBe(true);
});

// ---------------------------------------------------------------------------------------------
// RF-WEB-04 — formulários com validação
// ---------------------------------------------------------------------------------------------

test('RF-WEB-04: prévia do contrato valida a taxa no navegador antes de salvar', async ({ page }) => {
  await entrar(page, ADMIN_EMAIL);
  await page.goto('/contratos/novo');
  await expect(page.getByRole('heading', { name: 'Novo contrato' })).toBeVisible();

  const taxa = page.getByLabel('Valor da taxa');
  await taxa.fill('150');
  await expect(page.getByText('O percentual não pode passar de 100.')).toBeVisible();

  await taxa.fill('0');
  await expect(page.getByText('Informe uma taxa maior que zero.')).toBeVisible();

  await page.getByLabel('Tipo').selectOption('FIXO');
  await taxa.fill('5000');
  await expect(page.getByText(/A taxa não pode ser maior que o valor da parcela/)).toBeVisible();
});

test('RF-WEB-04: erro da API (CA-09) aparece junto ao campo do contrato', async ({ page }) => {
  await entrar(page, ADMIN_EMAIL);
  await page.goto('/contratos/novo');

  // A massa local pode ter mais opções que o limite do seletor: usa as primeiras disponíveis.
  await page.getByLabel('Cliente').selectOption({ index: 1 });
  await page.getByLabel('Cooperado').selectOption({ index: 1 });
  await page.getByLabel('Descrição do serviço').fill(`Validação ${uid()}`);
  await page.getByLabel('Valor total (R$)').fill('1000');
  await page.getByLabel('Início').fill('2030-01-01');
  await page.getByLabel('Valor da taxa').fill('150');

  await page.getByRole('button', { name: 'Salvar rascunho' }).click();
  const campo = page.locator('.fd').filter({ has: page.getByLabel('Valor da taxa') });
  await expect(campo.getByText('A taxa percentual deve ser de no máximo 100')).toBeVisible();
  await expect(page).toHaveURL(/\/contratos\/novo$/);
});

test('RF-WEB-04: conflito de e-mail no cadastro aparece junto ao campo', async ({ page }) => {
  const adm = await getAdm();
  const email = `dup-${uid()}@e2e.local`;
  const senha = senhaTemporaria();
  const r = await adm.enviar('post', '/usuarios', {
    nome: 'Duplicado',
    email,
    senha,
    papel: 'FINANCEIRO',
  });
  expect(r.status(), await r.text()).toBe(201);

  await entrar(page, ADMIN_EMAIL);
  await page.goto('/usuarios/novo');
  await page.getByLabel('Nome', { exact: true }).fill('Duplicado');
  await page.getByLabel('E-mail', { exact: true }).fill(email);
  await page.getByLabel('Papel', { exact: true }).selectOption('FINANCEIRO');
  await page.getByLabel('Senha temporária').fill(senha);
  await page.getByRole('button', { name: 'Salvar cadastro' }).click();

  const campo = page.locator('.fd').filter({ has: page.getByLabel('E-mail', { exact: true }) });
  await expect(campo.getByText('E-mail já cadastrado')).toBeVisible();
  await expect(page).toHaveURL(/\/usuarios\/novo$/);
});

// ---------------------------------------------------------------------------------------------
// RF-WEB-05 — detalhe do contrato com ações de transição
// ---------------------------------------------------------------------------------------------

test('RF-WEB-05: detalhe mostra partes, cronograma e ações por papel e status', async ({ page }) => {
  const f = await fixtures();
  const contrato = await criarContrato({
    descricao: `Detalhe ${uid()}`,
    submeter: false,
    valorTotal: 3000,
  });

  // Motorista: elabora, submete e não aprova.
  await entrar(page, f.emailMot);
  await page.goto(`/contratos/${contrato.id}`);
  await expect(page.getByRole('heading', { name: `Contrato ${pad(contrato.id)}` })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Partes' })).toBeVisible();
  await expect(page.getByText(f.cliente.nome).first()).toBeVisible();
  await expect(page.getByText(f.cooperado.nome).first()).toBeVisible();
  await expect(page.getByText('Cronograma de pagamentos')).toBeVisible();
  await expect(page.getByText('Os pagamentos são gerados quando o contrato é aprovado.')).toBeVisible();

  await expect(page.getByRole('button', { name: 'Editar' })).toBeVisible();
  await page.getByRole('button', { name: 'Escolher outra ação' }).click();
  await expect(page.getByRole('menuitem', { name: 'Submeter à aprovação' })).toBeVisible();
  await expect(page.getByRole('menuitem', { name: 'Excluir rascunho' })).toBeVisible();
  await page.getByRole('menuitem', { name: 'Submeter à aprovação' }).click();
  await expect(badge(page, 'Pendente de aprovação')).toBeVisible();

  // Administrador: reprova com motivo e o contrato volta a rascunho.
  await sair(page);
  await entrar(page, ADMIN_EMAIL);
  await page.goto(`/contratos/${contrato.id}`);
  await expect(badge(page, 'Pendente de aprovação')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Aprovar contrato' })).toBeVisible();
  await page.getByRole('button', { name: 'Escolher outra ação' }).click();
  await page.getByRole('menuitem', { name: 'Reprovar contrato' }).click();

  const dialogo = page.getByRole('dialog');
  await expect(dialogo.getByText('Reprovar contrato?')).toBeVisible();
  await dialogo.getByLabel('Motivo da reprovação').fill('Documento ilegível');
  await dialogo.getByRole('button', { name: 'Confirmar' }).click();
  await expect(badge(page, 'Rascunho')).toBeVisible();
  await expect(page.getByText('Reprovado: Documento ilegível')).toBeVisible();

  // Administrador submete de novo (criador é o motorista) e aprova: cronograma é gerado.
  await page.getByRole('button', { name: 'Escolher outra ação' }).click();
  await page.getByRole('menuitem', { name: 'Submeter à aprovação' }).click();
  await expect(badge(page, 'Pendente de aprovação')).toBeVisible();
  await page.getByRole('button', { name: 'Aprovar contrato' }).click();
  await expect(page.getByRole('dialog').getByText('Aprovar contrato?')).toBeVisible();
  await page.getByRole('dialog').getByRole('button', { name: 'Confirmar' }).click();
  await expect(badge(page, 'Ativo')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Encerrar contrato' })).toBeVisible();
  await expect(page.locator('tbody tr')).toHaveCount(3);
  await expect(page.getByText(/1\.000,00/).first()).toBeVisible();
});

// ---------------------------------------------------------------------------------------------
// RF-WEB-06 — baixa e repasse na lista de pagamentos
// ---------------------------------------------------------------------------------------------

test('RF-WEB-06: financeiro registra baixa e repasse; administrador não vê a baixa', async ({ page }) => {
  const contrato = await criarContrato({ descricao: `Baixa ${uid()}`, inicio: '2020-01-01', aprovar: true });
  const email = `fin-${uid()}@e2e.local`;
  await criarUsuarioComSenha('FINANCEIRO', email);

  await entrar(page, email);
  await page.goto('/pagamentos');
  await expect(page.getByText(/Registre baixas e repasses/)).toBeVisible();

  const linhaContrato = await procurarLinha(page, pad(contrato.id), /\/api\/v1\/pagamentos\?/);
  await linhaContrato.getByRole('button', { name: 'Registrar baixa' }).click();
  await expect(page.getByRole('dialog').getByText('Registrar baixa?')).toBeVisible();
  await page.getByRole('dialog').getByRole('button', { name: 'Confirmar' }).click();
  await expect(page.getByText('Registrar baixa: concluído.')).toBeVisible();
  await expect(linha(page, pad(contrato.id)).locator('.badge')).toHaveText('Pago');

  await linha(page, pad(contrato.id)).getByRole('button', { name: 'Registrar repasse' }).click();
  await expect(page.getByRole('dialog').getByText('Registrar repasse?')).toBeVisible();
  await page.getByRole('dialog').getByRole('button', { name: 'Confirmar' }).click();
  await expect(page.getByText('Registrar repasse: concluído.')).toBeVisible();
  await expect(linha(page, pad(contrato.id)).locator('.badge')).toHaveText('Repassado');

  // Matriz de permissões: o administrador consulta, mas não registra baixa.
  await sair(page);
  await entrar(page, ADMIN_EMAIL);
  await page.goto('/pagamentos');
  await expect(page.getByRole('button', { name: 'Registrar baixa' })).toHaveCount(0);
});

// ---------------------------------------------------------------------------------------------
// RF-WEB-07 — lançamento de despesas
// ---------------------------------------------------------------------------------------------

test('RF-WEB-07: despesa adapta campos à origem, cria, edita e exclui', async ({ page }) => {
  const run = uid();
  const descricao = `E2E ${run} despesa lançada`;

  await entrar(page, ADMIN_EMAIL);
  await page.goto('/despesas/nova');
  await expect(page.getByRole('heading', { name: 'Nova despesa' })).toBeVisible();

  // Campos mudam conforme a origem (cooperativa × cooperado).
  await expect(page.getByLabel('Contrato (opcional)')).toHaveCount(0);
  await page.getByRole('radio', { name: 'Cooperado' }).check();
  await expect(page.getByText('Contrato (opcional)')).toBeVisible();
  await page.getByRole('radio', { name: 'Cooperativa' }).check();
  await expect(page.getByText('Contrato (opcional)')).toHaveCount(0);

  await page.getByLabel('Categoria', { exact: true }).selectOption('COMBUSTIVEL');
  await page.getByLabel('Data').fill(hoje());
  await page.getByLabel('Descrição').fill(descricao);
  await page.getByLabel('Valor (R$)').fill('123.45');
  await page.getByRole('button', { name: 'Registrar despesa' }).click();
  await expect(page.getByText('Despesa registrada.')).toBeVisible();
  const criada = await procurarLinha(page, descricao, /\/api\/v1\/despesas\?/);

  // Edição.
  await criada.getByRole('button', { name: 'Editar' }).click();
  await expect(page.getByRole('heading', { name: 'Editar despesa' })).toBeVisible();
  const editada = `${descricao} editada`;
  await page.getByLabel('Descrição').fill(editada);
  await page.getByRole('button', { name: 'Registrar despesa' }).click();
  await expect(page.getByText('Despesa registrada.')).toBeVisible();
  // Recarrega a listagem para descartar o cache do React Query (que ainda tem a descrição antiga).
  await page.goto('/despesas');
  const alvo = await procurarLinha(page, editada, /\/api\/v1\/despesas\?/);

  // Exclusão com confirmação (RF-WEB-10).
  await alvo.getByRole('button', { name: 'Escolher outra ação' }).click();
  await page.getByRole('menuitem', { name: 'Excluir despesa' }).click();
  await expect(page.getByRole('dialog').getByText('Excluir despesa?')).toBeVisible();
  await page.getByRole('dialog').getByRole('button', { name: 'Confirmar' }).click();
  await expect(page.getByText(editada)).toHaveCount(0);

  // Origem cooperado: exige o cooperado e mostra o nome na listagem.
  await page.goto('/despesas/nova');
  await page.getByRole('radio', { name: 'Cooperado' }).check();
  const coop = page.locator('#f-cooperado_id');
  // A massa local pode exceder o limite do seletor: usa a primeira opção e o nome exibido por ela.
  const nomeCoop = (await coop.locator('option').nth(1).innerText()).replace(/^.*? · /, '');
  await coop.selectOption({ index: 1 });
  await page.getByLabel('Data').fill(hoje());
  const descCoop = `E2E ${run} despesa do cooperado`;
  await page.getByLabel('Descrição').fill(descCoop);
  await page.getByLabel('Valor (R$)').fill('50');
  await page.getByRole('button', { name: 'Registrar despesa' }).click();
  await expect(page.getByText('Despesa registrada.')).toBeVisible();
  await page.goto('/despesas');
  const doCooperado = await procurarLinha(page, descCoop, /\/api\/v1\/despesas\?/);
  await expect(doCooperado).toContainText(`Cooperado · ${nomeCoop}`);
});

// ---------------------------------------------------------------------------------------------
// RF-WEB-10 — confirmação de ações irreversíveis
// ---------------------------------------------------------------------------------------------

test('RF-WEB-10: excluir rascunho pede confirmação e informa o resultado', async ({ page }) => {
  const contrato = await criarContrato({ descricao: `Excluir ${uid()}`, submeter: false });

  await entrar(page, ADMIN_EMAIL);
  await page.goto('/contratos');
  const alvo = linha(page, pad(contrato.id));

  // Voltar cancela a ação: o contrato permanece.
  await alvo.getByRole('button', { name: 'Escolher outra ação' }).click();
  await page.getByRole('menuitem', { name: 'Excluir rascunho' }).click();
  const dialogo = page.getByRole('dialog');
  await expect(dialogo.getByText('Excluir rascunho?')).toBeVisible();
  await expect(dialogo.getByText('Esta ação não pode ser desfeita. Deseja continuar?')).toBeVisible();
  await dialogo.getByRole('button', { name: 'Voltar' }).click();
  await expect(dialogo).toHaveCount(0);
  await expect(linha(page, pad(contrato.id))).toBeVisible();

  // Confirmar exclui e avisa o resultado.
  await linha(page, pad(contrato.id)).getByRole('button', { name: 'Escolher outra ação' }).click();
  await page.getByRole('menuitem', { name: 'Excluir rascunho' }).click();
  await page.getByRole('dialog').getByRole('button', { name: 'Confirmar' }).click();
  await expect(page.getByText('Excluir rascunho: concluído.')).toBeVisible();
  await expect(page.getByText(pad(contrato.id))).toHaveCount(0);
});

test('RF-WEB-10: cancelar contrato ativo pede confirmação e destaca o perigo', async ({ page }) => {
  const contrato = await criarContrato({ descricao: `Cancelar ${uid()}`, aprovar: true });

  await entrar(page, ADMIN_EMAIL);
  await page.goto(`/contratos/${contrato.id}`);
  await expect(badge(page, 'Ativo')).toBeVisible();
  // O detalhe tem um menu de ações do contrato e um por parcela do cronograma.
  const cartao = page.locator('.card').filter({ has: page.getByRole('button', { name: 'Encerrar contrato' }) });
  await cartao.getByRole('button', { name: 'Escolher outra ação' }).click();
  await page.getByRole('menuitem', { name: 'Cancelar contrato' }).click();

  const dialogo = page.getByRole('dialog');
  await expect(dialogo.getByText('Cancelar contrato?')).toBeVisible();
  await dialogo.getByRole('button', { name: 'Confirmar' }).click();
  await expect(page.getByText('Cancelar contrato: concluído.')).toBeVisible();
  await expect(badge(page, 'Cancelado')).toBeVisible();
});

test('RF-WEB-10: estorno exige justificativa e informa o resultado', async ({ page }) => {
  const contrato = await criarContrato({ descricao: `Estorno ${uid()}`, inicio: '2020-01-01', aprovar: true });
  const f = await fixtures();
  const detalhe = await f.adm.json<{ pagamentos: { id: number }[] }>(
    await f.adm.get(`/contratos/${contrato.id}`),
  );
  const email = `fin-${uid()}@e2e.local`;
  const fin = await criarUsuarioComSenha('FINANCEIRO', email);
  const baixa = await fin.enviar('post', `/pagamentos/${detalhe.pagamentos[0].id}/baixa`, {
    data_baixa: '2026-01-10',
  });
  expect(baixa.status(), await baixa.text()).toBe(200);

  await entrar(page, email);
  await page.goto('/pagamentos');
  const alvo = await procurarLinha(page, pad(contrato.id), /\/api\/v1\/pagamentos\?/);
  await alvo.getByRole('button', { name: 'Estornar baixa' }).click();

  const dialogo = page.getByRole('dialog');
  await expect(dialogo.getByText('Estornar baixa?')).toBeVisible();
  const confirmar = dialogo.getByRole('button', { name: 'Confirmar' });
  await expect(confirmar).toBeDisabled();
  await dialogo.getByLabel('Justificativa').fill('Baixa lançada por engano');
  await expect(confirmar).toBeEnabled();
  await confirmar.click();
  await expect(page.getByText('Estornar baixa: concluído.')).toBeVisible();
  // De volta a PREVISTO com vencimento passado, a listagem destaca o atraso.
  await expect((await procurarLinha(page, pad(contrato.id), /\/api\/v1\/pagamentos\?/)).locator('.badge')).toHaveText('Em atraso');
});

// ---------------------------------------------------------------------------------------------
// RF-WEB-11 — consulta apenas para o cliente
// ---------------------------------------------------------------------------------------------

test('RF-WEB-11: cliente apenas consulta contratos e pagamentos, sem controles de edição', async ({ page }) => {
  const f = await fixtures();
  const contrato = await criarContrato({
    descricao: `Consulta do cliente ${uid()}`,
    clienteId: f.cliente.id,
    aprovar: true,
  });

  await entrar(page, f.emailCli);
  const menu = page.getByRole('navigation', { name: 'Menu principal' }).getByRole('link');
  await expect(menu).toHaveCount(3);
  for (const nome of ['Painel', 'Contratos', 'Pagamentos']) {
    await expect(menu.filter({ hasText: nome })).toHaveCount(1);
  }
  await expect(menu.filter({ hasText: 'Despesas' })).toHaveCount(0);
  await expect(menu.filter({ hasText: 'Usuários' })).toHaveCount(0);

  await page.goto('/contratos');
  await expect(page.getByRole('heading', { name: 'Contratos' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Novo contrato' })).toHaveCount(0);

  await page.goto(`/contratos/${contrato.id}`);
  await expect(page.getByRole('heading', { name: `Contrato ${pad(contrato.id)}` })).toBeVisible();
  await expect(page.getByText('Nenhuma ação disponível para o seu perfil neste estado.')).toBeVisible();
  await expect(page.getByRole('columnheader', { name: 'Taxa' })).toHaveCount(0);
  await expect(page.getByRole('columnheader', { name: 'Líquido' })).toHaveCount(0);
  await expect(page.locator('tbody tr')).toHaveCount(3);

  await page.goto('/pagamentos');
  await expect(page.getByText('Parcelas dos contratos.')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Registrar baixa' })).toHaveCount(0);

  // Rotas de escrita nem existem para o cliente: caem no painel.
  await page.goto('/despesas');
  await expect(page).toHaveURL(/\/$/);
  await page.goto('/usuarios');
  await expect(page).toHaveURL(/\/$/);
});
