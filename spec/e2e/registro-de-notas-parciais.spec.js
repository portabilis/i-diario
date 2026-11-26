const { test, expect } = require('@playwright/test');
const zlib = require('node:zlib');

// O relatório é um PDF montado pelo Prawn: o POST responde com o redirecionamento para o arquivo,
// e o texto da tabela sai em runs hexadecimais dentro de streams comprimidos, então não aparece
// nos bytes crus.
// Oráculo: a resposta do POST, o PDF servido na URL do redirecionamento (magic bytes e orientação
// pela MediaBox) e o texto lido dos streams Flate.
const TELA = '/relatorios/registro-de-notas-parciais';
const TURMA = '6º Ano 1 - M';
const ETAPA = '3º Trimestre';
const TURMA_SEM_ALUNOS = '5º Ano 1 - M';

async function selecionarOpcao(page, id, texto) {
  const opcao = page.locator('#select2-drop .select2-results li', { hasText: texto }).first();

  // As etapas carregam por AJAX depois da turma, e o select2 reusa um único drop:
  // fechar e reabrir a cada tentativa garante que a lista aberta seja a já carregada.
  await expect(async () => {
    await page.keyboard.press('Escape');
    await page.locator(`#s2id_${id} a.select2-choice`).click();
    await expect(opcao).toBeVisible({ timeout: 2000 });
  }).toPass({ timeout: 20000 });

  await opcao.click();
}

// O drop do select2 é único na página e reusado pelo campo que estiver aberto: fechar e reabrir
// garante que a lista devolvida seja a do estado atual do campo. Só entram as opções escolhíveis
// com texto: a opção em branco e o aviso de lista vazia ficam de fora.
async function opcoesDoCampo(page, id) {
  await page.keyboard.press('Escape');
  await page.locator(`#s2id_${id} a.select2-choice`).click();

  const drop = page.locator('#select2-drop .select2-results');
  await expect(drop).toBeVisible({ timeout: 5000 });

  return (await drop.locator('li.select2-result-selectable').allInnerTexts())
    .map((texto) => texto.trim())
    .filter((texto) => texto !== '');
}

async function emitirRelatorio(page) {
  const contexto = page.context();
  const envio = contexto.waitForEvent(
    'response',
    (r) => r.request().method() === 'POST' && r.url().includes('registro-de-notas-parciais')
  );
  // O formulário abre em outra aba: o PDF chega na resposta GET que a nova aba carrega.
  const arquivo = contexto.waitForEvent(
    'response',
    (r) => r.request().method() === 'GET' && r.url().endsWith('.pdf')
  );

  await page.getByRole('button', { name: 'Imprimir' }).click();

  const [resposta, pdf] = await Promise.all([envio, arquivo]);

  return { resposta, url: pdf.url() };
}

// O GET do PDF é feito pelo próprio browser: é ele quem resolve o host do tenant e
// carrega o cookie de sessão. O cliente HTTP do Node trava no `demo.localhost` deste host.
async function baixarPdf(page, url) {
  const base64 = await page.evaluate(async (endereco) => {
    const resposta = await fetch(endereco);
    const bytes = new Uint8Array(await resposta.arrayBuffer());
    let binario = '';
    for (let indice = 0; indice < bytes.length; indice += 1) {
      binario += String.fromCharCode(bytes[indice]);
    }

    return btoa(binario);
  }, url);

  return Buffer.from(base64, 'base64');
}

// O conteúdo dos streams FlateDecode, com cada run hexadecimal decodificado como latin1: é a
// codificação de uma página do Prawn. Os runs são concatenados porque o Prawn quebra a linha na
// fronteira do kerning, e o texto inteiro não cabe num token só.
function textoDoPdf(corpo) {
  const bruto = corpo.toString('latin1');
  const stream = /<<(?:[^<>]|<<(?:[^<>]|<<[^>]*>>)*>>)*>>\s*stream\r?\n/g;
  const trechos = [];
  let casamento;

  while ((casamento = stream.exec(bruto))) {
    const inicio = stream.lastIndex;
    const fim = bruto.indexOf('endstream', inicio);

    if (fim < 0) {
      continue;
    }

    if (casamento[0].includes('FlateDecode')) {
      try {
        trechos.push(zlib.inflateSync(corpo.subarray(inicio, fim)).toString('latin1'));
      } catch (_erro) {
        // stream que não infla: o texto não está nele
      }
    } else {
      // O cabeçalho e a legenda saem num XObject sem compressão; o texto dele fica no stream cru.
      trechos.push(bruto.slice(inicio, fim));
    }

    stream.lastIndex = fim + 9;
  }

  return [...trechos.join('\n').matchAll(/<([0-9A-Fa-f]+)>/g)]
    .map((token) => Buffer.from(token[1], 'hex').toString('latin1'))
    .join('');
}

function paginaEmRetrato(corpo) {
  const caixa = corpo.toString('latin1').match(/\/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]/);

  if (!caixa) {
    throw new Error('MediaBox ausente no PDF do relatório');
  }

  return Number(caixa[1]) < Number(caixa[2]);
}

test.describe('CT-01: emissão do registro de notas parciais', () => {
  test('gera o PDF em retrato com a tabela de notas e a coluna Faltas', async ({ page }) => {
    await page.goto(TELA);
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

    await selecionarOpcao(page, 'partial_score_record_report_form_classroom_id', TURMA);
    await selecionarOpcao(page, 'partial_score_record_report_form_school_calendar_step_id', ETAPA);

    const { resposta, url } = await emitirRelatorio(page);

    expect(resposta.status()).toBe(302);
    expect(url).toMatch(/\.pdf$/);

    const corpo = await baixarPdf(page, url);

    expect(corpo.subarray(0, 5).toString()).toBe('%PDF-');
    expect(paginaEmRetrato(corpo)).toBe(true);

    const texto = textoDoPdf(corpo);

    expect(texto).toContain('Registro de notas parciais');
    expect(texto).toContain('Informações gerais');
    expect(texto).toContain('Faltas');
  });
});

// Oráculo: o campo Aluno (o valor que o POST leva e as opções que o drop oferece depois da troca).
// A busca dos alunos da turma é AJAX, então cada leitura do campo espera a lista convergir.
test.describe('CT-03: a troca de turma recarrega a lista de Aluno', () => {
  test('limpa o aluno escolhido e passa a oferecer os alunos da turma nova', async ({ page }) => {
    await page.goto(TELA);
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

    // Turmas escolhidas explicitamente: o cenário não depende da turma que a sessão do usuário abre.
    // Passar pela turma sem alunos antes garante que a lista lida em seguida é a da turma com notas.
    await selecionarOpcao(page, 'partial_score_record_report_form_classroom_id', TURMA_SEM_ALUNOS);
    await selecionarOpcao(page, 'partial_score_record_report_form_classroom_id', TURMA);

    // O aluno sai da própria lista da turma, e não de um nome fixo: o nome depende da base.
    let aluno;
    await expect(async () => {
      [aluno] = await opcoesDoCampo(page, 'partial_score_record_report_form_students_ids');
      expect(aluno).toBeTruthy();
    }).toPass({ timeout: 20000 });

    await selecionarOpcao(page, 'partial_score_record_report_form_students_ids', aluno);
    await expect(page.locator('#partial_score_record_report_form_students_ids')).toHaveValue(/\d+/);

    await selecionarOpcao(page, 'partial_score_record_report_form_classroom_id', TURMA_SEM_ALUNOS);

    // A turma nova não tem aluno com nota lançada na etapa: o aluno escolhido sai da lista, que
    // fica sem opção nenhuma. O valor vazio é o que o POST manda como "todos os alunos".
    await expect
      .poll(() => opcoesDoCampo(page, 'partial_score_record_report_form_students_ids'), { timeout: 20000 })
      .not.toContain(aluno);
    await expect(page.locator('#partial_score_record_report_form_students_ids')).toHaveValue('');

    await selecionarOpcao(page, 'partial_score_record_report_form_classroom_id', TURMA);

    // De volta à turma com alunos, a lista volta a ser a dela.
    await expect
      .poll(() => opcoesDoCampo(page, 'partial_score_record_report_form_students_ids'), { timeout: 20000 })
      .toContain(aluno);
  });
});

// A base de demonstração não tem turma com avaliações suficientes numa disciplina e etapa para
// passar da capacidade do retrato, então o caminho de paisagem com blocos não é navegável aqui.
// Ele é coberto por spec/reports/partial_score_record_report_spec.rb, com a contagem de colunas
// controlada por stub.
test.describe('CT-02: notas divididas em blocos quando não cabem numa tabela', () => {
  test.fixme('divide as notas em blocos em paisagem e mantém Faltas no último', async ({ page }) => {
    await page.goto(TELA);
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
  });
});
