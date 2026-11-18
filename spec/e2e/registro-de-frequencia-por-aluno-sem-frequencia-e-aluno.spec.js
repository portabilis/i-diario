const { test, expect } = require('@playwright/test');

// Oráculo: o aviso que a aba do envio mostra depois do Imprimir, comparado com o recorte pedido
// no formulário. O relatório só sai em PDF quando alguma turma do filtro tem, ao mesmo tempo,
// frequência lançada no período e aluno enturmado nele; quando nenhuma turma tem as duas coisas,
// a tela tem de voltar ao formulário com o aviso, e não com a página de exceção.
//
// O recorte que chega a esse caso usa todas as turmas da escola e uma janela de datas do ano
// anterior ao do formulário: a consulta de frequência não filtra por ano letivo, mas a de
// matrículas filtra pelo ano da turma. Assim há frequência lançada no período e nenhum aluno
// enturmado nele. Com uma turma só, a consulta de frequência voltaria vazia e o aviso sairia pelo
// caminho que já existia antes da correção, sem exercitar a correção.

const FORMULARIO = '/relatorios/registro-de-frequencia-por-aluno';
const AVISO = 'Não foram encontradas frequencias nessa turma e nesse periodo';
const TURMA = 'attendance_record_report_by_student_form_classroom_id';
const DATA_INICIAL = 'attendance_record_report_by_student_form_start_at';
const DATA_FINAL = 'attendance_record_report_by_student_form_end_at';
const ANO_LETIVO = 'attendance_record_report_by_student_form_school_calendar_year';

// O relatório é montado antes da resposta, então o teto do envio é maior que o padrão.
const ENVIO_TIMEOUT = 60000;

async function abrirFormulario(page) {
  await page.goto(FORMULARIO);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
}

// A lista de turmas chega por AJAX depois da abertura da tela. Em vez de esperar um tempo fixo,
// abre o drop e tenta até a opção aparecer.
async function escolherTodasAsTurmas(page) {
  const opcoes = page.locator('#select2-drop .select2-results li');

  for (let tentativa = 0; tentativa < 20; tentativa++) {
    if (!(await opcoes.first().isVisible().catch(() => false))) {
      await page.locator(`#s2id_${TURMA} a.select2-choice`).click();
    }

    const opcao = opcoes.filter({ hasText: 'Todas' }).first();

    if (await opcao.isVisible().catch(() => false)) {
      await opcao.click();

      return true;
    }

    await page.waitForTimeout(500);
  }

  await page.keyboard.press('Escape');

  return false;
}

// O campo de data tem máscara: escrever com o teclado é o que aplica o formato que o formulário
// aceita.
async function preencherData(page, id, valor) {
  await page.locator(`#${id}`).click();
  await page.keyboard.press('Control+a');
  await page.keyboard.type(valor);

  await expect(page.locator(`#${id}`)).toHaveValue(valor, { timeout: 5000 });
}

// O botão Imprimir abre a emissão em outra aba (o formulário tem target="_blank"). Quando o
// relatório sai, a aba baixa o PDF; quando nenhuma turma do filtro tem frequência e aluno, a aba
// abre com o formulário e o aviso. O que chegar primeiro decide o que a asserção faz.
async function enviarRelatorio(page, context) {
  const popupPromise = context.waitForEvent('page', { timeout: ENVIO_TIMEOUT });
  await page.locator('#send-form').click();
  const popup = await popupPromise;
  const aviso = popup.locator('.alert.fade.in.alert-danger');

  const download = await Promise.race([
    popup.waitForEvent('download', { timeout: ENVIO_TIMEOUT }),
    page.waitForEvent('download', { timeout: ENVIO_TIMEOUT }),
    aviso.waitFor({ state: 'visible', timeout: ENVIO_TIMEOUT }).then(() => null)
  ]).then((resultado) => resultado || null, () => null);

  return { popup, aviso, download };
}

test.describe('Registro de frequência por aluno: nenhuma turma com frequência e aluno no período', () => {
  test('CT-01: o envio devolve o formulário com o aviso em vez da página de exceção', async ({ page, context }) => {
    test.setTimeout(ENVIO_TIMEOUT + 60000);

    await abrirFormulario(page);

    // O ano letivo do formulário é o do perfil, e a janela de datas usa o ano anterior a ele.
    const anoLetivo = await page.locator(`#${ANO_LETIVO}`).inputValue();
    const anoAnterior = String(Number(anoLetivo) - 1);

    expect(await escolherTodasAsTurmas(page), 'a opção "Todas" não apareceu no campo Turma').toBe(true);
    await expect(page.locator(`#${TURMA}`)).toHaveValue('all', { timeout: 5000 });

    await preencherData(page, DATA_INICIAL, `06/01/${anoAnterior}`);
    await preencherData(page, DATA_FINAL, `31/01/${anoAnterior}`);

    const { popup, aviso, download } = await enviarRelatorio(page, context);

    test.skip(
      download !== null,
      'o recorte devolveu o PDF: alguma turma do filtro tem frequência e aluno no período, e não é o caso do defeito'
    );

    await expect(aviso).toBeVisible({ timeout: ENVIO_TIMEOUT });
    await expect(aviso).toContainText(AVISO);
    await expect(popup).toHaveTitle('Registro de frequência por aluno');
    await expect(popup.locator(`#${DATA_INICIAL}`)).toHaveValue(`06/01/${anoAnterior}`);
  });
});
