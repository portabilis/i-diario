const { test, expect } = require('@playwright/test');

// Oráculo: o próprio formulário reexibido depois da falha de validação. O defeito esconde o
// campo "Aula" atrás de um input desabilitado no reenvio do `create`, e o valor do input decide
// se a aula vai no POST seguinte. O spec lê o atributo `disabled`, o `value` do input escondido
// do select2 e os chips renderizados - sinais que só batem com o formulário liberado.

const LIST_PATH = '/registros-de-conteudos-por-disciplina';
const NEW_PATH = `${LIST_PATH}/novo`;
const CONFIG_PATH = '/configuracoes-gerais/editar';
const CONFIG_INPUT = '#general_configuration_allow_class_number_on_content_records';
const STORAGE_STATE = 'spec/e2e/.auth/user.json';
const RENDER_TIMEOUT = 15000;

const classNumberInput = (page) => page.locator('#discipline_content_record_class_number');
const classNumberGroup = (page) => page.locator('.discipline_content_record_class_number');
const classNumberCombo = (page) => page.locator('#s2id_discipline_content_record_class_number');
const classNumberChips = (page) => classNumberGroup(page).locator('.select2-search-choice');
const classNumberError = (page) => classNumberGroup(page).locator('.help-inline');
const recordDateField = (page) =>
  page.locator('#discipline_content_record_content_record_attributes_record_date');
const configInput = (page) => page.locator(CONFIG_INPUT);

// O input do select2 é escondido por CSS; quem recebe o clique é o indicador do label.
const configToggle = (page) => page.locator(`label.checkbox:has(${CONFIG_INPUT}) i`);

function futureDate(daysAhead) {
  const date = new Date();
  date.setDate(date.getDate() + daysAhead);

  const pad = (value) => String(value).padStart(2, '0');

  return `${pad(date.getDate())}/${pad(date.getMonth() + 1)}/${date.getFullYear()}`;
}

// O número de aulas vem do calendário da escola, então as opções são lidas do `data-elements`
// do próprio select2 em vez de fixadas no spec.
async function availableClassNumbers(page) {
  const elements = JSON.parse(await classNumberInput(page).getAttribute('data-elements'));

  return elements
    .map((element) => String(element.text ?? element.name))
    .filter((label) => label.length > 0);
}

async function selectClassNumber(page, label) {
  await classNumberCombo(page).click();
  await page.locator('#select2-drop').getByRole('option', { name: label, exact: true }).click();
}

async function selectClassNumbers(page, quantity) {
  const labels = (await availableClassNumbers(page)).slice(0, quantity);

  for (const label of labels) {
    await selectClassNumber(page, label);
  }

  return labels;
}

// O campo de data tem inputmask: `fill()` não altera o valor, então a troca é digitada.
async function setRecordDate(page, value) {
  await recordDateField(page).click();
  await recordDateField(page).press('ControlOrMeta+a');
  await recordDateField(page).pressSequentially(value);
}

async function saveForm(page) {
  await page.getByRole('button', { name: 'Salvar' }).click();
  await page.waitForLoadState('load');
}

// O input do select2 é escondido por CSS: quem sinaliza o campo renderizado e liberado é o
// próprio container do widget.
async function openNewRecord(page) {
  await page.goto(NEW_PATH);
  await expect(classNumberCombo(page)).toBeVisible({ timeout: RENDER_TIMEOUT });
}

async function writeClassNumberConfig(page, enabled) {
  await page.goto(CONFIG_PATH);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: RENDER_TIMEOUT });

  if ((await configInput(page).isChecked()) === enabled) {
    return;
  }

  await configToggle(page).click();
  await saveForm(page);
  await expect(configInput(page)).toBeChecked({ checked: enabled });
}

// A configuração é do tenant inteiro: o valor original volta no afterAll mesmo se um cenário
// falhar, para a suíte não deixar a tela de registros com o campo Aula ligado.
let originalConfigEnabled = null;

test.beforeAll(async ({ browser }) => {
  const context = await browser.newContext({ storageState: STORAGE_STATE });
  const page = await context.newPage();

  await page.goto(CONFIG_PATH);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: RENDER_TIMEOUT });
  originalConfigEnabled = await configInput(page).isChecked();
  await writeClassNumberConfig(page, true);

  await context.close();
});

test.afterAll(async ({ browser }) => {
  if (originalConfigEnabled === null) {
    return;
  }

  const context = await browser.newContext({ storageState: STORAGE_STATE });
  const page = await context.newPage();

  await writeClassNumberConfig(page, originalConfigEnabled);

  await context.close();
});

test.describe('Campo Aula no reenvio do registro de conteúdos por disciplina', () => {
  test.describe('CT-01: sem aula escolhida o formulário volta com o erro no campo', () => {
    test('mostra "não pode ficar em branco" em vez de responder sucesso', async ({ page }) => {
      await openNewRecord(page);

      await saveForm(page);

      await expect(page).toHaveURL(new RegExp(`${LIST_PATH}$`));
      await expect(classNumberGroup(page)).toHaveClass(/error/);
      await expect(classNumberError(page)).toHaveText('não pode ficar em branco');
      await expect(classNumberInput(page)).not.toHaveAttribute('disabled');
    });
  });

  test.describe('CT-02: o formulário reexibido mantém o campo liberado e as aulas escolhidas', () => {
    test('preserva as duas aulas e não desabilita o campo depois do erro de validação', async ({
      page,
    }) => {
      await openNewRecord(page);

      const chosen = await selectClassNumbers(page, 2);
      expect(chosen).toHaveLength(2);
      await expect(classNumberInput(page)).toHaveValue(chosen.join(','));

      // Data futura é recusada por `on_or_before: Date.current` e reexibe o formulário.
      await setRecordDate(page, futureDate(7));
      await saveForm(page);

      await expect(page).toHaveURL(new RegExp(`${LIST_PATH}$`));
      await expect(classNumberInput(page)).not.toHaveAttribute('disabled');
      await expect(classNumberInput(page)).toHaveValue(chosen.join(','));
      await expect(classNumberChips(page)).toHaveCount(chosen.length);
    });
  });

  test.describe('CT-03: o reenvio do formulário reexibido não perde a aula', () => {
    test('reenvia com o número da aula e volta ao formulário, sem estourar', async ({ page }) => {
      await openNewRecord(page);

      const chosen = await selectClassNumbers(page, 2);
      await setRecordDate(page, futureDate(7));
      await saveForm(page);

      await expect(classNumberInput(page)).toHaveValue(chosen.join(','));

      // Reenvio sem tocar em nada: o erro de data persiste e a aula continua no POST.
      await saveForm(page);

      await expect(page).toHaveURL(new RegExp(`${LIST_PATH}$`));
      await expect(classNumberInput(page)).toHaveValue(chosen.join(','));
      await expect(page.locator('.alert-danger').first()).toBeVisible();
    });
  });
});
