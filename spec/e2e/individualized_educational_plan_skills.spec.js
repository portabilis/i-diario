const { test, expect } = require('@playwright/test');

// Roteiro em docs/e2e/pei-habilidades-roteiro.md. Mesmos pré-requisitos do rascunho do PEI: o
// usuário do .env.e2e é administrador ou servidor com uma turma no perfil que tenha um aluno
// cursando sem PEI no ano letivo e ao menos uma disciplina vinculada, e hoje é dia letivo.
const INDEX_PATH = '/planos-educacionais-individualizados';
const STUDENT = 'individualized_educational_plan_student_id';
const MAX_STUDENTS_TRIED = 5;

const step = (page, number) => page.locator('#pei-wizard .steps li').nth(number - 1);
const pane = (page, number) => page.locator(`#pei-step-${number}`);
const isDraftSave = (response) => ['POST', 'PATCH'].includes(response.request().method()) &&
  response.url().includes(INDEX_PATH) && (response.request().postData() || '').includes('draft=1');
const skillRows = (page) => pane(page, 5).locator('.iep-skill-table tr.iep-skill-item');
const skillRow = (page, text) => skillRows(page).filter({ hasText: text });

async function openPlan(page, planPath) {
  await page.goto(planPath);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
  await expect(page.locator('#pei-wizard')).toBeVisible();
}

// Troca de etapa que precisa salvar: espera a resposta do rascunho antes de seguir.
async function goToStepSaving(page, number) {
  const saved = page.waitForResponse(isDraftSave);
  await step(page, number).click();
  await saved;
  await expect(step(page, number)).toHaveClass(/active/);
}

async function selectStudentWithoutPlan(page) {
  for (let index = 0; index < MAX_STUDENTS_TRIED; index += 1) {
    await page.locator(`#s2id_${STUDENT} a.select2-choice`).click();
    const options = page.locator('#select2-drop .select2-results li .select2-result-label');
    await expect(options.first()).toBeVisible();
    const names = (await options.allTextContents()).map((text) => text.trim()).filter(Boolean);

    if (index >= names.length) {
      await page.keyboard.press('Escape');
      return null;
    }

    const studentData = page.waitForResponse((response) => response.url().includes('student_data'));
    await page.locator('#select2-drop .select2-results li', { hasText: names[index] }).first().click();
    const data = await (await studentData).json();

    if (!data.has_existing_plan) { return names[index]; }
  }

  return null;
}

// Digitado tecla a tecla: o campo tem máscara, que descarta no blur um valor atribuído de uma vez.
async function typeFirstReviewDate(page, date) {
  const input = page.locator('#iep-review-dates input.datepicker').first();
  await input.click();
  await input.pressSequentially(date.replace(/\D/g, ''));
  await expect(input).toHaveValue(date);
  await input.press('Tab');
}

async function addSkill(list, text) {
  const field = list.locator('.iep-skill-add');
  await field.fill(text);
  await field.press('Enter');
  await expect(list.locator('.iep-skill-item', { hasText: text })).toBeVisible();
}

test.describe.serial('Plano Educacional Individualizado - habilidades entre as etapas 4 e 5', () => {
  const reviewDate = `10/12/${new Date().getFullYear()}`;
  let planPath;
  let studentName;

  test('CT-01: as habilidades da etapa 4 aparecem pendentes na etapa 5, na disciplina espelhada', async ({ page }) => {
    await page.goto(`${INDEX_PATH}/novo`);
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

    studentName = await selectStudentWithoutPlan(page);
    test.skip(!studentName, 'a turma do perfil não tem aluno cursando sem PEI no ano letivo');

    await typeFirstReviewDate(page, reviewDate);
    const created = page.waitForResponse(isDraftSave);
    await step(page, 4).click();
    const response = await created;
    test.skip(response.status() === 422, 'o rascunho foi recusado: a data de hoje pode não ser dia letivo da turma');
    await expect(step(page, 4)).toHaveClass(/active/);
    planPath = new URL(page.url()).pathname;

    const addDiscipline = pane(page, 4).locator('.iep-add-component').first();
    test.skip(!(await addDiscipline.isVisible()), 'a turma do perfil não tem disciplina vinculada');
    await addDiscipline.click();
    await page.locator('#s2id_iep-component-modal-select a.select2-choice').click();
    await page.locator('#select2-drop .select2-results li').first().click();
    await page.locator('#iep-component-modal-confirm').click();

    const panel = pane(page, 4).locator('.iep-component-panel:visible');
    await panel.locator('textarea[name$="[stage_objectives]"]').fill('Objetivos da etapa do teste');
    const list = panel.locator('.iep-skill-list');
    await addSkill(list, 'Habilidade E2E um');
    await addSkill(list, 'Habilidade E2E dois');
    await expect(list.locator('.iep-skill-item .iep-skill-position')).toHaveCount(2);

    await goToStepSaving(page, 5);

    const evaluationPanel = pane(page, 5).locator('.iep-component-panel:visible');
    await expect(pane(page, 5).locator('.iep-component-pills li')).toHaveCount(1);
    await expect(evaluationPanel.locator('legend .remove_fields')).toHaveCount(0);
    await expect(skillRows(page)).toHaveCount(2);
    await expect(skillRows(page).locator('.iep-skill-badge-pending')).toHaveCount(2);
    await expect(skillRows(page).locator('.remove_fields')).toHaveCount(0);
    await expect(evaluationPanel.locator('.iep-planning-reference')).toContainText('Objetivos da etapa do teste');
  });

  test('CT-02: classificar, editar e incluir habilidade extra na etapa 5 é salvo na troca de etapa', async ({ page }) => {
    test.skip(!planPath, 'o rascunho não foi criado');
    await openPlan(page, planPath);
    await step(page, 5).click();

    // O rádio do SmartAdmin fica escondido atrás do <i> do label: o clique vai no label.
    await skillRow(page, 'Habilidade E2E um').locator('label.iep-skill-status[title="Adquirida"]').click();
    await expect(skillRow(page, 'Habilidade E2E um').locator('input[type="radio"][value="acquired"]')).toBeChecked();
    await expect(skillRow(page, 'Habilidade E2E um').locator('.iep-skill-badge-pending')).toHaveCount(0);

    const edited = skillRow(page, 'Habilidade E2E dois');
    await edited.locator('.iep-skill-edit').click();
    await edited.locator('.iep-skill-input').fill('Habilidade E2E dois (editada na avaliação)');
    await edited.locator('.iep-skill-input').press('Enter');
    await expect(edited.locator('.iep-skill-text')).toHaveText('Habilidade E2E dois (editada na avaliação)');

    await addSkill(pane(page, 5).locator('.iep-component-panel:visible .iep-skill-list'), 'Habilidade E2E extra');
    await expect(skillRow(page, 'Habilidade E2E extra').locator('.remove_fields')).toHaveCount(1);

    await goToStepSaving(page, 4);
    await expect(pane(page, 4).locator('.iep-skill-item .iep-skill-text')).toHaveText(['Habilidade E2E um', 'Habilidade E2E dois']);

    await openPlan(page, planPath);
    await step(page, 5).click();
    await expect(skillRow(page, 'Habilidade E2E um').locator('input[type="radio"][value="acquired"]')).toBeChecked();
    await expect(skillRow(page, 'Habilidade E2E dois (editada na avaliação)')).toHaveCount(1);
    await expect(skillRow(page, 'Habilidade E2E extra')).toHaveCount(1);
    await expect(skillRows(page)).toHaveCount(3);
  });

  test('CT-03: remover as habilidades na etapa 4 sinaliza as já avaliadas na etapa 5, com lixeira', async ({ page }) => {
    test.skip(!planPath, 'o rascunho não foi criado');
    await openPlan(page, planPath);
    await step(page, 4).click();

    const list = pane(page, 4).locator('.iep-component-panel:visible .iep-skill-list');
    await list.locator('.iep-skill-item', { hasText: 'Habilidade E2E um' }).locator('.remove_fields').click();
    await list.locator('.iep-skill-item', { hasText: 'Habilidade E2E dois' }).locator('.remove_fields').click();
    await expect(list.locator('.iep-skill-item:visible')).toHaveCount(0);

    await goToStepSaving(page, 5);

    const unlinked = skillRow(page, 'Habilidade E2E um');
    await expect(unlinked.locator('.iep-skill-badge-unlinked')).toBeVisible();
    await expect(unlinked.locator('.remove_fields')).toHaveCount(1);
    await expect(unlinked.locator('input[type="radio"][value="acquired"]')).toBeChecked();
    await expect(skillRow(page, 'Habilidade E2E dois (editada na avaliação)')).toHaveCount(1);
    await expect(skillRows(page)).toHaveCount(3);
    await expect(skillRows(page).locator('.iep-skill-badge-pending')).toHaveCount(2);
  });

  test('CT-04: excluir o PEI pela listagem', async ({ page }) => {
    test.skip(!planPath, 'o rascunho não foi criado');
    await page.goto(INDEX_PATH);
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

    const row = page.locator('#resources-tbody tr', { hasText: studentName });
    page.once('dialog', (dialog) => dialog.accept());
    await row.locator('a[data-method="delete"]').click();

    await expect(page.locator('#resources-tbody tr', { hasText: studentName })).toHaveCount(0);
  });
});
