const { test, expect } = require('@playwright/test');

// As listagens filtram por `filter[nome]=valor` na URL, e o `has_scope :filter` chama o método de
// mesmo nome na consulta. O nome só pode ser um scope de consulta: nome hostil precisa ser
// ignorado, e os filtros legítimos precisam continuar filtrando.
const LISTING = '/objetivos-de-aprendizagem-e-habilidades';
const CHILD_SCHOOL_STEP = 'child_school';
const CHILD_SCHOOL_LABEL = 'Educação infantil';

const entriesInfo = (page) => page.locator('#page_entries_info');
const bodyRows = (page) => page.locator('#resources-tbody tr');
const stepCells = (page) => page.locator('#resources-tbody tr td:nth-child(3)');

// O nome do filtro vai como o parâmetro que a tela envia: `filter[by_step]`.
function filterQuery(filters) {
  const params = new URLSearchParams();

  Object.entries(filters).forEach(([name, value]) => params.set(`filter[${name}]`, value));

  return `?${params.toString()}`;
}

function totalOf(info) {
  const match = info.match(/de\s+([\d.,]+)\s+no total/);

  return match ? Number(match[1].replace(/\D/g, '')) : null;
}

async function infoLabel(page) {
  return (await entriesInfo(page).textContent()).replace(/\s+/g, ' ').trim();
}

async function stepLabels(page) {
  return (await stepCells(page).allTextContents()).map((label) => label.trim());
}

async function openListing(page, query = '') {
  await page.goto(`${LISTING}${query}`);
  await expect(page.locator('#resources-tbody')).toBeVisible();
  await expect(entriesInfo(page)).not.toBeEmpty();
}

// Estado da listagem renderizada: o total da consulta e os códigos das linhas.
async function listingState(page) {
  return {
    info: await infoLabel(page),
    codes: await bodyRows(page).locator('td:first-child a').allTextContents()
  };
}

test.describe('Filtros da listagem de objetivos de aprendizagem e habilidades', () => {
  test('CT-01: nome de filtro fora dos scopes de consulta é ignorado', async ({ page }) => {
    await openListing(page);

    const semFiltro = await listingState(page);
    test.skip(semFiltro.codes.length === 0, 'a base demo não tem objetivos de aprendizagem cadastrados');

    for (const hostil of [{ where: '1=0' }, { by_inexistente: '1' }]) {
      await openListing(page, filterQuery(hostil));

      expect(await listingState(page)).toEqual(semFiltro);
    }
  });

  test('CT-02: filtro legítimo pela URL continua filtrando', async ({ page }) => {
    await openListing(page);
    const totalSemFiltro = totalOf(await infoLabel(page));

    await openListing(page, filterQuery({ by_step: CHILD_SCHOOL_STEP }));
    const total = totalOf(await infoLabel(page));
    const labels = await stepLabels(page);

    expect(totalSemFiltro).not.toBeNull();
    expect(total).toBeGreaterThan(0);
    expect(total).toBeLessThan(totalSemFiltro);
    expect(labels.length).toBeGreaterThan(0);
    expect(labels.every((label) => label === CHILD_SCHOOL_LABEL)).toBe(true);
  });

  test('CT-03: nome hostil junto de um filtro legítimo não anula o legítimo', async ({ page }) => {
    await openListing(page, filterQuery({ by_step: CHILD_SCHOOL_STEP }));
    const legitimo = await listingState(page);
    expect(legitimo.codes.length).toBeGreaterThan(0);

    await openListing(page, filterQuery({ by_step: CHILD_SCHOOL_STEP, where: '1=0' }));

    expect(await listingState(page)).toEqual(legitimo);
  });

  test('CT-04: filtro legítimo aplicado pela tela continua funcionando', async ({ page }) => {
    await openListing(page);
    const totalSemFiltro = totalOf(await infoLabel(page));

    await page.locator('#s2id_filter_by_step a.select2-choice').click();
    await page.locator('#select2-drop .select2-results li', { hasText: CHILD_SCHOOL_LABEL }).first().click();

    // A troca de etapa recarrega a listagem por AJAX, com debounce no formulário de busca.
    await expect.poll(async () => totalOf(await infoLabel(page))).not.toBe(totalSemFiltro);

    const labels = await stepLabels(page);
    expect(labels.length).toBeGreaterThan(0);
    expect(labels.every((label) => label === CHILD_SCHOOL_LABEL)).toBe(true);
  });
});
