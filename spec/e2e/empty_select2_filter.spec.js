const { test, expect } = require('@playwright/test');

// O sentinela `empty` (primeira opção dos select2) chega ao scope como valor de filtro quando vem
// pela URL e zera a listagem. Quem decide se ele vale é o servidor, em Filterable#filter_from_params:
// o oráculo aqui é o texto de #page_entries_info e as células de #resources-tbody renderizadas.
const CALENDARIOS = '/calendarios-letivo';
const USUARIOS = '/usuarios';

async function totalNoRodape(page) {
  const texto = await page.locator('#page_entries_info').innerText();
  const total = texto.match(/de (\d+) no total/);

  expect(total, `total não encontrado em "${texto}"`).not.toBeNull();

  return Number(total[1]);
}

async function colunaDaListagem(page, indice) {
  return page
    .locator('#resources-tbody tr')
    .evaluateAll((linhas, coluna) =>
      linhas.filter((linha) => linha.cells.length > coluna).map((linha) => linha.cells[coluna].innerText.trim()),
    indice);
}

test.describe('Opção em branco do select2 nos filtros das listagens', () => {
  test.describe('Calendário letivo', () => {
    test.beforeEach(async ({ page }) => {
      await page.goto(CALENDARIOS);
      await expect(page.locator('#page_entries_info')).toBeVisible({ timeout: 15000 });
    });

    test('CT-01: o sentinela da unidade é ignorado e a listagem volta completa', async ({ page }) => {
      const totalSemFiltro = await totalNoRodape(page);

      await page.goto(`${CALENDARIOS}?search[by_unity_id]=empty`);

      await expect(page.locator('#page_entries_info')).toContainText(`de ${totalSemFiltro} no total`);
      await expect(page.locator('td.no_record_found')).toHaveCount(0);
    });

    test('CT-02: o filtro vizinho enviado junto com o sentinela continua valendo', async ({ page }) => {
      const ano = (await colunaDaListagem(page, 0))[0];

      await page.goto(`${CALENDARIOS}?search[by_year]=${ano}`);
      const totalDoAno = await totalNoRodape(page);

      await page.goto(`${CALENDARIOS}?search[by_unity_id]=empty&search[by_year]=${ano}`);

      expect(await totalNoRodape(page)).toBe(totalDoAno);
      expect([...new Set(await colunaDaListagem(page, 0))]).toEqual([ano]);
    });

    test('CT-03: o filtro normal continua filtrando', async ({ page }) => {
      const totalSemFiltro = await totalNoRodape(page);
      const ano = (await colunaDaListagem(page, 0))[0];

      await page.goto(`${CALENDARIOS}?search[by_year]=${ano}`);

      expect(await totalNoRodape(page)).toBeLessThan(totalSemFiltro);
      expect([...new Set(await colunaDaListagem(page, 0))]).toEqual([ano]);
    });

    test('CT-04: filtro enviado com valor vazio continua sendo ignorado', async ({ page }) => {
      const totalSemFiltro = await totalNoRodape(page);

      await page.goto(`${CALENDARIOS}?search[by_year]=`);

      await expect(page.locator('#page_entries_info')).toContainText(`de ${totalSemFiltro} no total`);
    });

    test('CT-05: escolher a opção em branco no select2 limpa o campo e não manda o sentinela', async ({ page }) => {
      await page.locator('#s2id_search_by_unity_id a.select2-choice').click();
      await page.locator('#select2-drop .select2-results li:first-child').click();

      await expect(page.locator('#search_by_unity_id')).toHaveValue('');
      expect(page.url()).not.toContain('by_unity_id');
    });
  });

  test.describe('Usuários', () => {
    test.beforeEach(async ({ page }) => {
      await page.goto(USUARIOS);
      await expect(page.locator('#page_entries_info')).toBeVisible({ timeout: 15000 });
    });

    test('CT-06: o sentinela de status é ignorado e a listagem volta completa', async ({ page }) => {
      const totalSemFiltro = await totalNoRodape(page);

      await page.goto(`${USUARIOS}?search[status]=empty`);

      await expect(page.locator('#page_entries_info')).toContainText(`de ${totalSemFiltro} no total`);
      await expect(page.locator('td.no_record_found')).toHaveCount(0);
    });

    test('CT-07: o filtro vizinho enviado junto com o sentinela continua valendo', async ({ page }) => {
      const totalSemFiltro = await totalNoRodape(page);
      const email = (await colunaDaListagem(page, 3))[0];

      await page.goto(`${USUARIOS}?search[status]=empty&search[email]=${encodeURIComponent(email)}`);

      const emails = await colunaDaListagem(page, 3);

      expect(emails.length).toBeGreaterThan(0);
      expect(emails.length).toBeLessThan(totalSemFiltro);
      emails.forEach((encontrado) => expect(encontrado).toContain(email));
    });

    test('CT-08: o filtro normal continua filtrando', async ({ page }) => {
      const totalSemFiltro = await totalNoRodape(page);

      await page.goto(`${USUARIOS}?search[status]=active`);

      expect(await totalNoRodape(page)).toBeLessThan(totalSemFiltro);
      expect([...new Set(await colunaDaListagem(page, 5))]).toEqual(['Ativo']);
    });

    test('CT-09: filtro enviado com valor vazio é ignorado e o vizinho continua valendo', async ({ page }) => {
      const email = (await colunaDaListagem(page, 3))[0];

      await page.goto(`${USUARIOS}?search[email]=${encodeURIComponent(email)}`);
      const totalDoEmail = await totalNoRodape(page);

      await page.goto(`${USUARIOS}?search[status]=&search[email]=${encodeURIComponent(email)}`);

      expect(await totalNoRodape(page)).toBe(totalDoEmail);
    });

    test('CT-10: busca só com valores vazios volta para a tela inicial', async ({ page }) => {
      await page.goto(`${USUARIOS}?search[status]=`);

      await expect(page).toHaveURL(/\/$/);
      await expect(page.locator('#page_entries_info')).toHaveCount(0);
    });

    test('CT-11: o literal empty num campo de texto livre deixa de filtrar', async ({ page }) => {
      const totalSemFiltro = await totalNoRodape(page);

      await page.goto(`${USUARIOS}?search[email]=empty`);

      await expect(page.locator('#page_entries_info')).toContainText(`de ${totalSemFiltro} no total`);
    });
  });
});
