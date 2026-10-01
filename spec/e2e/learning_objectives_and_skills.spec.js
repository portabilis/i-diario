const { test, expect } = require('@playwright/test');

// Testes E2E da listagem de Objetivos de Aprendizagem e Habilidades (BNCC).
//
// Oráculo: o corpo renderizado da tabela (#resources-tbody), o texto do paginador
// (#page_entries_info) e os parâmetros da requisição que a interação dispara. A busca remota
// troca só o tbody e o paginador; o cabeçalho com os filtros permanece na página.

const LIST_PATH = '/objetivos-de-aprendizagem-e-habilidades';

const STEP_INPUT = 'filter_by_step';
const GRADE_INPUT = 'filter_by_grade';
const DISCIPLINE_INPUT = 'filter_by_discipline';
const FIELD_OF_EXPERIENCE_INPUT = 'filter_by_field_of_experience';

const CODE_COLUMN = 0;
const STEP_COLUMN = 2;
const GRADE_COLUMN = 3;
const CURRICULUM_COLUMN = 4;

const rows = (page) => page.locator('#resources-tbody tr');
const entriesInfo = (page) => page.locator('#page_entries_info');
const filterValue = (page, inputId) => page.locator(`#${inputId}`);

function exactText(text) {
  return new RegExp(`^${text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}$`);
}

async function columnValues(page, column) {
  return rows(page).evaluateAll(
    (tableRows, index) =>
      tableRows.map((row) => {
        const cell = row.querySelectorAll('td')[index];

        return cell ? cell.textContent.trim() : '';
      }),
    column
  );
}

async function openListing(page) {
  await page.goto(LIST_PATH);
  await expect(rows(page).first()).toBeVisible();
}

async function selectFilterOption(page, inputId, optionText) {
  await page.locator(`#s2id_${inputId} a.select2-choice`).click();

  const dropdown = page.locator('#select2-drop');
  await dropdown.locator('.select2-input').fill(optionText);
  await dropdown.locator('.select2-results li').filter({ hasText: exactText(optionText) }).click();
}

// A busca remota troca o corpo da tabela e o paginador por script. A espera é pela RESPOSTA da
// busca certa: esperar o render pelo timeout padrão do expect reprova na máquina lenta, em que a
// volta ao servidor passa de 5s.
function isListingSearch(response, expectedParams) {
  const request = response.request();
  const url = new URL(response.url());

  if (request.method() !== 'GET' || request.resourceType() === 'document' || url.pathname !== LIST_PATH) {
    return false;
  }

  return Object.keys(expectedParams).every(
    (key) => url.searchParams.get(`filter[${key}]`) === expectedParams[key]
  );
}

// Devolve os parâmetros da busca: o filtro incompatível tem de ser descartado ANTES de o formulário
// ser serializado, então a prova é o valor que sai na requisição, não o estado da tela depois.
async function search(page, action, expectedParams = {}) {
  const responsePromise = page.waitForResponse((response) => isListingSearch(response, expectedParams));

  await action();

  return new URL((await responsePromise).request().url()).searchParams;
}

async function selectAndCaptureParams(page, inputId, optionText, expectedParams = {}) {
  return search(page, () => selectFilterOption(page, inputId, optionText), expectedParams);
}

test.describe('Filtros de componente curricular e campo de experiência', () => {
  // A máquina que roda esta fase é bem mais lenta que a de desenvolvimento, e cada teste encadeia
  // a espera de várias buscas: quatro no caso da paginação remota.
  test.describe.configure({ timeout: 60000 });

  test.beforeEach(async ({ page }) => {
    await openListing(page);
  });

  test.describe('CT-01: exibição dos filtros e da coluna nova', () => {
    test('mostra os dois filtros e o valor traduzido em cada linha', async ({ page }) => {
      await expect(page.locator('.discipline-filter')).toBeVisible();
      await expect(page.locator('.field-of-experience-filter')).toBeVisible();
      await expect(
        page.getByRole('columnheader', { name: /Componente curricular \/ Campo de experiência/ })
      ).toBeVisible();

      const values = await columnValues(page, CURRICULUM_COLUMN);

      expect(values.length).toBeGreaterThan(0);
      values.forEach((value) => expect(value).not.toBe(''));
    });
  });

  test.describe('CT-02: filtro de Componente Curricular', () => {
    test('retorna somente os objetivos do componente Computação', async ({ page }) => {
      const params = await selectAndCaptureParams(page, DISCIPLINE_INPUT, 'Computação', {
        by_discipline: 'computing'
      });

      expect(params.get('filter[by_discipline]')).toBe('computing');

      await expect(rows(page).first()).toContainText('EF01CO01');
      await expect(entriesInfo(page)).toContainText('de 104 no total');

      const codes = await columnValues(page, CODE_COLUMN);
      codes.forEach((code) => expect(code).toMatch(/^EF\d{2}CO/));

      // "Computação" é o mesmo nome nos dois filtros: o de componente não pode alcançar a
      // Educação Infantil, que só tem campo de experiência.
      const steps = await columnValues(page, STEP_COLUMN);
      steps.forEach((step) => expect(step).not.toBe('Educação infantil'));
    });
  });

  test.describe('CT-03: filtro de Campo de Experiência', () => {
    test('retorna somente os objetivos da Educação Infantil do campo escolhido', async ({
      page
    }) => {
      const params = await selectAndCaptureParams(page, FIELD_OF_EXPERIENCE_INPUT, 'Computação', {
        by_field_of_experience: 'computing'
      });

      expect(params.get('filter[by_field_of_experience]')).toBe('computing');

      await expect(rows(page).first()).toContainText('EI03CO01');
      await expect(entriesInfo(page)).toContainText('de 11 no total');

      const steps = await columnValues(page, STEP_COLUMN);
      steps.forEach((step) => expect(step).toBe('Educação infantil'));

      const values = await columnValues(page, CURRICULUM_COLUMN);
      values.forEach((value) => expect(value).toBe('Computação'));
    });
  });

  test.describe('CT-04: troca de Etapa para a Educação Infantil', () => {
    test('oculta e limpa o filtro de Componente Curricular antes da busca', async ({ page }) => {
      await search(page, () => selectFilterOption(page, DISCIPLINE_INPUT, 'Computação'), {
        by_discipline: 'computing'
      });
      await expect(rows(page).first()).toContainText('EF01CO01');

      const params = await selectAndCaptureParams(page, STEP_INPUT, 'Educação infantil');

      expect(params.get('filter[by_step]')).toBe('child_school');
      expect(params.get('filter[by_discipline]')).toBe('');

      await expect(page.locator('.discipline-filter')).toBeHidden();
      await expect(page.locator('.field-of-experience-filter')).toBeVisible();
      await expect(filterValue(page, DISCIPLINE_INPUT)).toHaveValue('');
      await expect(page.locator('#s2id_filter_by_discipline .select2-chosen')).toHaveText(
        'Filtrar componente curricular'
      );

      await expect(rows(page).first()).toContainText('EI01CG01');
      const steps = await columnValues(page, STEP_COLUMN);
      steps.forEach((step) => expect(step).toBe('Educação infantil'));
    });
  });

  test.describe('CT-05: troca de Etapa para o Ensino Fundamental', () => {
    test('oculta e limpa o filtro de Campo de Experiência antes da busca', async ({ page }) => {
      await search(page, () => selectFilterOption(page, STEP_INPUT, 'Educação infantil'), {
        by_step: 'child_school'
      });
      await search(page, () => selectFilterOption(page, FIELD_OF_EXPERIENCE_INPUT, 'Computação'), {
        by_field_of_experience: 'computing'
      });
      await expect(entriesInfo(page)).toContainText('de 11 no total');

      const params = await selectAndCaptureParams(page, STEP_INPUT, 'Ensino fundamental');

      expect(params.get('filter[by_step]')).toBe('elementary_school');
      expect(params.get('filter[by_field_of_experience]')).toBe('');

      await expect(page.locator('.field-of-experience-filter')).toBeHidden();
      await expect(page.locator('.discipline-filter')).toBeVisible();
      await expect(filterValue(page, FIELD_OF_EXPERIENCE_INPUT)).toHaveValue('');
      await expect(page.locator('#s2id_filter_by_field_of_experience .select2-chosen')).toHaveText(
        'Filtrar campo de experiência'
      );

      await expect(rows(page).first()).toContainText('EF01CI01');
    });
  });

  test.describe('CT-06: filtros combinados com a paginação remota', () => {
    test('mantém Etapa, Componente e Série na segunda página', async ({ page }) => {
      await search(page, () => selectFilterOption(page, STEP_INPUT, 'Ensino fundamental'), {
        by_step: 'elementary_school'
      });
      await search(page, () => selectFilterOption(page, DISCIPLINE_INPUT, 'Computação'), {
        by_discipline: 'computing'
      });
      await search(page, () => selectFilterOption(page, GRADE_INPUT, '1º ano'), {
        by_grade: 'first_year'
      });
      await expect(entriesInfo(page)).toContainText('de 16 no total');

      const responsePromise = page.waitForResponse(
        (response) =>
          isListingSearch(response, {}) && new URL(response.url()).searchParams.get('page') === '2'
      );

      await page.locator('#paginator').getByRole('link', { name: '2', exact: true }).click();
      const params = new URL((await responsePromise).request().url()).searchParams;

      expect(params.get('filter[by_step]')).toBe('elementary_school');
      expect(params.get('filter[by_discipline]')).toBe('computing');
      expect(params.get('filter[by_grade]')).toBe('first_year');

      await expect(entriesInfo(page)).toContainText('Exibindo 11 à 16 de 16 no total');

      const values = await columnValues(page, CURRICULUM_COLUMN);
      values.forEach((value) => expect(value).toBe('Computação'));

      const grades = await columnValues(page, GRADE_COLUMN);
      grades.forEach((grade) => expect(grade).toContain('1º ano'));
    });
  });

  test.describe('CT-07: filtro de Código combinado com o filtro novo', () => {
    test('estreita o resultado pelo código digitado', async ({ page }) => {
      await search(page, () => selectFilterOption(page, DISCIPLINE_INPUT, 'Computação'), {
        by_discipline: 'computing'
      });
      await expect(rows(page).first()).toContainText('EF01CO01');

      await search(page, () => page.locator('#filter_by_code').pressSequentially('EF01CO03'), {
        by_code: 'EF01CO03',
        by_discipline: 'computing'
      });

      await expect(entriesInfo(page)).toContainText('de 1 no total');
      await expect(rows(page)).toHaveCount(1);
      await expect(rows(page).first()).toContainText('EF01CO03');

      expect(await columnValues(page, CURRICULUM_COLUMN)).toEqual(['Computação']);
    });
  });

  test.describe('CT-08: estado vazio', () => {
    test('a mensagem de vazio cobre a largura das colunas da tabela', async ({ page }) => {
      await search(page, () => page.locator('#filter_by_code').pressSequentially('ZZZZZZZZ'), {
        by_code: 'ZZZZZZZZ'
      });

      await expect(entriesInfo(page)).toContainText('de 0 no total');
      await expect(rows(page)).toHaveCount(1);
      await expect(rows(page).first()).toContainText('Nenhum registro encontrado');

      // A coluna nova exige que o colspan da linha de vazio acompanhe o cabeçalho
      const columnCount = await page
        .locator('table:has(#resources-tbody) thead tr')
        .last()
        .locator('th')
        .count();
      const emptyCell = rows(page).first().locator('td');

      expect(Number(await emptyCell.getAttribute('colspan'))).toBe(columnCount);
    });
  });
});
