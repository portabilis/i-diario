const fs = require('node:fs');
const zlib = require('node:zlib');
const { test, expect } = require('@playwright/test');

// Oráculo: o texto do PDF que o relatório entrega e o aviso de validação do formulário, comparados
// com o que a listagem do Diário de observações renderiza para a mesma turma, disciplina e data.
// O relatório e a listagem respondem pela mesma consulta: cada lançamento que a listagem mostra
// tem de sair no PDF do relatório, e o recorte sem lançamento tem de devolver o aviso em vez de
// um PDF vazio. É esse par que a divergência entre a tela e o relatório quebra.
//
// A base de demonstração não tem área de conhecimento com descritores agrupados nem disciplina
// gravada como descritora ou agrupadora, então o caso que a mudança acrescenta (a disciplina da
// área responder pela área inteira) não tem como ser exercitado daqui: a prova dele é
// spec/queries/observation_record_report_query_spec.rb, com registro real de agrupadora e de
// descritora. Os cenários daqui são guarda de não regressão do recorte.

const LISTAGEM = '/diario-de-observacoes';
const RELATORIO = '/relatorios/registro-de-observacoes';
const TABELA = 'table#resources';
const CORPO = '#resources-tbody';
const RESUMO = '#page_entries_info';
const FILTRO_TURMA = '#s2id_filter_by_classroom';
const FILTRO_DISCIPLINA = '#s2id_filter_by_discipline';
const COLUNA_ALUNOS = 1;
const COLUNA_DATA = 4;

const TURMA = 'observation_record_report_form_classroom_id';
const DISCIPLINA = 'observation_record_report_form_discipline_id';
const DATA_INICIAL = 'observation_record_report_form_start_at';
const DATA_FINAL = 'observation_record_report_form_end_at';

// O PDF é renderizado antes da resposta, então o teto do POST é maior que o padrão.
const RELATORIO_TIMEOUT = 120000;

const AVISO_SEM_RESULTADO = 'Nenhum resultado foi encontrado';

// O Prawn grava os streams comprimidos em Flate e o texto em strings hexadecimais de um byte por
// caractere; sem descomprimir e decodificar o conteúdo do relatório não é legível pelo teste.
function reportOperands(buffer) {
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

  return operands.map((operand) => {
    const hex = (operand.match(/<([0-9A-Fa-f]+)>/g) || [])
      .map((value) => Buffer.from(value.slice(1, -1), 'hex').toString('latin1'))
      .join('');
    const literal = (operand.match(/\((?:[^()\\]|\\.)*\)/g) || []).map((value) => value.slice(1, -1)).join('');

    return (hex + literal).trim();
  });
}

function reportText(buffer) {
  return reportOperands(buffer)
    .join(' ')
    .replace(/\s+/g, ' ');
}

// Cada linha do relatório começa pela data do lançamento, numa célula própria: contar as células
// que são exatamente uma data é contar as linhas impressas.
function linhasDoRelatorio(buffer) {
  return reportOperands(buffer).filter((operand) => /^\d{2}\/\d{2}\/\d{4}$/.test(operand)).length;
}

// O botão "Imprimir" abre o relatório em outra aba (o formulário tem target="_blank"). Com
// lançamento no recorte, a aba baixa o PDF; sem lançamento, ela abre com o formulário e o aviso
// de validação. A resposta do POST não serve de oráculo aqui, porque chega antes de o Playwright
// entregar a aba nova.
async function submitReport(page, context) {
  const downloadPromise = page.waitForEvent('download', { timeout: RELATORIO_TIMEOUT }).then((download) => download, () => null);

  const popupPromise = context.waitForEvent('page', { timeout: RELATORIO_TIMEOUT });
  await page.locator('#btn-submit').click();
  const popup = await popupPromise;

  const validationPromise = popup
    .locator('form.smart-form')
    .waitFor({ timeout: RELATORIO_TIMEOUT })
    .then(() => null, () => null);

  const download = await Promise.race([downloadPromise, validationPromise]);
  const validationError = download ? null : await popup.locator('.alert-danger').first().innerText();

  await popup.close().catch(() => {});

  return { download, validationError };
}

async function abrirListagem(page) {
  await page.goto(LISTAGEM);
  await expect(page.locator(TABELA)).toBeVisible({ timeout: 15000 });
}

// O recorte que a tela está mostrando: a turma e a disciplina do filtro, o total do rodapé e uma
// linha por lançamento (aluno e data), que é o que o relatório tem de reproduzir.
async function recorteDaListagem(page) {
  const resumo = (await page.locator(RESUMO).innerText()).replace(/\s+/g, ' ').trim();
  const total = resumo.match(/de ([\d.,]+) no total/);

  expect(total, `total fora do formato esperado em "${resumo}"`).not.toBeNull();

  const linhas = await page.locator(`${CORPO} tr`).evaluateAll(
    (trs, colunas) =>
      trs
        .filter((tr) => tr.cells.length > colunas.data)
        .map((tr) => ({
          alunos: tr.cells[colunas.alunos].innerText.trim(),
          data: tr.cells[colunas.data].innerText.trim()
        })),
    { alunos: COLUNA_ALUNOS, data: COLUNA_DATA }
  );

  return {
    turma: (await page.locator(`${FILTRO_TURMA} .select2-chosen`).innerText()).trim(),
    disciplina: (await page.locator(`${FILTRO_DISCIPLINA} .select2-chosen`).innerText()).trim(),
    total: Number(total[1].replace(/\D/g, '')),
    linhas,
    datas: linhas.map((linha) => linha.data)
  };
}

// O select2 só recebe as opções depois da resposta do servidor, e a lista de disciplinas só é
// recarregada quando a turma muda. Em vez de esperar um tempo fixo, abre o drop e tenta até a
// opção aparecer.
async function escolherNoSelect2(page, id, rotulo) {
  const opcoes = page.locator('#select2-drop .select2-results li');

  for (let tentativa = 0; tentativa < 20; tentativa++) {
    if (!(await opcoes.first().isVisible().catch(() => false))) {
      await page.locator(`#s2id_${id} a.select2-choice`).click();
    }

    const opcao = opcoes.filter({ hasText: rotulo }).first();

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

function paraData(texto) {
  const [dia, mes, ano] = texto.split('/');

  return new Date(Number(ano), Number(mes) - 1, Number(dia));
}

async function abrirFormularioDoRelatorio(page) {
  await page.goto(RELATORIO);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
}

// O ano do fim do período é o ano corrente do perfil, que é o que o formulário já traz preenchido.
async function anoDoFormulario(page) {
  const end = await page.locator(`#${DATA_FINAL}`).inputValue();

  return end.slice(-4);
}

test.describe('Registro de observações: recorte igual ao da listagem', () => {
  test('CT-07: o relatório entrega os lançamentos que a listagem mostra no mesmo recorte', async ({
    page,
    context
  }) => {
    test.setTimeout(RELATORIO_TIMEOUT + 60000);

    await abrirListagem(page);
    const recorte = await recorteDaListagem(page);

    // Sem lançamento na turma do perfil não há PDF para comparar: um recorte vazio é o do CT-08.
    test.skip(
      recorte.total === 0,
      'a turma do perfil não tem lançamento na base de demonstração: sem lançamento não sai PDF para comparar com a listagem'
    );

    const turmasCarregadas = page
      .waitForResponse((resposta) => resposta.url().includes('/turmas/by_unity'), { timeout: 20000 })
      .catch(() => null);

    await abrirFormularioDoRelatorio(page);
    await turmasCarregadas;

    expect(await escolherNoSelect2(page, TURMA, recorte.turma), `turma "${recorte.turma}" fora do formulário`).toBe(true);

    const disciplinasCarregadas = page
      .waitForResponse((resposta) => resposta.url().includes('/reports/observation_record/disciplines'), { timeout: 20000 })
      .catch(() => null);

    expect(
      await escolherNoSelect2(page, DISCIPLINA, recorte.disciplina),
      `disciplina "${recorte.disciplina}" fora do formulário`
    ).toBe(true);
    await disciplinasCarregadas;

    const datas = [...recorte.datas].sort((a, b) => paraData(a) - paraData(b));
    await preencherData(page, DATA_INICIAL, datas[0]);
    await preencherData(page, DATA_FINAL, datas[datas.length - 1]);

    const { download, validationError } = await submitReport(page, context);

    expect(validationError, 'o relatório devolveu o aviso de "nenhum resultado" para um recorte da listagem').toBeNull();
    expect(download, 'o relatório não entregou o PDF do recorte da listagem').not.toBeNull();
    expect(await download.failure()).toBeNull();

    const corpo = fs.readFileSync(await download.path());
    expect(corpo.subarray(0, 5).toString()).toBe('%PDF-');

    const texto = reportText(corpo);
    expect(texto).toContain(recorte.turma);
    expect(texto).toContain(recorte.disciplina);
    recorte.datas.forEach((data) =>
      expect(texto, `lançamento de ${data} da listagem fora do relatório`).toContain(data)
    );

    // O relatório deixa de fora o lançamento que a listagem mostra quando o recorte dele é mais
    // estreito do que o da tela; a linha da tela é uma por lançamento, e o relatório imprime uma
    // por observação do lançamento, então o relatório nunca tem menos linhas que a tela.
    expect(linhasDoRelatorio(corpo), 'o relatório imprimiu menos lançamentos do que a listagem mostra').toBeGreaterThanOrEqual(
      recorte.linhas.length
    );
  });

  test('CT-08: sem lançamento no recorte, o relatório devolve o formulário com o aviso', async ({ page, context }) => {
    test.setTimeout(RELATORIO_TIMEOUT + 60000);

    await abrirListagem(page);
    const recorte = await recorteDaListagem(page);

    // Com lançamento na turma do perfil, o recorte vazio é o do CT-07.
    test.skip(
      recorte.total > 0,
      'a turma do perfil tem lançamento nesta base: o recorte sem lançamento não é desta tela'
    );

    const turmasCarregadas = page
      .waitForResponse((resposta) => resposta.url().includes('/turmas/by_unity'), { timeout: 20000 })
      .catch(() => null);

    await abrirFormularioDoRelatorio(page);
    await turmasCarregadas;

    expect(await escolherNoSelect2(page, TURMA, recorte.turma), `turma "${recorte.turma}" fora do formulário`).toBe(true);
    await expect(page.locator(`#${DATA_FINAL}`)).toHaveValue(/\d{2}\/\d{2}\/\d{4}/, { timeout: 5000 });

    const ano = await anoDoFormulario(page);
    const disciplinasCarregadas = page
      .waitForResponse((resposta) => resposta.url().includes('/reports/observation_record/disciplines'), { timeout: 20000 })
      .catch(() => null);

    expect(
      await escolherNoSelect2(page, DISCIPLINA, recorte.disciplina),
      `disciplina "${recorte.disciplina}" fora do formulário`
    ).toBe(true);
    await disciplinasCarregadas;

    await preencherData(page, DATA_INICIAL, `01/01/${ano}`);

    const { download, validationError } = await submitReport(page, context);

    expect(download, 'o relatório gerou PDF para um recorte que a listagem mostra vazio').toBeNull();
    expect(validationError).toContain(AVISO_SEM_RESULTADO);
  });
});
