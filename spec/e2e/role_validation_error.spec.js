const { test, expect } = require('@playwright/test');

// Testes E2E do erro de validação ao salvar papel.
//
// Oráculo: o status da resposta do envio do formulário, o formulário renderizado depois do envio
// (campo em erro, mensagem da regra, valor preservado) e a lista de abas do formulário. Com o defeito
// o envio responde 500 (ou leva para o Início com o aviso genérico) e não há formulário na página:
// qualquer asserção sobre o formulário devolvido separa os dois estados.
//
// Na edição, o erro de um vínculo de usuário volta pelo aviso de alerta do layout, depois do
// redirecionamento: ali o oráculo é o texto do aviso (o nome do campo tem de sair em português) e a
// contagem de vínculos, que não muda porque a validação não deixa o papel ser gravado.

const ROLES_PATH = '/permissoes';
const NEW_ROLE_PATH = '/permissoes/novo';

// A aba de usuários existe só para os níveis de acesso que vinculam usuários.
const ACCESS_LEVELS_WITH_USERS_TAB = ['Administrador', 'Servidor', 'Professor'];

// O vínculo só exige unidade nos níveis que trabalham numa escola: é a regra que reprova o papel da
// edição quando a unidade da linha fica em branco.
const UNITY_REQUIRED_LEVELS = ['Professor', 'Servidor'];

// O mínimo do select2 remoto do vínculo é de três caracteres.
const USER_SEARCH_TERM = 'maria';

const roleForm = (page) => page.locator('form.smart-form');
const nameField = (page) => page.locator('#role_name');
const accessLevelValue = (page) => page.locator('#role_access_level');
const nameGroup = (page) => roleForm(page).locator('.control-group.role_name');
const fieldErrors = (page) => roleForm(page).locator('.control-group.error .help-inline');
const formTabs = (page) => roleForm(page).locator('ul.nav-tabs li');
const usersTab = (page) => roleForm(page).locator('#li-users');
const usersPane = (page) => roleForm(page).locator('#users');
const usersEntriesInfo = (page) => page.locator('#users #page_entries_info');
const userRoleRows = (page) => page.locator('#user-roles tr.nested-fields');
const alertMessages = (page) => page.locator('#flash-messages .alert-danger');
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

// O nível que exige unidade no vínculo está no terceiro `td` da listagem, e a edição é aberta pelo
// botão "Editar" da linha. O segundo tipo de papel procurado é o que já tem vínculo gravado: a linha
// em branco que a tela acrescenta é descartada pelo `reject_if: :all_blank`, então só um vínculo
// gravado chega à validação com os dois campos sem preenchimento.
async function openRoleRequiringUnity(page, { withUserRoles = false } = {}) {
  await page.goto(ROLES_PATH);
  await expect(page.locator(ROLE_ROWS).first()).toBeVisible();

  const rows = page.locator(ROLE_ROWS);
  const count = await rows.count();

  for (let index = 0; index < count; index += 1) {
    const row = rows.nth(index);
    const accessLevel = (await row.locator('td').nth(ACCESS_LEVEL_COLUMN).innerText()).trim();

    if (!UNITY_REQUIRED_LEVELS.includes(accessLevel)) continue;

    await row.locator('a.btn-success').click();
    await expect(nameField(page)).toBeVisible();
    await page.locator('#a-users').click();

    const userRoleCount = await userRoleRows(page).count();

    if (!withUserRoles || userRoleCount > 0) return;

    await page.goto(ROLES_PATH);
    await expect(page.locator(ROLE_ROWS).first()).toBeVisible();
  }

  throw new Error(
    `a listagem não tem papel de nível ${UNITY_REQUIRED_LEVELS.join(' ou ')} com o perfil procurado`
  );
}

// A linha em branco entra no fim da tabela de vínculos, e o cocoon é quem numera os campos dela.
async function addUserRole(page) {
  const rowsBefore = await userRoleRows(page).count();

  await page.locator('a.add_fields', { hasText: 'Adicionar permissão' }).click();

  await expect(userRoleRows(page)).toHaveCount(rowsBefore + 1);
}

// A escolha do usuário passa pelo dropdown do select2 remoto: a busca só dispara depois do terceiro
// caractere e a lista chega por ajax. A unidade fica em branco, que é o estado do defeito.
async function selectUserOfUserRole(page, term) {
  const row = userRoleRows(page).last();

  await row.locator('td').nth(0).locator('a.select2-choice').click();

  const search = page.locator('#select2-drop .select2-input');

  await expect(search).toBeFocused();
  await search.pressSequentially(term);

  // A busca por ajax só responde depois de meio segundo, e até lá a lista traz o aviso de "nenhum
  // resultado": a opção do usuário é a linha selecionável que casa com o termo digitado.
  const userOption = page
    .locator('#select2-drop ul.select2-results li.select2-result-selectable')
    .filter({ hasText: new RegExp(term, 'i') })
    .first();

  await expect(userOption).toBeVisible();
  await userOption.click();

  await expect(row.locator('input[name$="[user_id]"]')).not.toHaveValue('');
  await expect(row.locator('input[name$="[unity_id]"]')).toHaveValue('');
}

// O aviso do layout traz o botão de fechar junto do texto, e a mensagem é o que sobra dele.
async function dangerAlertMessages(page) {
  return alertMessages(page).evaluateAll((nodes) =>
    nodes.map((node) => node.textContent.replace('×', '').trim())
  );
}

// O total do rodapé da tabela de vínculos é a contagem que vem do banco.
async function userRolesTotal(page) {
  const text = await usersEntriesInfo(page).innerText();
  const total = text.match(/de (\d+) no total/);

  expect(total, `total não encontrado em "${text}"`).not.toBeNull();

  return Number(total[1]);
}

// A linha em branco do vínculo no envio: o mesmo pedido de quem apaga o usuário e a unidade da linha
// no navegador, sem depender do botão de limpar do select2.
async function clearUserAndUnity(row) {
  await row.evaluate((tr) => {
    tr.querySelector('input[name$="[user_id]"]').value = '';
    tr.querySelector('input[name$="[unity_id]"]').value = '';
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

  // O envio da edição reprovado volta pelo aviso do layout, e não pelo formulário: a mensagem é o
  // nome do campo do vínculo, que precisa sair em português. O total de vínculos é a prova de que a
  // validação não gravou nada.
  test.describe('CT-09: vínculo sem unidade volta com o nome do campo em português', () => {
    test('mostra "Unidade não pode ficar em branco" e não grava o vínculo', async ({ page }) => {
      await openRoleRequiringUnity(page);

      const totalBefore = await userRolesTotal(page);
      const rowsBefore = await userRoleRows(page).count();

      await addUserRole(page);

      await selectUserOfUserRole(page, USER_SEARCH_TERM);

      const response = await submitEditedRole(page);

      expect(response.status()).toBe(302);
      await expect(roleForm(page)).toBeVisible();
      expect(await dangerAlertMessages(page)).toEqual(['Unidade não pode ficar em branco']);

      await page.locator('#a-users').click();

      expect(await userRolesTotal(page)).toBe(totalBefore);
      await expect(userRoleRows(page)).toHaveCount(rowsBefore);
    });
  });

  // A linha em branco que a tela acrescenta é descartada antes da validação, então as duas mensagens
  // do vínculo só aparecem num vínculo já gravado, cujos campos são apagados no envio.
  test.describe('CT-10: vínculo com usuário e unidade em branco volta com uma mensagem por campo', () => {
    test('mostra as duas mensagens em português e mantém o vínculo gravado', async ({ page }) => {
      await openRoleRequiringUnity(page, { withUserRoles: true });

      const firstRow = userRoleRows(page).first();
      const userRoleId = await firstRow.locator('input[name$="[id]"]').inputValue();
      const userId = await firstRow.locator('input[name$="[user_id]"]').inputValue();
      const unityId = await firstRow.locator('input[name$="[unity_id]"]').inputValue();

      await clearUserAndUnity(firstRow);

      const response = await submitEditedRole(page);

      expect(response.status()).toBe(302);
      await expect(roleForm(page)).toBeVisible();
      expect(await dangerAlertMessages(page)).toEqual([
        'Usuário não pode ficar em branco e Unidade não pode ficar em branco'
      ]);

      // Nada foi gravado: a linha volta do banco com o usuário e a unidade que tinha.
      await page.locator('#a-users').click();

      const reloadedRow = userRoleRows(page).filter({
        has: page.locator(`input[name$="[id]"][value="${userRoleId}"]`)
      });

      await expect(reloadedRow.locator('input[name$="[user_id]"]')).toHaveValue(userId);
      await expect(reloadedRow.locator('input[name$="[unity_id]"]')).toHaveValue(unityId);
    });
  });
});
