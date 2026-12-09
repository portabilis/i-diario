const fs = require('node:fs');
const zlib = require('node:zlib');
const { test, expect } = require('@playwright/test');

// O usuário do .env.e2e precisa ter no perfil um professor vinculado a mais de uma
// turma na escola do perfil; sem isso a troca de turma não tem o que exercitar.
const CLASSROOM = 'exam_record_report_form_classroom_id';
const DISCIPLINE = 'exam_record_report_form_discipline_id';
const STEP = 'exam_record_report_form_school_calendar_step_id';
const CLASSROOM_STEP = 'exam_record_report_form_school_calendar_classroom_step_id';

// O relatório é renderizado antes da resposta, então o teto do POST é maior que o padrão.
const REPORT_TIMEOUT = 120000;

const chosen = (page, id) => page.locator(`#s2id_${id} .select2-chosen`);

async function listOptions(page, id) {
  await page.locator(`#s2id_${id} a.select2-choice`).click();
  const labels = page.locator('#select2-drop .select2-results li .select2-result-label');
  await expect(labels.first()).toBeVisible();
  const options = (await labels.allTextContents()).map((text) => text.trim()).filter(Boolean);
  await page.keyboard.press('Escape');

  return options;
}

// A troca de turma busca a etapa e as disciplinas em paralelo, e cada campo é preenchido pela
// resposta da sua busca: a espera é pelas duas, senão o campo que responde depois chega vazio
async function selectClassroom(page, description) {
  const loaded = [
    page.waitForResponse((response) => response.url().includes('disciplin')),
    page.waitForResponse((response) => response.url().includes('fetch_step'))
  ];

  await page.locator(`#s2id_${CLASSROOM} a.select2-choice`).click();
  await page.locator('#select2-drop .select2-results li', { hasText: description }).first().click();
  await Promise.all(loaded);
}

// Oráculo dos cenários de etapa: o formulário renderizado na aba que o Imprimir abre, com a
// mensagem no campo Etapa. Uma página de erro nessa aba não tem o campo nem a mensagem.
const STEP_REJECTED = 'não pertence ao calendário da turma selecionada';
const NO_RESULTS = 'Nenhum resultado foi encontrado para os dados informados';
// Maior id do tipo integer do PostgreSQL: não existe como etapa em nenhuma base
const MISSING_STEP_ID = '2147483647';

const stepField = (page, id) => page.locator(`#s2id_${id}`)
  .locator('xpath=ancestor::div[contains(@class, "controls")]');

async function printWithSteps(page, steps) {
  // A tela só oferece etapas da turma escolhida: a etapa de outro calendário entra direto nos campos
  // da requisição, e o campo que não estiver na página entra como hidden com o mesmo name
  await page.evaluate((values) => {
    const form = document.querySelector('#send-form').form;

    Object.entries(values).forEach(([name, value]) => {
      let input = form.elements[name];
      if (!input) {
        input = Object.assign(document.createElement('input'), { type: 'hidden', name });
        form.appendChild(input);
      }
      input.value = value;
    });
  }, {
    'exam_record_report_form[school_calendar_step_id]': steps.school,
    'exam_record_report_form[school_calendar_classroom_step_id]': steps.classroom,
  });

  return printReport(page);
}

async function printReport(page) {
  const popupOpened = page.waitForEvent('popup');
  await page.locator('#send-form').click();
  const popup = await popupOpened;
  await popup.waitForLoadState();

  return popup;
}

async function selectOption(page, id, label) {
  await page.locator(`#s2id_${id} a.select2-choice`).click();
  await page.locator('#select2-drop .select2-results li', { hasText: label }).first().click();
}

// O Prawn grava o PDF com os streams comprimidos em Flate, os carimbos do cabeçalho e do
// rodapé como XObjects sem compressão e o texto em strings hexadecimais de um byte por
// caractere. Sem descomprimir e decodificar, o conteúdo do relatório não é legível pelo
// teste, e o oráculo viraria só "veio um arquivo".
function reportText(buffer) {
  const raw = buffer.toString('latin1');
  const streamPattern = /stream\r?\n([\s\S]*?)endstream/g;
  const parts = [];
  let stream;

  while ((stream = streamPattern.exec(raw)) !== null) {
    try {
      parts.push(zlib.inflateSync(Buffer.from(stream[1], 'latin1')).toString('latin1'));
    } catch (error) {
      parts.push(stream[1]);
    }
  }

  const operands =
    parts.join('\n').match(/(?:\[[^\]]*\]|<[0-9A-Fa-f]*>|\((?:[^()\\]|\\.)*\))\s*(?:TJ|Tj)/g) || [];

  return operands
    .map((operand) => {
      const hex = (operand.match(/<([0-9A-Fa-f]+)>/g) || []).map((value) =>
        Buffer.from(value.slice(1, -1), 'hex').toString('latin1')
      ).join('');
      const literal = (operand.match(/\((?:[^()\\]|\\.)*\)/g) || [])
        .map((value) => value.slice(1, -1))
        .join('');

      return hex + literal;
    })
    .join(' ')
    .replace(/\s+/g, ' ');
}

// O botão "Imprimir" abre o relatório em outra aba (o formulário tem target="_blank") e o
// navegador baixa o PDF. Quando a etapa não tem nota lançada, o PDF não sai: a aba abre com
// o formulário e o aviso de validação. A resposta do POST não serve de oráculo aqui, porque
// ela chega antes de o Playwright entregar a aba nova.
async function submitReport(page, context) {
  const downloadPromise = page
    .waitForEvent('download', { timeout: REPORT_TIMEOUT })
    .then((download) => download, () => null);

  const popupPromise = context.waitForEvent('page', { timeout: REPORT_TIMEOUT });
  await page.locator('#send-form').click();
  const popup = await popupPromise;

  const validationPromise = popup
    .locator('form.smart-form')
    .waitFor({ timeout: REPORT_TIMEOUT })
    .then(() => null, () => null);

  const download = await Promise.race([downloadPromise, validationPromise]);
  const validationError = download ? null : await popup.locator('.alert-danger').first().innerText();

  await popup.close().catch(() => {});

  return { download, validationError };
}

test.describe('Registro de avaliações numéricas', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/relatorios/registro-de-avaliacoes');
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
  });

  test('CT-01: a troca de turma mantém as disciplinas restritas ao professor do perfil', async ({ page }) => {
    const initialClassroom = (await chosen(page, CLASSROOM).textContent()).trim();
    const initialDisciplines = await listOptions(page, DISCIPLINE);
    const otherClassrooms = (await listOptions(page, CLASSROOM)).filter((name) => name !== initialClassroom);

    test.skip(otherClassrooms.length === 0, 'o professor do perfil tem uma turma só nesta escola');

    await selectClassroom(page, otherClassrooms[0]);
    await selectClassroom(page, initialClassroom);

    expect(await listOptions(page, DISCIPLINE)).toEqual(initialDisciplines);
  });

  test('CT-02: a troca de turma só pré-seleciona a disciplina quando há uma única opção', async ({ page }) => {
    const initialClassroom = (await chosen(page, CLASSROOM).textContent()).trim();
    const otherClassrooms = (await listOptions(page, CLASSROOM)).filter((name) => name !== initialClassroom);

    test.skip(otherClassrooms.length === 0, 'o professor do perfil tem uma turma só nesta escola');

    await selectClassroom(page, otherClassrooms[0]);
    const disciplines = await listOptions(page, DISCIPLINE);
    const expected = disciplines.length === 1 ? disciplines[0] : '';

    await expect(chosen(page, DISCIPLINE)).toHaveText(expected);
  });

  test('CT-03: a troca de turma deixa a etapa em branco', async ({ page }) => {
    const initialClassroom = (await chosen(page, CLASSROOM).textContent()).trim();
    const otherClassrooms = (await listOptions(page, CLASSROOM)).filter((name) => name !== initialClassroom);

    test.skip(otherClassrooms.length === 0, 'o professor do perfil tem uma turma só nesta escola');

    await selectClassroom(page, otherClassrooms[0]);

    // A tela mostra o campo de etapa da turma quando ela tem calendário próprio
    const stepId = (await page.locator('[classroom-step-container]').isHidden()) ? STEP : CLASSROOM_STEP;

    await expect(chosen(page, stepId)).toHaveText('');
    expect((await listOptions(page, stepId)).length).toBeGreaterThan(0);
  });

  // Oráculo da falha da busca de etapa: a resposta de disciplinas que o servidor devolveu,
  // comparada com o que o campo Disciplina mostra, a etapa em branco e a mensagem em
  // #flash-messages. Com a troca travada, não sai requisição de disciplinas, a etapa antiga fica
  // na tela e nenhuma mensagem aparece.
  const STEP_ERROR = 'Ocorreu um erro ao buscar a etapa da turma.';

  test.describe('falha da busca de etapa na troca de turma', () => {
    let otherClassroom;

    test.beforeEach(async ({ page }) => {
      const initialClassroom = (await chosen(page, CLASSROOM).textContent()).trim();
      otherClassroom = (await listOptions(page, CLASSROOM)).filter((name) => name !== initialClassroom)[0];

      test.skip(!otherClassroom, 'o professor do perfil tem uma turma só nesta escola');

      // A etapa escolhida antes da troca é o que o cenário prova que sai da tela
      const stepId = (await page.locator('[classroom-step-container]').isHidden()) ? STEP : CLASSROOM_STEP;
      const steps = await listOptions(page, stepId);
      await selectOption(page, stepId, steps[0]);
    });

    // A falha de produção: o XHR segue o redirect da página de erro e recebe HTML com status 200
    const respondWithErrorPage = (page) => page.route('**/relatorios/fetch_step*', (route) => route.fulfill({
      status: 200,
      contentType: 'text/html; charset=utf-8',
      body: '<!DOCTYPE html><html><body><div id="left-panel"></div></body></html>'
    }));

    async function changeClassroomWithBrokenStep(page) {
      const disciplinesResponse = page
        .waitForResponse((response) => response.url().includes('disciplin'), { timeout: 20000 })
        .catch(() => null);

      await page.locator(`#s2id_${CLASSROOM} a.select2-choice`).click();
      await page.locator('#select2-drop .select2-results li', { hasText: otherClassroom }).first().click();

      return disciplinesResponse;
    }

    async function expectDisciplinesLoadedAndStepCleared(page) {
      const disciplinesResponse = await changeClassroomWithBrokenStep(page);

      expect(disciplinesResponse, 'a troca de turma não buscou as disciplinas').not.toBeNull();

      const { disciplines } = await disciplinesResponse.json();
      const loaded = (await listOptions(page, DISCIPLINE)).sort();

      expect(loaded).toEqual(disciplines.map((discipline) => discipline.text).sort());
      await expect(chosen(page, STEP)).toHaveText('');
      await expect(chosen(page, CLASSROOM_STEP)).toHaveText('');
      await expect(page.locator('#flash-messages')).toContainText(STEP_ERROR);
    }

    test('CT-09: resposta de etapa que não é JSON mostra a mensagem e carrega as disciplinas', async ({ page }) => {
      await respondWithErrorPage(page);

      await expectDisciplinesLoadedAndStepCleared(page);
    });

    test('CT-10: resposta de etapa no formato de lista é tratada como falha da busca', async ({ page }) => {
      await page.route('**/relatorios/fetch_step*', (route) => route.fulfill({
        status: 200,
        contentType: 'application/json; charset=utf-8',
        body: JSON.stringify([{ id: 1, description: '1º Bimestre' }])
      }));

      await expectDisciplinesLoadedAndStepCleared(page);
    });
  });

  test.describe('etapa conforme o calendário da turma escolhida', () => {
    test.beforeEach(async ({ page }) => {
      // Os cenários partem de uma turma que segue as etapas da escola, com disciplina escolhida
      test.skip(
        await page.locator('[classroom-step-container]').isVisible(),
        'a turma do perfil tem calendário próprio'
      );
      test.skip((await chosen(page, DISCIPLINE).textContent()).trim() === '', 'o perfil não tem disciplina');
    });

    test('CT-04: turma que segue a escola mostra só o campo de etapa da escola', async ({ page }) => {
      await expect(page.locator('[school-step-container]')).toBeVisible();
      await expect(page.locator('[classroom-step-container]')).toBeHidden();
      expect((await listOptions(page, STEP)).length).toBeGreaterThan(0);
    });

    test('CT-05: etapa da turma enviada para turma que segue a escola volta com erro em Etapa', async ({ page }) => {
      const result = await printWithSteps(page, { school: '', classroom: MISSING_STEP_ID });

      await expect(stepField(result, STEP)).toContainText(STEP_REJECTED);
      await expect(result.locator('[school-step-container]')).toBeVisible();
    });

    test('CT-06: etapa da escola inexistente volta com erro em Etapa', async ({ page }) => {
      const result = await printWithSteps(page, { school: MISSING_STEP_ID, classroom: '' });

      await expect(stepField(result, STEP)).toContainText(STEP_REJECTED);
    });

    test('CT-07: etapa da escola da própria turma não é recusada', async ({ page }) => {
      const steps = await listOptions(page, STEP);
      await page.locator(`#s2id_${STEP} a.select2-choice`).click();
      await page.locator('#select2-drop .select2-results li', { hasText: steps[0] }).first().click();

      const reportResponse = page.context().waitForEvent('response', (response) => (
        response.request().method() === 'POST' && response.url().includes('/relatorios/registro-de-avaliacoes')
      ));
      await page.locator('#send-form').click();
      const response = await reportResponse;
      const body = response.headers()['content-type'].includes('pdf') ? '' : await response.text();

      // Com notas no período sai o PDF; sem notas, o formulário volta com o aviso de sempre
      expect(response.status()).toBe(200);
      expect(body).not.toContain(STEP_REJECTED);
      if (body) expect(body).toContain(NO_RESULTS);
    });
  });
});

// Oráculo: o PDF que o relatório entrega. O POST do formulário redireciona para o arquivo
// gerado, e o teste descomprime o PDF e lê o texto impresso, que traz a turma, a disciplina e a
// etapa enviadas no formulário e cada nota com as casas decimais da configuração de avaliação.
// O relatório que estoura responde com a página de exceção, e aí não há PDF para ler.
test.describe('CT-08: o registro de avaliações entrega o PDF da turma do formulário', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/relatorios/registro-de-avaliacoes');
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
  });

  test('a etapa com nota lançada gera o PDF com as notas na precisão da configuração', async ({
    page,
    context
  }) => {
    test.setTimeout(REPORT_TIMEOUT + 60000);

    const classroom = (await chosen(page, CLASSROOM).textContent()).trim();
    const discipline = (await chosen(page, DISCIPLINE).textContent()).trim();
    const steps = await listOptions(page, STEP);

    // A etapa sem nota lançada devolve o formulário com o erro de validação; o relatório só
    // sai na etapa que tem nota, e a base de demonstração não garante qual é.
    let download = null;
    let step = null;

    for (const candidate of steps) {
      await selectOption(page, STEP, candidate);
      const attempt = await submitReport(page, context);

      if (attempt.download) {
        download = attempt.download;
        step = candidate;
        break;
      }

      expect(attempt.validationError, `etapa ${candidate}`).toBeTruthy();
    }

    // A base precisa da turma do formulário com nota em alguma etapa: sem ela o oráculo deste
    // exemplo não existe, e o requisito declarado no roteiro tem que falhar alto aqui.
    expect(step, 'a turma do formulário não tem nota lançada em nenhuma etapa').not.toBeNull();

    expect(await download.failure()).toBeNull();

    const body = fs.readFileSync(await download.path());
    expect(body.subarray(0, 5).toString()).toBe('%PDF-');

    const text = reportText(body);
    expect(text).toContain(classroom);
    expect(text).toContain(discipline);
    expect(text).toContain(step);
    expect(text).toMatch(/\d,\d{2}/);
  });
});
