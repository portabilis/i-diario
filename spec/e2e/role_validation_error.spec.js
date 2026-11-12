const { test, expect } = require('@playwright/test');

// Testes E2E do erro de validação ao criar papel.
//
// Oráculo: o status da resposta do envio do formulário, o formulário renderizado depois do envio
// (campo em erro, mensagem da regra, valor preservado) e a lista de abas do formulário. Com o defeito
// o envio responde 500 (ou leva para o Início com o aviso genérico) e não há formulário na página:
// qualquer asserção sobre o formulário devolvido separa os dois estados.

const ROLES_PATH = '/permissoes';
const NEW_ROLE_PATH = '/permissoes/novo';

// A aba de usuários existe só para os níveis de acesso que vinculam usuários.
const ACCESS_LEVELS_WITH_USERS_TAB = ['Administrador', 'Servidor', 'Professor'];

const roleForm = (page) => page.locator('form.smart-form');
const nameField = (page) => page.locator('#role_name');
const accessLevelValue = (page) => page.locator('#role_access_level');
const nameGroup = (page) => roleForm(page).locator('.control-group.role_name');
const fieldErrors = (page) => roleForm(page).locator('.control-group.error .help-inline');
const formTabs = (page) => roleForm(page).locator('ul.nav-tabs li');
const usersTab = (page) => roleForm(page).locator('#li-users');
const usersPane = (page) => roleForm(page).locator('#users');
const usersEntriesInfo = (page) => page.locator('#users #page_entries_info');
const baseErrorAlert = (page) => roleForm(page).locator('.col-sm-12 > .alert-danger');
const genericErrorAlert = (page) =>
  roleForm(page).locator(':scope > .alert-danger').filter({ hasText: 'Por favor, verifique' });

// A funcionalidade incompatível fica oculta no formulário do nível escolhido, com a permissão
// "Sem acesso". Forçar o valor do campo oculto é o mesmo caminho de quem a libera pelo console do
// navegador: o envio leva a permissão que a validação do papel recusa.
const INCOMPATIBLE_FEATURE = 'ieducar_api_configurations';
const INCOMPATIBLE_FEATURE_MESSAGE =
  'Funcionalidade API de integração não pertence ao nível de acesso Professor.';

const ROLE_ROWS = '#resources tbody tr';
const ACCESS_LEVEL_COLUMN = 2;

function exactText(text) {
  return new RegExp(`^${text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}$`);
}

async function openNewRoleForm(page) {
  await page.goto(NEW_ROLE_PATH);
  await expect(nameField(page)).toBeVisible();
}

// O select2 esconde o `select` original em `#role_access_level`: a escolha passa pelo dropdown e a
// tela confirma pelo rótulo exibido.
async function selectAccessLevel(page, label, value) {
  await page.locator('#s2id_role_access_level a.select2-choice').click();

  await page
    .locator('#select2-drop ul.select2-results li')
    .filter({ hasText: exactText(label) })
    .click();

  await expect(page.locator('#s2id_role_access_level .select2-chosen')).toHaveText(label);
  await expect(accessLevelValue(page)).toHaveValue(value);
}

// A espera é pela RESPOSTA do envio, e não pela tela: com o defeito a resposta chega com 500 e a
// navegação termina na página de exceção, então esperar pelo formulário esconderia a falha atrás do
// timeout.
async function submitNewRole(page) {
  const responsePromise = page.waitForResponse(
    (response) =>
      response.request().method() === 'POST' && new URL(response.url()).pathname === ROLES_PATH
  );

  await roleForm(page).locator('button[type=submit]').click();

  return responsePromise;
}

// A listagem pagina de dez em dez: o papel de nível que tem aba de usuários é procurado na primeira
// página, e a base de demonstração tem vários.
async function openRoleWithUsersTab(page) {
  await page.goto(ROLES_PATH);
  await expect(page.locator(ROLE_ROWS).first()).toBeVisible();

  const rows = page.locator(ROLE_ROWS);
  const count = await rows.count();

  for (let index = 0; index < count; index += 1) {
    const row = rows.nth(index);
    const accessLevel = (await row.locator('td').nth(ACCESS_LEVEL_COLUMN).innerText()).trim();

    if (ACCESS_LEVELS_WITH_USERS_TAB.includes(accessLevel)) {
      await row.locator('a.btn-success').click();
      return;
    }
  }

  throw new Error(
    'a listagem não tem papel com nível de acesso que tenha aba de usuários na primeira página'
  );
}

// O vínculo de usuário que o formulário de edição manda: o id do vínculo, o usuário e a unidade. É o
// dado que o envio da criação usa para tentar vincular um vínculo que pertence a outro papel.
async function readFirstUserRoleOfEditedRole(page) {
  await openRoleWithUsersTab(page);
  await page.locator('#a-users').click();
  await expect(page.locator('#user-roles tr.nested-fields').first()).toBeAttached();

  return page.evaluate(() => {
    const field = (name) =>
      document.querySelector(`input[name="role[user_roles_attributes][0][${name}]"]`).value;

    return { id: field('id'), userId: field('user_id'), unityId: field('unity_id') };
  });
}

async function forcePermission(page, feature, permission) {
  await page.evaluate(
    ({ featureName, permissionValue }) => {
      const featureInput = [...document.querySelectorAll('input[name$="[feature]"]')].find(
        (input) => input.value === featureName
      );

      if (!featureInput) {
        throw new Error(`a funcionalidade ${featureName} não está no formulário`);
      }

      const index = featureInput.name.match(/\[(\d+)\]\[feature\]$/)[1];
      document.querySelector(
        `input[name="role[permissions_attributes][${index}][permission]"]`
      ).value = permissionValue;
    },
    { featureName: feature, permissionValue: permission }
  );
}

// Acrescenta ao formulário de papel novo os campos de vínculo de usuário que a tela não mostra: o
// mesmo pedido de quem os adiciona ao formulário pelo console do navegador.
async function injectUserRole(page, userRole) {
  await page.evaluate((fields) => {
    const form = document.querySelector('form.smart-form');

    Object.entries(fields).forEach(([key, value]) => {
      const input = document.createElement('input');
      input.type = 'hidden';
      input.name = `role[user_roles_attributes][0][${key}]`;
      input.value = value;
      form.appendChild(input);
    });
  }, { id: userRole.id, user_id: userRole.userId, unity_id: userRole.unityId });
}

// A edição é o outro caminho que envia vínculos de usuário: o formulário manda os vínculos indexados
// por posição, e o envio tem de gravar o papel sem derrubar a tela.
async function submitEditedRole(page) {
  const responsePromise = page.waitForResponse(
    (response) =>
      ['POST', 'PATCH', 'PUT'].includes(response.request().method()) &&
      response.url().includes(ROLES_PATH)
  );

  await roleForm(page).locator('button[type=submit]').click();

  return responsePromise;
}

test.describe('Erro de validação ao criar papel', () => {
  test.describe('CT-01: nome em branco com nível Administrador volta ao formulário', () => {
    test('devolve o formulário com a mensagem do campo e o nível escolhido', async ({ page }) => {
      await openNewRoleForm(page);
      await selectAccessLevel(page, 'Administrador', 'administrator');

      const response = await submitNewRole(page);

      expect(response.status()).toBe(200);
      await expect(roleForm(page)).toBeVisible();
      await expect(nameField(page)).toHaveValue('');
      await expect(nameGroup(page)).toHaveClass(/error/);
      await expect(fieldErrors(page)).toHaveText(['não pode ficar em branco']);
      await expect(accessLevelValue(page)).toHaveValue('administrator');
    });
  });

  test.describe('CT-02: o formulário devolvido pelo erro não traz a aba de usuários', () => {
    test('mostra só a aba de dados gerais depois do envio recusado', async ({ page }) => {
      await openNewRoleForm(page);
      await selectAccessLevel(page, 'Administrador', 'administrator');

      const response = await submitNewRole(page);

      expect(response.status()).toBe(200);
      await expect(formTabs(page)).toHaveText(['Dados gerais']);
      await expect(usersTab(page)).toHaveCount(0);
      await expect(usersPane(page)).toHaveCount(0);
    });
  });

  test.describe('CT-03: nome repetido com nível Servidor volta ao formulário', () => {
    test('preserva o nome e o nível digitados e mostra o nome em uso', async ({ page }) => {
      await openNewRoleForm(page);
      await nameField(page).fill('Pais');
      await selectAccessLevel(page, 'Servidor', 'employee');

      const response = await submitNewRole(page);

      expect(response.status()).toBe(200);
      await expect(nameField(page)).toHaveValue('Pais');
      await expect(fieldErrors(page)).toHaveText(['já está em uso']);
      await expect(accessLevelValue(page)).toHaveValue('employee');
      await expect(usersTab(page)).toHaveCount(0);
    });
  });

  test.describe('CT-04: papel novo abre sem a aba de usuários', () => {
    test('mostra só a aba de dados gerais', async ({ page }) => {
      await openNewRoleForm(page);

      await expect(formTabs(page)).toHaveText(['Dados gerais']);
      await expect(usersTab(page)).toHaveCount(0);
      await expect(usersPane(page)).toHaveCount(0);
    });
  });

  test.describe('CT-05: papel gravado mantém a aba de usuários com a lista de vínculos', () => {
    test('abre a edição com as duas abas e a tabela paginada de usuários', async ({ page }) => {
      await openRoleWithUsersTab(page);

      await expect(formTabs(page)).toHaveText(['Dados gerais', 'Usuários']);
      await expect(usersTab(page)).toBeVisible();

      await page.locator('#a-users').click();

      await expect(usersPane(page)).toBeVisible();
      await expect(usersPane(page).locator('table#resources')).toBeVisible();
      await expect(usersEntriesInfo(page)).toHaveText(/Exibindo \d+ à \d+ de \d+ no total/);
    });
  });

  test.describe('CT-06: permissão incompatível com o nível volta com a mensagem da regra', () => {
    test('mostra a mensagem de base, preserva nome e nível e não grava o papel', async ({ page }) => {
      await openNewRoleForm(page);
      await nameField(page).fill('QA papel incompatível');
      await selectAccessLevel(page, 'Professor', 'teacher');
      await forcePermission(page, INCOMPATIBLE_FEATURE, 'change');

      const response = await submitNewRole(page);

      expect(response.status()).toBe(200);
      await expect(roleForm(page)).toBeVisible();
      await expect(baseErrorAlert(page)).toHaveText(new RegExp(INCOMPATIBLE_FEATURE_MESSAGE));
      // O aviso genérico do simple_form sai de cena quando a mensagem da regra é exibida.
      await expect(genericErrorAlert(page)).toHaveCount(0);
      await expect(nameField(page)).toHaveValue('QA papel incompatível');
      await expect(accessLevelValue(page)).toHaveValue('teacher');
      await expect(usersTab(page)).toHaveCount(0);

      // Nada foi gravado: o papel do envio recusado não aparece na listagem.
      await page.goto(ROLES_PATH);
      await expect(page.locator(ROLE_ROWS).first()).toBeVisible();
      await expect(page.locator(ROLE_ROWS).filter({ hasText: 'QA papel incompatível' })).toHaveCount(0);
    });
  });

  test.describe('CT-07: vínculo de usuário de outro papel no envio volta ao formulário', () => {
    test('mostra o erro do nome em vez de cair no erro genérico', async ({ page }) => {
      const foreignUserRole = await readFirstUserRoleOfEditedRole(page);

      await openNewRoleForm(page);
      await selectAccessLevel(page, 'Administrador', 'administrator');
      await injectUserRole(page, foreignUserRole);

      const response = await submitNewRole(page);

      expect(response.status()).toBe(200);
      expect(new URL(page.url()).pathname).toBe(ROLES_PATH);
      await expect(roleForm(page)).toBeVisible();
      await expect(fieldErrors(page)).toHaveText(['não pode ficar em branco']);
      await expect(accessLevelValue(page)).toHaveValue('administrator');
      await expect(page.getByText('Ops! Ocorreu um erro')).toHaveCount(0);
    });
  });

  // O aviso de sucesso do salvamento não serve de oráculo aqui: a base de demonstração tem
  // sincronizações do i-Educar não notificadas, e o aviso delas ocupa o mesmo `flash[:notice]` na
  // requisição seguinte, no lugar da mensagem do papel. O oráculo é a listagem: o envio aceito
  // redireciona para cá, o recusado volta para a edição, e o papel continua na tabela.
  test.describe('CT-08: papel gravado continua salvando pela edição', () => {
    test('grava o papel e volta para a listagem com o papel na lista', async ({ page }) => {
      await openRoleWithUsersTab(page);

      const editPath = new URL(page.url()).pathname;

      const response = await submitEditedRole(page);

      expect(response.status()).toBe(302);
      await page.waitForURL((url) => new URL(url).pathname === ROLES_PATH);
      await expect(page.locator(ROLE_ROWS).first()).toBeVisible();
      await expect(
        page.locator(ROLE_ROWS).filter({ has: page.locator(`a[href="${editPath}"]`) })
      ).toHaveCount(1);
    });
  });
});
