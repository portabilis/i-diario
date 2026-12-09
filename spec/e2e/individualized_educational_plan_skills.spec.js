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
    await addSkill(list, 'Habilidade E2E três');
    await expect(list.locator('.iep-skill-item .iep-skill-position')).toHaveCount(3);

    await goToStepSaving(page, 5);

    const evaluationPanel = pane(page, 5).locator('.iep-component-panel:visible');
    await expect(pane(page, 5).locator('.iep-component-pills li')).toHaveCount(1);
    await expect(evaluationPanel.locator('legend .remove_fields')).toHaveCount(0);
    await expect(skillRows(page)).toHaveCount(3);
    await expect(skillRows(page).locator('.iep-skill-badge-pending:visible')).toHaveCount(3);
    // Habilidade ainda planejada tem a lixeira que dispensa, não a que apaga.
    await expect(skillRows(page).locator('.remove_fields')).toHaveCount(0);
    await expect(skillRows(page).locator('.iep-skill-dismiss')).toHaveCount(3);
    // A referência da etapa 4 vem fechada; a seta abre o campo e mostra o texto.
    const objectivesField = evaluationPanel.locator('.iep-planning-field', { hasText: 'Objetivos da etapa' });
    await expect(objectivesField.locator('.iep-planning-field-body')).toBeHidden();
    await objectivesField.locator('.iep-planning-field-toggle').click();
    await expect(objectivesField.locator('.iep-planning-field-body')).toContainText('Objetivos da etapa do teste');
    await expect(objectivesField.locator('.iep-planning-field-body')).toBeVisible();
    await expect(objectivesField.locator('.iep-planning-field-toggle .fa-caret-down')).toBeVisible();
  });

  test('CT-02: habilidade repetida é recusada com aviso, ignorando maiúsculas e acentos, também na edição', async ({ page }) => {
    test.skip(!planPath, 'o rascunho não foi criado');
    await openPlan(page, planPath);
    // O tema pode forçar o cinza das dicas (.help-block) com !important; o aviso é erro e fica vermelho mesmo assim.
    await page.addStyleTag({ content: '.help-block { color: #595959 !important; }' });
    await step(page, 4).click();

    const list = pane(page, 4).locator('.iep-component-panel:visible .iep-skill-list');
    const field = list.locator('.iep-skill-add');
    const warning = list.locator('.iep-skill-add-warning');

    // Só maiúsculas diferentes: recusada, o texto fica no campo e a lista não muda.
    await field.fill('HABILIDADE E2E UM');
    await field.press('Enter');
    await expect(warning).toBeVisible();
    await expect(warning).toHaveText('Esta habilidade já está na lista.');
    await expect(warning).toHaveCSS('color', 'rgb(185, 74, 72)');
    await expect(warning).toHaveAttribute('role', 'alert');
    await expect(field).toHaveValue('HABILIDADE E2E UM');
    await expect(list.locator('.iep-skill-item:visible')).toHaveCount(3);

    // Voltar a digitar esconde o aviso; só o acento diferente também é recusado.
    await field.fill('Habilidade E2E tres');
    await expect(warning).toBeHidden();
    await field.press('Enter');
    await expect(warning).toBeVisible();
    await expect(list.locator('.iep-skill-item:visible')).toHaveCount(3);
    await field.fill('');

    // Na edição, o item em edição não conta como repetido de si mesmo, mas os outros contam.
    const edited = list.locator('.iep-skill-item', { hasText: 'Habilidade E2E dois' });
    await edited.locator('.iep-skill-edit').click();
    await expect(field).toHaveValue('Habilidade E2E dois');
    await field.fill('habilidade e2e um');
    await field.press('Enter');
    await expect(warning).toBeVisible();
    await expect(edited).toBeHidden(); // segue em edição
    await field.fill('Habilidade E2E dois');
    await field.press('Enter');
    await expect(edited).toBeVisible();
    await expect(list.locator('.iep-skill-item:visible .iep-skill-text'))
      .toHaveText(['Habilidade E2E um', 'Habilidade E2E dois', 'Habilidade E2E três']);
  });

  test('CT-03: a visualização mostra as habilidades planejadas pendentes na etapa 5 antes de qualquer avaliação', async ({ page }) => {
    test.skip(!planPath, 'o rascunho não foi criado');
    await page.goto(planPath.replace(/\/(editar|edit)$/, ''));
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
    await step(page, 5).click();

    await expect(skillRows(page)).toHaveCount(3);
    await expect(skillRows(page).locator('.iep-skill-badge-pending')).toHaveCount(3);
    await expect(pane(page, 5).locator('.iep-skill-add')).toHaveCount(0);
  });

  test('CT-04: classificar, editar e incluir habilidade extra na etapa 5 é salvo na troca de etapa', async ({ page }) => {
    test.skip(!planPath, 'o rascunho não foi criado');
    await openPlan(page, planPath);
    await step(page, 5).click();

    // O rádio do SmartAdmin fica escondido atrás do <i> do label: o clique vai no label.
    const acquiredLabel = skillRow(page, 'Habilidade E2E um').locator('label.iep-skill-status[title="Adquirida"]');
    const acquiredRadio = skillRow(page, 'Habilidade E2E um').locator('input[type="radio"][value="acquired"]');
    await acquiredLabel.click();
    await expect(acquiredRadio).toBeChecked();
    await expect(skillRow(page, 'Habilidade E2E um').locator('.iep-skill-badge-pending')).toBeHidden();
    // Clicar de novo desmarca e volta a pendente; marca outra vez para seguir o cenário.
    await acquiredLabel.click();
    await expect(acquiredRadio).not.toBeChecked();
    await expect(skillRow(page, 'Habilidade E2E um').locator('.iep-skill-badge-pending')).toBeVisible();
    await acquiredLabel.click();
    await expect(acquiredRadio).toBeChecked();

    // O lápis devolve o texto ao campo de adição; o Enter grava no mesmo item e o mostra de novo.
    const edited = skillRow(page, 'Habilidade E2E dois');
    const evaluationList = pane(page, 5).locator('.iep-component-panel:visible .iep-skill-list');
    await edited.locator('.iep-skill-edit').click();
    await expect(evaluationList.locator('.iep-skill-add')).toHaveValue('Habilidade E2E dois');
    await expect(edited).toBeHidden();
    await evaluationList.locator('.iep-skill-add').fill('Habilidade E2E dois (editada na avaliação)');
    await evaluationList.locator('.iep-skill-add').press('Enter');
    await expect(edited.locator('.iep-skill-text')).toHaveText('Habilidade E2E dois (editada na avaliação)');
    await expect(edited).toBeVisible();

    await addSkill(evaluationList, 'Habilidade E2E extra');
    await expect(skillRow(page, 'Habilidade E2E extra').locator('.remove_fields')).toHaveCount(1);

    await goToStepSaving(page, 4);
    await expect(pane(page, 4).locator('.iep-skill-item .iep-skill-text'))
      .toHaveText(['Habilidade E2E um', 'Habilidade E2E dois', 'Habilidade E2E três']);

    await openPlan(page, planPath);
    await step(page, 5).click();
    await expect(skillRow(page, 'Habilidade E2E um').locator('input[type="radio"][value="acquired"]')).toBeChecked();
    await expect(skillRow(page, 'Habilidade E2E dois (editada na avaliação)')).toHaveCount(1);
    await expect(skillRow(page, 'Habilidade E2E extra')).toHaveCount(1);
    await expect(skillRows(page)).toHaveCount(4);
  });

  test('CT-05: excluir na etapa 5 uma habilidade ainda planejada a dispensa, sem voltar nem mexer na etapa 4', async ({ page }) => {
    test.skip(!planPath, 'o rascunho não foi criado');
    await openPlan(page, planPath);
    await step(page, 5).click();

    await skillRow(page, 'Habilidade E2E três').locator('.iep-skill-dismiss').click();
    await expect(skillRow(page, 'Habilidade E2E três')).toBeHidden();

    await goToStepSaving(page, 4);
    await expect(pane(page, 4).locator('.iep-skill-item', { hasText: 'Habilidade E2E três' })).toBeVisible();

    await openPlan(page, planPath);
    await step(page, 5).click();
    await expect(skillRow(page, 'Habilidade E2E três')).toHaveCount(0);
    await expect(skillRows(page)).toHaveCount(3);
  });

  test('CT-06: remover as habilidades na etapa 4 sinaliza as já avaliadas na etapa 5, com lixeira', async ({ page }) => {
    test.skip(!planPath, 'o rascunho não foi criado');
    await openPlan(page, planPath);
    await step(page, 4).click();

    const list = pane(page, 4).locator('.iep-component-panel:visible .iep-skill-list');
    await list.locator('.iep-skill-item', { hasText: 'Habilidade E2E um' }).locator('.remove_fields').click();
    await list.locator('.iep-skill-item', { hasText: 'Habilidade E2E dois' }).locator('.remove_fields').click();
    // "três" continua planejada (foi só dispensada na etapa 5).
    await expect(list.locator('.iep-skill-item:visible')).toHaveText(['Habilidade E2E três']);

    await goToStepSaving(page, 5);

    const unlinked = skillRow(page, 'Habilidade E2E um');
    await expect(unlinked.locator('.iep-skill-badge-unlinked')).toBeVisible();
    await expect(unlinked.locator('.remove_fields')).toHaveCount(1); // fora do planejamento: apaga de fato
    await expect(unlinked.locator('input[type="radio"][value="acquired"]')).toBeChecked();
    await expect(skillRow(page, 'Habilidade E2E dois (editada na avaliação)')).toHaveCount(1);
    await expect(skillRows(page)).toHaveCount(3);
    await expect(skillRows(page).locator('.iep-skill-badge-pending:visible')).toHaveCount(2);
  });

  test('CT-07: excluir o PEI pela listagem', async ({ page }) => {
    test.skip(!planPath, 'o rascunho não foi criado');
    await page.goto(INDEX_PATH);
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

    const row = page.locator('#resources-tbody tr', { hasText: studentName });
    page.once('dialog', (dialog) => dialog.accept());
    await row.locator('a[data-method="delete"]').click();

    await expect(page.locator('#resources-tbody tr', { hasText: studentName })).toHaveCount(0);
  });
});
