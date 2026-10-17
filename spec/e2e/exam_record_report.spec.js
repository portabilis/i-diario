const fs = require('node:fs');
const zlib = require('node:zlib');
const { test, expect } = require('@playwright/test');

// O usuário do .env.e2e precisa ter no perfil um professor vinculado a mais de uma
// turma na escola do perfil; sem isso a troca de turma não tem o que exercitar.
const CLASSROOM = 'exam_record_report_form_classroom_id';
const DISCIPLINE = 'exam_record_report_form_discipline_id';
const STEP = 'exam_record_report_form_school_calendar_step_id';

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

async function selectClassroom(page, description) {
  const disciplinesLoaded = page.waitForResponse((response) => response.url().includes('disciplin'));
  await page.locator(`#s2id_${CLASSROOM} a.select2-choice`).click();
  await page.locator('#select2-drop .select2-results li', { hasText: description }).first().click();
  await disciplinesLoaded;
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

  test('a troca de turma mantém as disciplinas restritas ao professor do perfil', async ({ page }) => {
    const initialClassroom = (await chosen(page, CLASSROOM).textContent()).trim();
    const initialDisciplines = await listOptions(page, DISCIPLINE);
    const otherClassrooms = (await listOptions(page, CLASSROOM)).filter((name) => name !== initialClassroom);

    test.skip(otherClassrooms.length === 0, 'o professor do perfil tem uma turma só nesta escola');

    await selectClassroom(page, otherClassrooms[0]);
    await selectClassroom(page, initialClassroom);

    expect(await listOptions(page, DISCIPLINE)).toEqual(initialDisciplines);
  });

  test('a troca de turma só pré-seleciona a disciplina quando há uma única opção', async ({ page }) => {
    const initialClassroom = (await chosen(page, CLASSROOM).textContent()).trim();
    const otherClassrooms = (await listOptions(page, CLASSROOM)).filter((name) => name !== initialClassroom);

    test.skip(otherClassrooms.length === 0, 'o professor do perfil tem uma turma só nesta escola');

    await selectClassroom(page, otherClassrooms[0]);
    const disciplines = await listOptions(page, DISCIPLINE);
    const expected = disciplines.length === 1 ? disciplines[0] : '';

    await expect(chosen(page, DISCIPLINE)).toHaveText(expected);
  });

  test('a troca de turma deixa a etapa em branco', async ({ page }) => {
    const initialClassroom = (await chosen(page, CLASSROOM).textContent()).trim();
    const otherClassrooms = (await listOptions(page, CLASSROOM)).filter((name) => name !== initialClassroom);

    test.skip(otherClassrooms.length === 0, 'o professor do perfil tem uma turma só nesta escola');

    await selectClassroom(page, otherClassrooms[0]);

    await expect(chosen(page, STEP)).toHaveText('');
    expect((await listOptions(page, STEP)).length).toBeGreaterThan(0);
  });
});

// Oráculo: o PDF que o relatório entrega. O POST do formulário redireciona para o arquivo
// gerado, e o teste descomprime o PDF e lê o texto impresso, que traz a turma, a disciplina e a
// etapa enviadas no formulário e cada nota com as casas decimais da configuração de avaliação.
// O relatório que estoura responde com a página de exceção, e aí não há PDF para ler.
test.describe('CT-01: o registro de avaliações entrega o PDF da turma do formulário', () => {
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
