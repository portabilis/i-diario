const { test, expect } = require('@playwright/test');

// Oráculo: o campo Etapa renderizado (as etapas do calendário da turma do registro, e não as do
// calendário da turma do perfil), a lista de alunos que o formulário carrega, a resposta dos
// endpoints JSON (422 com a mensagem, 200 com a etapa da turma), a mensagem que a tela de nova
// nota de transferência exibe quando a requisição recebe o aviso e o formulário do diário de
// recuperação renderizado com o erro de etapa no lugar de uma página de erro.
//
// As etapas vêm do calendário da turma quando ela tem um, senão do calendário da escola; por isso
// duas turmas podem ter etapas com ids diferentes. O usuário do .env.e2e tem a turma do perfil e a
// etapa dela; os registros usados aqui são de turmas de outros calendários, e o campo Etapa deles
// tem de listar as etapas da própria turma do registro.

const MESSAGE = 'A etapa informada não pertence ao calendário da turma.';
const STEP_ERROR = 'não pertence à turma selecionada';

// A base demo é fixa: o diário de recuperação de etapas 1 e a nota de transferência 1 pertencem a
// turmas que não são a turma do perfil do usuário do .env.e2e.
const RECOVERY_EDIT = '/diario-de-recuperacoes-de-etapas/1/editar';
const TRANSFER_EDIT = '/notas-de-transferencia/1/editar';
// A tela de nova nota abre na turma do perfil e lista as etapas dela: é a fonte das etapas do
// perfil usadas como contraste.
const TRANSFER_NEW = '/notas-de-transferencia/novo';

const RECOVERY_CLASSROOM =
  'school_term_recovery_diary_record_recovery_diary_record_attributes_classroom_id';
const RECOVERY_DISCIPLINE =
  'school_term_recovery_diary_record_recovery_diary_record_attributes_discipline_id';
const RECOVERY_STEP = 'school_term_recovery_diary_record_step_id';
const RECOVERY_RECORDED_AT = 'school_term_recovery_diary_record_recorded_at';
const TRANSFER_CLASSROOM = 'transfer_note_classroom_id';
const TRANSFER_DISCIPLINE = 'transfer_note_discipline_id';
const TRANSFER_STEP = 'transfer_note_step_id';
const TRANSFER_STUDENT = 'transfer_note_student_id';
const TRANSFER_RECORDED_AT = 'transfer_note_recorded_at';

const fieldValue = (page, id) => page.locator(`#${id}`).inputValue();

// O input do select2 é um hidden com as opções em `data-elements`: o que o select2 mostra sai dali.
function stepOptions(page, id) {
  return page.evaluate((inputId) => {
    const input = document.getElementById(inputId);
    return JSON.parse(input.dataset.elements).filter((element) => element.id !== 'empty');
  }, id);
}

// A descrição da etapa traz o intervalo no formato "1º Trimestre (02/01/2026 a 05/02/2026)".
function stepStartDate(step) {
  return step.text.match(/\((\d{2}\/\d{2}\/\d{4})/)[1];
}

async function openForm(page, path) {
  const response = await page.goto(path);
  expect(response.status()).toBe(200);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

  return response;
}

async function selectStep(page, id, option) {
  await page.locator(`#s2id_${id} a.select2-choice`).click();
  await page.locator('#select2-drop .select2-results li', { hasText: option }).first().click();
}

async function selectFirstStudent(page) {
  await page.locator(`#s2id_${TRANSFER_STUDENT} a.select2-choice`).click();
  await page.locator('#select2-drop .select2-results li .select2-result-label').first().click();
}

async function fillDate(page, id, value) {
  await page.locator(`#${id}`).click();
  await page.keyboard.type(value);
  await page.keyboard.press('Tab');
}

// A requisição sai da própria página, com a sessão do usuário: o cliente HTTP do Node não resolve
// o host `*.localhost` do run e a chamada ficaria pendurada.
async function apiResponse(page, path) {
  return page.evaluate(async (url) => {
    const response = await fetch(url, { headers: { Accept: 'application/json' } });

    return { status: response.status, body: await response.text() };
  }, path);
}

test.describe('Etapa fora do calendário da turma', () => {
  test('CT-01: editar o diário de recuperação de etapas de outra turma carrega a etapa da turma do registro', async ({
    page,
  }) => {
    await openForm(page, TRANSFER_NEW);

    const profileSteps = await stepOptions(page, TRANSFER_STEP);
    const profileClassroom = await fieldValue(page, TRANSFER_CLASSROOM);

    // O registro é de outra turma: o cenário do defeito.
    await openForm(page, RECOVERY_EDIT);

    const recordSteps = await stepOptions(page, RECOVERY_STEP);
    const selectedStep = await fieldValue(page, RECOVERY_STEP);
    const recordClassroom = await fieldValue(page, RECOVERY_CLASSROOM);

    expect(recordClassroom).not.toBe(profileClassroom);
    expect(recordSteps.length).toBeGreaterThan(0);
    expect(recordSteps.map((step) => String(step.id))).not.toEqual(
      profileSteps.map((step) => String(step.id))
    );
    // A etapa carregada é a da turma do registro, e não a da turma do perfil.
    expect(recordSteps.map((step) => String(step.id))).toContain(String(selectedStep));
    expect(profileSteps.map((step) => String(step.id))).not.toContain(String(selectedStep));

    // A lista de alunos do registro foi montada: o cálculo da média não estourou.
    await expect(page.locator('#recovery-diary-record-students tr.nested-fields').first()).toBeVisible();
  });

  test('CT-02: editar a nota de transferência de outra turma carrega a etapa da turma do registro', async ({
    page,
  }) => {
    await openForm(page, TRANSFER_NEW);

    const profileSteps = await stepOptions(page, TRANSFER_STEP);
    const profileClassroom = await fieldValue(page, TRANSFER_CLASSROOM);

    await openForm(page, TRANSFER_EDIT);

    const recordSteps = await stepOptions(page, TRANSFER_STEP);
    const selectedStep = await fieldValue(page, TRANSFER_STEP);
    const recordClassroom = await fieldValue(page, TRANSFER_CLASSROOM);

    expect(recordClassroom).not.toBe(profileClassroom);
    expect(recordSteps.length).toBeGreaterThan(0);
    expect(recordSteps.map((step) => String(step.id))).toContain(String(selectedStep));
    expect(profileSteps.map((step) => String(step.id))).not.toContain(String(selectedStep));
  });

  test('CT-03: os endpoints JSON avisam que a etapa não pertence ao calendário da turma', async ({
    page,
  }) => {
    await openForm(page, RECOVERY_EDIT);

    const classroom = await fieldValue(page, RECOVERY_CLASSROOM);
    const discipline = await fieldValue(page, RECOVERY_DISCIPLINE);
    const recordedAt = await fieldValue(page, RECOVERY_RECORDED_AT);
    const recordSteps = await stepOptions(page, RECOVERY_STEP);
    const validStep = recordSteps[0].id;

    await openForm(page, TRANSFER_NEW);

    const foreignStep = (await stepOptions(page, TRANSFER_STEP))[0].id;

    // A etapa do calendário do perfil não existe no calendário da turma do registro: é a mesma
    // resolução nula que derrubava o cálculo da média.
    expect(recordSteps.map((step) => String(step.id))).not.toContain(String(foreignStep));

    const query = (stepId) =>
      `classroom_id=${classroom}&discipline_id=${discipline}&step_id=${stepId}&student_id=1`;

    const requests = [
      `/alunos-do-diario-de-notas/old_notes.json?${query(foreignStep)}`,
      `/notas-de-transferencia/notas-atuais.json?${query(foreignStep)}&recorded_at=${recordedAt}`,
      `/alunos/em-recuperacao.json?classroom_id=${classroom}&discipline_id=${discipline}&step_id=${foreignStep}&date=${recordedAt}`,
    ];

    for (const path of requests) {
      const response = await apiResponse(page, path);

      expect(response.status, `a resposta de ${path}`).toBe(422);
      expect(JSON.parse(response.body).error).toBe(MESSAGE);
    }

    // Sem etapa informada o pedido não tem como ser de outro calendário: o endpoint pede a etapa.
    const blankStep = await apiResponse(
      page,
      `/alunos/em-recuperacao.json?classroom_id=${classroom}&discipline_id=${discipline}&step_id=&date=${recordedAt}`
    );
    expect(blankStep.status).toBe(422);
    expect(JSON.parse(blankStep.body).error).toBe('Informe a etapa.');

    // Controle: com a etapa da própria turma os endpoints continuam respondendo.
    const oldNotes = await apiResponse(
      page,
      `/alunos-do-diario-de-notas/old_notes.json?${query(validStep)}`
    );
    expect(oldNotes.status).toBe(200);
    expect(JSON.parse(oldNotes.body)).toHaveProperty('old_notes');

    const inRecovery = await apiResponse(
      page,
      `/alunos/em-recuperacao.json?classroom_id=${classroom}&discipline_id=${discipline}&step_id=${validStep}&date=${recordedAt}`
    );
    expect(inRecovery.status).toBe(200);
    expect(JSON.parse(inRecovery.body)).toHaveProperty('students');
  });

  test('CT-04: a tela de nova nota de transferência mostra a mensagem do servidor quando a etapa não é do calendário da turma', async ({
    page,
  }) => {
    await openForm(page, TRANSFER_NEW);

    const [step] = await stepOptions(page, TRANSFER_STEP);
    await fillDate(page, TRANSFER_RECORDED_AT, stepStartDate(step));

    const studentsLoaded = page.waitForResponse((response) => response.url().includes('/alunos?'));
    await selectStep(page, TRANSFER_STEP, step.text);
    await studentsLoaded;

    const oldNotes = page.waitForResponse((response) => response.url().includes('old_notes'));
    const currentNotes = page.waitForResponse((response) => response.url().includes('notas-atuais'));
    await selectFirstStudent(page);
    await Promise.all([oldNotes, currentNotes]);

    // Com a etapa da turma a tela carrega as notas e não exibe o aviso.
    await expect(page.locator('#flash-messages')).not.toContainText(MESSAGE);

    // Etapa que não existe no calendário da turma, como a que o select desatualizado envia.
    const staleOldNotes = page.waitForResponse((response) => response.url().includes('old_notes'));
    const staleCurrentNotes = page.waitForResponse((response) =>
      response.url().includes('notas-atuais')
    );

    await page.evaluate(() => {
      window.$('#transfer_note_step_id').val('99999999');
      window.$('#transfer_note_student_id').trigger('change');
    });

    await Promise.all([staleOldNotes, staleCurrentNotes]);

    await expect(page.locator('#flash-messages')).toContainText(MESSAGE);
  });

  test('CT-05: salvar o diário de recuperação com etapa de outro calendário mostra o aviso no formulário', async ({
    page,
  }) => {
    await openForm(page, TRANSFER_NEW);

    const [foreignStep] = await stepOptions(page, TRANSFER_STEP);

    await openForm(page, RECOVERY_EDIT);

    const recordSteps = await stepOptions(page, RECOVERY_STEP);
    expect(recordSteps.map((step) => String(step.id))).not.toContain(String(foreignStep.id));

    // O campo Etapa é readonly na edição: a etapa de outro calendário entra no input hidden, como
    // um select desatualizado enviaria no submit.
    await page.evaluate((stepId) => {
      window.$('#school_term_recovery_diary_record_step_id').val(stepId);
    }, foreignStep.id);

    const updateResponse = page.waitForResponse(
      (response) =>
        response.request().method() === 'POST' &&
        new URL(response.url()).pathname === '/diario-de-recuperacoes-de-etapas/1'
    );

    await page.getByRole('button', { name: 'Salvar' }).click();

    const response = await updateResponse;

    // A etapa de outro calendário é aviso no campo, não erro na tela.
    expect(response.status()).toBe(200);
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
    await expect(page.getByText(STEP_ERROR)).toBeVisible();
    // A média atual é calculada com a etapa do registro; sem etapa não há média a exibir, e a
    // linha de cada aluno continua renderizando.
    await expect(page.locator('#recovery-diary-record-students tr.nested-fields').first()).toBeVisible();
  });
});
