import { test, expect, type Page } from '@playwright/test';
import { admin, Sessao, ADMIN_EMAIL, ADMIN_FINAL_PASSWORD, senhaTemporaria } from './api';

// Testes de interface. Os seletores seguem o contrato com o front (README): rótulos "E-mail" e "Senha",
// botão "Entrar", barra superior com tema e menu do usuário. Ajuste-os se o front adotar outros textos.

const uid = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
const menuUsuario = (page: Page) => page.getByRole('button', { name: /^Menu do usuário / });

async function entrar(page: Page, email: string, senha = ADMIN_FINAL_PASSWORD) {
  await page.goto('/login');
  await page.getByLabel(/e-mail/i).fill(email);
  await page.getByLabel(/senha/i).fill(senha);
  await page.getByRole('button', { name: /^entrar$/i }).click();
  await expect(page).not.toHaveURL(/login/);
  await expect(menuUsuario(page)).toBeVisible();
}

async function abrirModalSenha(page: Page) {
  await menuUsuario(page).click();
  await page.getByRole('menuitem', { name: 'Mudar senha' }).click();
  const dialogo = page.getByRole('dialog');
  await expect(dialogo.getByRole('heading', { name: 'Mudar senha' })).toBeVisible();
  return dialogo;
}

test.describe('Interface', () => {
  test('rotas protegidas exibem o login quando não há sessão', async ({ page }) => {
    await page.goto('/contratos');
    await expect(page.getByRole('heading', { name: /entrar na cooperativa/i })).toBeVisible();
    await expect(page.getByRole('button', { name: /entrar/i })).toBeVisible();
  });

  test('login válido leva ao painel e exibe o menu do papel', async ({ page }) => {
    await admin(); // garante a senha final do administrador (troca no primeiro acesso)
    await entrar(page, ADMIN_EMAIL, ADMIN_FINAL_PASSWORD);
    await expect(page.getByRole('link', { name: /usuários/i })).toBeVisible();
  });

  test('menu do usuário oferece mudar senha e encerra a sessão', async ({ page }) => {
    await admin();
    await entrar(page, ADMIN_EMAIL, ADMIN_FINAL_PASSWORD);
    await menuUsuario(page).click();
    await expect(page.getByRole('menuitem', { name: 'Mudar senha' })).toBeVisible();
    await expect(page.getByRole('menuitem', { name: 'Sair' })).toBeVisible();
    await page.getByRole('menuitem', { name: 'Sair' }).click();
    await expect(page.getByRole('heading', { name: /entrar na cooperativa/i })).toBeVisible();
  });

  test('alterna o tema claro/escuro na barra superior', async ({ page }) => {
    await admin();
    await entrar(page, ADMIN_EMAIL, ADMIN_FINAL_PASSWORD);
    const html = page.locator('html');
    const botaoTema = page.getByRole('button', { name: 'Alternar tema claro/escuro' });
    await expect(botaoTema).toBeVisible();
    await botaoTema.click();
    await expect(html).toHaveAttribute('data-theme', /^(light|dark)$/);
    const primeiro = await html.getAttribute('data-theme');
    await botaoTema.click();
    await expect(html).toHaveAttribute('data-theme', primeiro === 'dark' ? 'light' : 'dark');
  });

  test('modal de mudar senha valida campos e confirmação antes de enviar', async ({ page }) => {
    await admin();
    await entrar(page, ADMIN_EMAIL, ADMIN_FINAL_PASSWORD);
    const dialogo = await abrirModalSenha(page);
    await dialogo.getByRole('button', { name: 'Mudar senha' }).click();
    await expect(dialogo.getByText('Informe a senha atual.')).toBeVisible();
    await expect(dialogo.getByText('Use ao menos 12 caracteres.')).toBeVisible();
    await dialogo.getByLabel(/Senha atual/).fill(ADMIN_FINAL_PASSWORD);
    await dialogo.getByLabel(/Nova senha/).fill('uma-senha-bem-longa-123');
    await dialogo.getByLabel(/Repita a nova senha/).fill('outra-senha-bem-longa-123');
    await dialogo.getByRole('button', { name: 'Mudar senha' }).click();
    await expect(dialogo.getByText('As senhas não coincidem.')).toBeVisible();
    await expect(page.getByText('Senha alterada.')).toHaveCount(0);
    await dialogo.getByRole('button', { name: 'Cancelar' }).click();
    await expect(dialogo).toBeHidden();
  });

  test('mudar senha pelo modal altera a senha do usuário dedicado', async ({ page }) => {
    const adm = await admin();
    const email = `senha-${uid()}@e2e.local`;
    const inicial = senhaTemporaria();
    const atual = senhaTemporaria();
    const nova = senhaTemporaria();
    const criado = await adm.enviar('post', '/usuarios', {
      nome: `E2E Senha ${uid()}`,
      email,
      senha: inicial,
      papel: 'FINANCEIRO',
    });
    expect(criado.status(), await criado.text()).toBe(201);
    await Sessao.entrar(email, inicial, atual);

    await entrar(page, email, atual);
    const dialogo = await abrirModalSenha(page);
    await dialogo.getByLabel(/Senha atual/).fill(atual);
    await dialogo.getByLabel(/Nova senha/).fill(nova);
    await dialogo.getByLabel(/Repita a nova senha/).fill(nova);
    await dialogo.getByRole('button', { name: 'Mudar senha' }).click();
    await expect(page.getByText('Senha alterada.')).toBeVisible();
    await expect(dialogo).toBeHidden();

    const sessao = await Sessao.nova();
    const entrada = await sessao.login(email, nova);
    expect(entrada.status(), await entrada.text()).toBe(200);
    await sessao.ctx.dispose();
  });

  test('CA-10: token expirado e refresh falho exibem o login', async ({ page, context }) => {
    await admin();
    await entrar(page, ADMIN_EMAIL, ADMIN_FINAL_PASSWORD);
    await context.clearCookies({ name: 'ACCESS_TOKEN' });
    await context.clearCookies({ name: 'REFRESH_TOKEN' });
    await page.goto('/contratos');
    await expect(page.getByRole('button', { name: /entrar/i })).toBeVisible();
  });
});
