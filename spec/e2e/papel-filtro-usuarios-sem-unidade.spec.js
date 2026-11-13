const { test, expect } = require('@playwright/test');

// Testes E2E do filtro da aba "Usuários" da edição de papel em papel cujos vínculos não têm unidade.
//
// Oráculo: o contador `#page_entries_info` e as linhas de `#user-roles`, comparados com o nome de
// usuário lido da própria tabela antes do filtro. O filtro de unidade em branco faz o INNER JOIN de
// `UserRole.unity_name` descartar o vínculo sem unidade, e a tela mostra "Exibindo 0 à 0 de 0 no
// total" sem nenhuma linha; com o filtro ignorado quando vem em branco, o vínculo filtrado aparece,
// e o "Limpar" devolve a lista completa do papel.

const ROLES_PATH = '/permissoes';
const ROLE_ROWS = '#resources tbody tr';
const EMPTY_LIST = /Exibindo 0 à 0 de 0 no total/;

// A aba "Usuários" fica ativa por parâmetro da URL: é o que o filtro do JS manda ao navegar.
const USERS_TAB_QUERY = 'active_permissions_tab=false&active_users_tab=true';

const entriesInfo = (page) => page.locator('#page_entries_info');
const userNameFilter = (page) => page.locator('#user_name');
const unityNameFilter = (page) => page.locator('#unity_name');
const filterButton = (page) => page.locator('#filter_user_roles');
const cleanButton = (page) => page.locator('#clean_filter');
const userRoleRows = (page) => page.locator('#user-roles tr');

// O nome do usuário e a unidade saem do texto que o select2 desenha na célula da tabela. O filtro de
// nome compara `users.fullname` com o termo transliterado, e o nome gravado mantém o acento: o termo
// do teste é uma palavra do nome que já é escrita sem acento.
async function findUserRoleWithoutUnity(page) {
  return page.evaluate(() => {
    const rows = [...document.querySelectorAll('#user-roles tr')];
    const accentMarks = /[\u0300-\u036f]/g;

    for (const row of rows) {
      const cells = [...row.querySelectorAll('td')];
      const name = (cells[0]?.innerText || '').trim();
      const unity = (cells[1]?.innerText || '').trim();

      if (!name || unity) continue;

      const token = name
        .split(/\s+/)
        .find((word) => word.length >= 4 && word.normalize('NFD').replace(accentMarks, '') === word);

      if (token) return { name, token };
    }

    return null;
  });
}

// Percorre a listagem de papéis até o primeiro cuja aba de usuários tenha vínculo sem unidade com um
// nome pesquisável. Papel de nível Pais e Aluno não tem a aba, e a edição dele não traz a tabela.
async function openRoleWithUserRolesWithoutUnity(page) {
  await page.goto(ROLES_PATH);
  await expect(page.locator(ROLE_ROWS).first()).toBeVisible();

  const rows = page.locator(ROLE_ROWS);
  const count = await rows.count();

  for (let index = 0; index < count; index += 1) {
    const editPath = await rows.nth(index).locator('a.btn-success').getAttribute('href');

    await page.goto(`${editPath}?${USERS_TAB_QUERY}`);

    if ((await userRoleRows(page).count()) === 0) continue;

    const userRole = await findUserRoleWithoutUnity(page);

    if (userRole) return userRole;
  }

  throw new Error('a listagem não tem papel com vínculo de usuário sem unidade na primeira página');
}

// A espera é pela URL, e não pelo conteúdo: com o defeito a navegação chega e a lista vem vazia, e
// esperar pela linha esconderia a falha atrás do timeout.
async function submitFilter(page, expectedUserName) {
  const navigation = page.waitForURL((url) => url.searchParams.get('user_name') === expectedUserName);

  await filterButton(page).click();

  await navigation;
}

async function submitClean(page) {
  const navigation = page.waitForURL((url) => url.searchParams.get('user_name') === '');

  await cleanButton(page).click();

  await navigation;
}

test.describe('Filtro de usuários na aba "Usuários" do papel sem unidade', () => {
  test.describe('CT-01: filtro por nome com o campo Unidade vazio lista o vínculo sem unidade', () => {
    test('mostra o usuário filtrado em vez da lista vazia', async ({ page }) => {
      const role = await openRoleWithUserRolesWithoutUnity(page);

      await expect(unityNameFilter(page)).toHaveValue('');

      // O botão de filtrar só sai de disabled pelo keyup, então o texto é digitado tecla a tecla.
      await userNameFilter(page).pressSequentially(role.token);
      await expect(filterButton(page)).toBeEnabled();

      await submitFilter(page, role.token);

      await expect(unityNameFilter(page)).toHaveValue('');
      await expect(entriesInfo(page)).not.toHaveText(EMPTY_LIST);
      await expect(userRoleRows(page).first()).toBeVisible();
      await expect(userRoleRows(page).filter({ hasText: role.name })).toHaveCount(1);
    });
  });

  test.describe('CT-02: botão "Limpar" devolve a lista completa do papel', () => {
    test('volta aos dois campos vazios e ao mesmo total de vínculos', async ({ page }) => {
      const role = await openRoleWithUserRolesWithoutUnity(page);

      const totalBeforeClean = await entriesInfo(page).innerText();

      await submitClean(page);

      await expect(userNameFilter(page)).toHaveValue('');
      await expect(unityNameFilter(page)).toHaveValue('');
      await expect(entriesInfo(page)).not.toHaveText(EMPTY_LIST);
      await expect(entriesInfo(page)).toHaveText(totalBeforeClean);
      await expect(userRoleRows(page).first()).toBeVisible();
    });
  });
});
