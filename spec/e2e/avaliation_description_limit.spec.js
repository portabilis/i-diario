const { test, expect } = require('@playwright/test');

// Oráculo: o texto renderizado na tela (mensagem de limite, aviso e contador) e a data exibida
// na lista depois do salvamento. O `maxlength` do campo é removido nos cenários de validação do
// servidor, porque o limite do navegador impede digitar além de 80 e é justamente o caminho do
// servidor que precisa ser exercitado.

const MAX_LENGTH = 80;
const HINT = 'Máximo de 80 caracteres. Para textos longos, use o campo Observações.';
const TOO_LONG = 'deve ter no máximo 80 caracteres. Use o campo Observações para textos longos';
const OVER_LIMIT_WARNING =
  'A descrição desta avaliação tem mais de 80 caracteres. Recomendamos mover o texto para o campo Observações. O salvamento não é bloqueado enquanto a descrição não for alterada.';

const longDescription = () => 'D'.repeat(MAX_LENGTH + 1);

const descriptionField = (page) => page.locator('#avaliation_description');
const counter = (page, groupClass) => page.locator(`.${groupClass} .maxlength`);
const multipleDescriptionField = (page) =>
  page.locator('#avaliation_multiple_creator_form_description');

const avaliationRows = (page) =>
  page.locator('tbody tr').filter({ has: page.getByRole('link', { name: 'Editar' }) });

const avaliationRow = (page, description) =>
  avaliationRows(page).filter({ hasText: description }).first();

// O campo de data tem inputmask (`data-mask="99/99/9999"`): `fill()` não altera o valor, então a
// troca é feita como o professor faz, com clique, seleção e digitação.
async function setDate(page, value) {
  const field = page.locator('#avaliation_test_date');

  await field.click();
  await field.press('ControlOrMeta+a');
  await field.pressSequentially(value);
}

async function forceDescription(page, fieldId, value) {
  await page.locator(`#${fieldId}`).evaluate((element, text) => {
    element.removeAttribute('maxlength');
    element.value = text;
  }, value);
}

async function submitSave(page) {
  await page.locator('input[type=submit][value="Salvar"]').click();
}

// A lista é a fonte do registro dos cenários de edição. A descrição entra como critério porque
// uma avaliação já gravada acima do limite exibe o aviso e não serve para o cenário que exige
// uma edição aceita sem tocar na descrição.
async function openAvaliationEditWithinLimit(page) {
  await page.goto('/avaliacoes');
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

  const rows = avaliationRows(page);
  const total = await rows.count();

  for (let index = 0; index < total; index += 1) {
    const row = rows.nth(index);
    const description = (await row.locator('td').nth(5).innerText()).trim();

    if (description.length <= MAX_LENGTH) {
      await row.getByRole('link', { name: 'Editar' }).click();
      await expect(page).toHaveURL(/\/avaliacoes\/\d+\/editar$/);

      return true;
    }
  }

  return false;
}

// Mantém a data dentro da mesma etapa e fora do fim de semana, quando o calendário da escola
// costuma não permitir lançamento.
function nextSchoolDay(value) {
  const [day, month, year] = value.split('/').map(Number);
  const date = new Date(year, month - 1, day);

  do {
    date.setDate(date.getDate() + 1);
  } while (date.getDay() === 0 || date.getDay() === 6);

  const pad = (number) => String(number).padStart(2, '0');

  return `${pad(date.getDate())}/${pad(date.getMonth() + 1)}/${date.getFullYear()}`;
}

test.describe('Limite de 80 caracteres na Descrição da avaliação numérica', () => {
  test.describe('CT-01: cadastro novo mostra o texto de ajuda e o contador', () => {
    test('abre o formulário pelo menu com o limite, o contador em 80 e o texto de ajuda', async ({
      page,
    }) => {
      await page.goto('/avaliacoes');
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      await page.getByRole('button', { name: 'Nova avaliação numérica' }).click();
      await page.getByRole('link', { name: 'Da turma' }).click();

      await expect(page).toHaveURL(/\/avaliacoes\/novo$/);
      await expect(descriptionField(page)).toHaveAttribute('maxlength', String(MAX_LENGTH));
      await expect(page.locator('.avaliation_description .help-block')).toHaveText(HINT);
      await expect(counter(page, 'avaliation_description')).toHaveText(
        '80 caractere(s) restante(s)'
      );
    });
  });

  test.describe('CT-02: o contador acompanha a digitação e o campo para em 80', () => {
    test('conta os caracteres restantes e não aceita digitação além do limite', async ({ page }) => {
      await page.goto('/avaliacoes/novo');
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      await descriptionField(page).click();
      await descriptionField(page).pressSequentially('a'.repeat(20));
      await expect(counter(page, 'avaliation_description')).toHaveText(
        '60 caractere(s) restante(s)'
      );

      await descriptionField(page).pressSequentially('b'.repeat(70));

      expect((await descriptionField(page).inputValue()).length).toBe(MAX_LENGTH);
      await expect(counter(page, 'avaliation_description')).toHaveText(
        '0 caractere(s) restante(s)'
      );
    });
  });

  test.describe('CT-03: o backend recusa o cadastro novo acima de 80', () => {
    test('mostra a mensagem de limite e preserva a descrição digitada', async ({ page }) => {
      await page.goto('/avaliacoes/novo');
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      await forceDescription(page, 'avaliation_description', longDescription());
      await submitSave(page);

      await expect(page.locator('.alert-danger', { hasText: TOO_LONG })).toBeVisible({
        timeout: 15000,
      });
      expect((await descriptionField(page).inputValue()).length).toBe(MAX_LENGTH + 1);
      await expect(counter(page, 'avaliation_description')).toHaveText(
        '-1 caractere(s) restante(s)'
      );
    });
  });

  test.describe('CT-04: edição de avaliação existente salva alterando só a data', () => {
    test('salva a troca de data sem exigir mudança na descrição e restaura a data original', async ({
      page,
    }) => {
      const hasAvaliation = await openAvaliationEditWithinLimit(page);

      test.skip(
        !hasAvaliation,
        'sem avaliação com descrição dentro do limite para o usuário do .env.e2e'
      );

      const description = await descriptionField(page).inputValue();
      const originalDate = await page.locator('#avaliation_test_date').inputValue();
      const changedDate = nextSchoolDay(originalDate);

      await expect(page.locator('.alert-warning')).toHaveCount(0);
      await expect(counter(page, 'avaliation_description')).toHaveText(
        `${MAX_LENGTH - description.length} caractere(s) restante(s)`
      );

      await setDate(page, changedDate);
      await submitSave(page);

      await expect(page).toHaveURL(/\/avaliacoes$/, { timeout: 15000 });
      await expect(avaliationRow(page, description)).toContainText(changedDate);

      // Devolve a base ao estado anterior: o roteiro não deixa dado alterado.
      await avaliationRow(page, description).getByRole('link', { name: 'Editar' }).click();
      await expect(page).toHaveURL(/\/avaliacoes\/\d+\/editar$/);

      await setDate(page, originalDate);
      await submitSave(page);

      await expect(page).toHaveURL(/\/avaliacoes$/, { timeout: 15000 });
      await expect(avaliationRow(page, description)).toContainText(originalDate);
    });
  });

  test.describe('CT-05: edição com descrição acima de 80 é recusada e mostra o aviso', () => {
    test('recusa a alteração, exibe o aviso de Observações e mantém a descrição gravada', async ({
      page,
    }) => {
      const hasAvaliation = await openAvaliationEditWithinLimit(page);

      test.skip(
        !hasAvaliation,
        'sem avaliação com descrição dentro do limite para o usuário do .env.e2e'
      );

      const description = await descriptionField(page).inputValue();

      await forceDescription(page, 'avaliation_description', longDescription());
      await submitSave(page);

      await expect(page.locator('.alert-danger', { hasText: TOO_LONG })).toBeVisible({
        timeout: 15000,
      });
      await expect(page.locator('.alert-warning')).toContainText(OVER_LIMIT_WARNING);
      expect((await descriptionField(page).inputValue()).length).toBe(MAX_LENGTH + 1);

      // A alteração não foi gravada: a descrição anterior continua na lista.
      await page.goto('/avaliacoes');
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      await expect(avaliationRow(page, description)).toBeVisible();
    });
  });

  test.describe('CT-06: cadastro em múltiplas turmas', () => {
    test('exibe contador e texto de ajuda, e recusa a descrição acima de 80', async ({ page }) => {
      await page.goto('/avaliacoes/multiplas-turmas');
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      await expect(multipleDescriptionField(page)).toHaveAttribute(
        'maxlength',
        String(MAX_LENGTH)
      );
      await expect(
        page.locator('.avaliation_multiple_creator_form_description .help-block')
      ).toHaveText(HINT);
      await expect(counter(page, 'avaliation_multiple_creator_form_description')).toHaveText(
        '80 caractere(s) restante(s)'
      );

      await forceDescription(page, 'avaliation_multiple_creator_form_description', longDescription());
      await submitSave(page);

      await expect(page).toHaveURL(/\/avaliacoes\/criar-multiplas-turmas$/);
      await expect(
        page.locator('.avaliation_multiple_creator_form_description.error .help-inline')
      ).toHaveText(TOO_LONG);
    });
  });
});
