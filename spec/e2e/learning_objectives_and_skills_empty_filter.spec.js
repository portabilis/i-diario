const { test, expect } = require('@playwright/test');

// Listagem de Objetivos de Aprendizagem e Habilidades.
// O Select2Input insere em todo select2 uma opção em branco (id 'empty'); o servidor
// precisa tratá-la como "sem filtro" em vez de filtrar pelo literal.
const BASE_PATH = '/objetivos-de-aprendizagem-e-habilidades';
const EMPTY_RESULT = '0 no total';

const info = (page) => page.locator('#page_entries_info');
const tbody = (page) => page.locator('#resources-tbody');
const firstRow = (page) => tbody(page).locator('tr').first();
const noRecord = (page) => tbody(page).locator('.no_record_found');
const stepContainer = (page) => page.locator('#s2id_filter_by_step');
const dropOptions = (page) => page.locator('#select2-drop .select2-results li');

async function openListing(page) {
  await page.goto(BASE_PATH);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
  await expect(info(page)).toBeVisible();

  return (await info(page).textContent()).trim();
}

async function totalText(page) {
  await expect(info(page)).toBeVisible();

  return (await info(page).textContent()).trim();
}

async function chooseStep(page, label) {
  await stepContainer(page).locator('a.select2-choice').click();
  await dropOptions(page).filter({ hasText: label }).first().click();
}

// A opção em branco é sempre o primeiro item do dropdown e não tem texto visível:
// o rótulo dela renderiza como um <option> vazio.
async function chooseBlankStep(page) {
  await stepContainer(page).locator('a.select2-choice').click();
  await dropOptions(page).first().click();
}

test.describe('Filtros da listagem de objetivos de aprendizagem e habilidades', () => {
  test.describe('CT-01: a linha em branco do select2 limpa o filtro pela tela', () => {
    test('escolher a linha em branco devolve a listagem completa', async ({ page }) => {
      const baseline = await openListing(page);
      const baselineFirstCode = await firstRow(page).locator('td').first().textContent();

      await chooseStep(page, 'Educação infantil');
      await expect(firstRow(page).locator('td').nth(2)).toHaveText('Educação infantil');
      await expect(noRecord(page)).toHaveCount(0);
      // A base tem registros em mais de uma etapa, então a etapa escolhida muda o total.
      expect(await totalText(page)).not.toEqual(baseline);

      await chooseBlankStep(page);
      await expect(stepContainer(page).locator('.select2-chosen')).toHaveText('Filtrar etapa');
      await expect(firstRow(page).locator('td').first()).toHaveText(baselineFirstCode);
      await expect(noRecord(page)).toHaveCount(0);
      expect(await totalText(page)).toEqual(baseline);
    });
  });

  test.describe('CT-02: a listagem ignora o sentinela da opção em branco na URL', () => {
    test('abrir com filter[by_step]=empty devolve a listagem sem o filtro', async ({ page }) => {
      const baseline = await openListing(page);
      const baselineFirstCode = await firstRow(page).locator('td').first().textContent();

      await page.goto(`${BASE_PATH}?filter[by_step]=empty`);

      await expect(info(page)).toHaveText(baseline);
      await expect(firstRow(page).locator('td').first()).toHaveText(baselineFirstCode);
      await expect(noRecord(page)).toHaveCount(0);
    });
  });

  test.describe('CT-03: o sentinela não descarta os outros filtros enviados junto', () => {
    test('mantém o filtro de série', async ({ page }) => {
      await page.goto(`${BASE_PATH}?filter[by_grade]=first_year`);
      await expect(noRecord(page)).toHaveCount(0);
      const gradeOnly = await totalText(page);

      await page.goto(`${BASE_PATH}?filter[by_step]=empty&filter[by_grade]=first_year`);

      await expect(info(page)).toHaveText(gradeOnly);
      await expect(noRecord(page)).toHaveCount(0);
    });

    test('mantém o filtro por código', async ({ page }) => {
      await page.goto(`${BASE_PATH}?filter[by_code]=EF01`);
      await expect(noRecord(page)).toHaveCount(0);
      const codeOnly = await totalText(page);

      await page.goto(`${BASE_PATH}?filter[by_step]=empty&filter[by_code]=EF01`);

      await expect(info(page)).toHaveText(codeOnly);
      await expect(noRecord(page)).toHaveCount(0);
    });
  });

  test.describe('CT-04: um valor sem correspondência continua zerando a listagem', () => {
    test('filter[by_step]=nao_existe devolve a listagem vazia', async ({ page }) => {
      await page.goto(`${BASE_PATH}?filter[by_step]=nao_existe`);

      await expect(noRecord(page)).toBeVisible();
      await expect(info(page)).toContainText(EMPTY_RESULT);
    });
  });

  test.describe('CT-05: o mesmo vale para o select2 de Série', () => {
    test('abrir com filter[by_grade]=empty devolve a listagem sem o filtro', async ({ page }) => {
      const baseline = await openListing(page);

      await page.goto(`${BASE_PATH}?filter[by_grade]=empty`);

      await expect(info(page)).toHaveText(baseline);
      await expect(noRecord(page)).toHaveCount(0);
    });
  });
});
