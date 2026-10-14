const { test, expect } = require('@playwright/test');

// Oráculo: o `data-elements` que o servidor renderiza em cada select2 (a origem da opção em branco
// na tela) e o `#page_entries_info` da listagem depois de filtrar pelo id lido dessa mesma página.
//
// A opção em branco nasce no back - no initializer das enumerações, nos decorators, nos models
// `SchoolTermType`/`SchoolTermTypeStep` e na view de importação - e o filtro genérico das listagens
// (`ApplicationController.apply_filter_scopes`) descarta exatamente esse id. Este arquivo prende o
// id que a tela mostra ao id que o filtro ignora: se um ponto de inserção passar a usar outro id, a
// opção deixa de ser reconhecida como "sem filtro" e a asserção acusa.

const SENTINELA = 'empty';

const LISTAGEM = '/objetivos-de-aprendizagem-e-habilidades';
const IMPORTACAO = '/objetivos-de-aprendizagem-e-habilidades/importar';
const PLANOS_DE_ENSINO = '/planos-de-ensino-por-disciplina';
const INFREQUENCIAS = '/acompanhamento-de-infrequencias';

// O select2 recebe a lista de opções pelo data-elements, renderizado pelo servidor.
function opcoes(locator) {
  return locator.evaluate((element) => JSON.parse(element.getAttribute('data-elements')));
}

async function idDaOpcaoEmBranco(locator) {
  const [primeira] = await opcoes(locator);

  return primeira.id;
}

function urlComFiltro(caminho, filtros) {
  const parametros = new URLSearchParams();

  Object.entries(filtros).forEach(([campo, valor]) => parametros.set(`filter[${campo}]`, valor));

  return `${caminho}?${parametros.toString()}`;
}

async function totalDaListagem(page) {
  const texto = await page.locator('#page_entries_info').innerText();
  const total = texto.replace(/\s+/g, ' ').match(/de ([\d.,]+) no total/);

  expect(total, `total fora do formato esperado em "${texto}"`).not.toBeNull();

  return Number(total[1].replace(/\D/g, ''));
}

async function abrirListagem(page, url) {
  await page.goto(url);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
  await expect(page.locator('#page_entries_info')).toBeVisible();

  return totalDaListagem(page);
}

// A listagem ignora o sentinela: abre com o id na URL e termina com o mesmo total de quando
// não há filtro nenhum.
async function ignorouOSentinela(page, caminho, campo, idEmBranco) {
  const totalSemFiltro = await abrirListagem(page, caminho);
  expect(totalSemFiltro).toBeGreaterThan(0);

  const totalComSentinela = await abrirListagem(page, urlComFiltro(caminho, { [campo]: idEmBranco }));

  expect(totalComSentinela).toBe(totalSemFiltro);
  await expect(page.locator('#resources-tbody .no_record_found')).toHaveCount(0);
}

test.describe('Contrato do id da opção em branco do select2', () => {
  test.describe('CT-01: a tela de importação renderiza a opção em branco com o sentinela', () => {
    test('a etapa (enumeração) e o modo (view) usam o mesmo id', async ({ page }) => {
      await page.goto(IMPORTACAO);
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      expect(await idDaOpcaoEmBranco(page.locator('#import-step-select'))).toBe(SENTINELA);
      expect(await idDaOpcaoEmBranco(page.locator('#import-mode-select'))).toBe(SENTINELA);
    });
  });

  test.describe('CT-02: o filtro genérico descarta o id que a listagem renderiza', () => {
    test('a etapa em branco não filtra a listagem de objetivos de aprendizagem', async ({ page }) => {
      const totalSemFiltro = await abrirListagem(page, LISTAGEM);
      const idEmBranco = await idDaOpcaoEmBranco(page.locator('#filter_by_step'));

      expect(idEmBranco).toBe(SENTINELA);

      await page.goto(urlComFiltro(LISTAGEM, { by_step: idEmBranco }));

      await expect(page.locator('#page_entries_info')).toContainText(`de ${totalSemFiltro} no total`);
      await expect(page.locator('#resources-tbody .no_record_found')).toHaveCount(0);
    });
  });

  test.describe('CT-03: um valor diferente do sentinela continua filtrando', () => {
    test('a etapa escolhida reduz a listagem de objetivos de aprendizagem', async ({ page }) => {
      const totalSemFiltro = await abrirListagem(page, LISTAGEM);

      const totalDaEtapa = await abrirListagem(page, urlComFiltro(LISTAGEM, { by_step: 'child_school' }));
      const etapas = await page.locator('#resources-tbody tr td:nth-child(3)').allTextContents();

      expect(totalDaEtapa).toBeGreaterThan(0);
      expect(totalDaEtapa).toBeLessThan(totalSemFiltro);
      expect(etapas.length).toBeGreaterThan(0);
      etapas.forEach((etapa) => expect(etapa.trim()).toBe('Educação infantil'));
    });
  });

  test.describe('CT-04: os filtros de tipo e etapa do plano de ensino ignoram o sentinela', () => {
    test('tipo de etapa em branco não filtra a listagem', async ({ page }) => {
      const totalSemFiltro = await abrirListagem(page, PLANOS_DE_ENSINO);
      const idEmBranco = await idDaOpcaoEmBranco(page.locator('#filter_by_school_term_type_id'));

      expect(totalSemFiltro).toBeGreaterThan(0);
      expect(idEmBranco).toBe(SENTINELA);

      const totalComSentinela = await abrirListagem(
        page, urlComFiltro(PLANOS_DE_ENSINO, { by_school_term_type_id: idEmBranco })
      );

      expect(totalComSentinela).toBe(totalSemFiltro);
      await expect(page.locator('#resources-tbody .no_record_found')).toHaveCount(0);
    });

    test('etapa em branco não filtra a listagem', async ({ page }) => {
      const totalSemFiltro = await abrirListagem(page, PLANOS_DE_ENSINO);
      const idEmBranco = await idDaOpcaoEmBranco(page.locator('#filter_by_school_term_type_step_id'));

      expect(totalSemFiltro).toBeGreaterThan(0);
      expect(idEmBranco).toBe(SENTINELA);

      const totalComSentinela = await abrirListagem(
        page, urlComFiltro(PLANOS_DE_ENSINO, { by_school_term_type_step_id: idEmBranco })
      );

      expect(totalComSentinela).toBe(totalSemFiltro);
    });
  });

  test.describe('CT-05: o filtro de tipo de notificação ignora o sentinela', () => {
    test('o sentinela do acompanhamento de infrequências não filtra a listagem', async ({ page }) => {
      const totalSemFiltro = await abrirListagem(page, INFREQUENCIAS);
      const idEmBranco = await idDaOpcaoEmBranco(page.locator('#filter_by_notification_type'));

      expect(totalSemFiltro).toBeGreaterThan(0);
      expect(idEmBranco).toBe(SENTINELA);

      await ignorouOSentinela(page, INFREQUENCIAS, 'by_notification_type', idEmBranco);
    });
  });
});
