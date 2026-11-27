const { test, expect } = require('@playwright/test');

// Oráculo: a resposta de GET /notas-de-transferencia/notas-atuais.json capturada pela própria
// página e as linhas de "Notas de aluno na turma atual" (#current-notes-rows). O endpoint cria a
// nota do dia de cada avaliação da etapa, e a validação da janela de lançamento pode reprovar
// essa criação: a tela tem de mostrar a mensagem da validação, e não a página de erro.
//
// O perfil da sessão do E2E é administrador, e a janela de lançamento é liberada para ele
// (PostingDateChecker -> User#can_change?). Por isso o caminho da mensagem não tem como ser
// reproduzido aqui e o CT-07 fica marcado como fixme; o CT-06 cobre o que a tela faz com a etapa
// de janela encerrada nesse perfil, que é carregar as notas sem alerta de erro.

const NOVO = '/notas-de-transferencia/novo';
const FORMULARIO = 'form.smart-form';
const LINHAS = '#current-notes-rows tr';
const ALERTA_EXISTENTE = '#transfer_note_already_exists_alert';
const MENSAGENS = '#flash-messages';
const NOTAS_ATUAIS = '/notas-de-transferencia/notas-atuais.json';
const ERRO_GENERICO = 'Ocorreu um erro ao buscar as notas do aluno na turma atual.';
const FORA_DA_JANELA = 'Não é possível alterar registros fora das datas de lançamento da etapa';

// O select2 reusa um único drop para todos os campos: fechar e reabrir a cada tentativa garante que
// a lista aberta seja a do campo que o teste está escolhendo, já com os itens carregados por AJAX.
async function escolher(page, id, opcao) {
  await expect(async () => {
    await page.keyboard.press('Escape');
    await page.locator(`#s2id_${id} a.select2-choice`).click();
    await expect(opcao).toBeVisible({ timeout: 2000 });
  }).toPass({ timeout: 20000 });

  await opcao.click();
}

function dataBrasileira(texto) {
  const [dia, mes, ano] = texto.split('/').map(Number);

  return new Date(ano, mes - 1, dia);
}

// As etapas se distinguem pelo intervalo no rótulo ("2º Trimestre (06/02/2026 a 30/06/2026)").
// A janela de lançamento encerrada é a etapa mais recente cuja data de término já passou.
async function etapaComJanelaEncerrada(page) {
  await page.keyboard.press('Escape');
  await page.locator('#s2id_transfer_note_step_id a.select2-choice').click();

  const opcoes = page.locator('#select2-drop .select2-results li');
  await expect(opcoes.first()).toBeVisible({ timeout: 5000 });

  const rotulos = await opcoes.allTextContents();
  const hoje = new Date();
  const encerradas = rotulos
    .map((rotulo, indice) => ({ rotulo: rotulo.trim(), indice }))
    .filter(({ rotulo }) => {
      const datas = rotulo.match(/\d{2}\/\d{2}\/\d{4}/g) || [];

      return datas.length === 2 && dataBrasileira(datas[1]) < hoje;
    });

  expect(
    encerradas,
    `nenhuma etapa com a janela de lançamento encerrada na lista: ${rotulos.join(' | ')}`
  ).not.toHaveLength(0);

  const etapa = encerradas[encerradas.length - 1];
  const datas = etapa.rotulo.match(/\d{2}\/\d{2}\/\d{4}/g);

  await opcoes.nth(etapa.indice).click();
  await expect(page.locator('#s2id_transfer_note_step_id .select2-chosen')).toHaveText(
    etapa.rotulo
  );

  return { rotulo: etapa.rotulo, data: datas[1] };
}

// O campo de data tem máscara e datepicker: digitar pelo teclado é o que aplica o formato que a tela
// aceita. O Escape vem antes da digitação porque o clique abre o calendário, que devolve o valor
// anterior quando fecha com o campo preenchido; o Tab tira o foco sem reabrir o calendário.
async function preencherData(page, data) {
  const campo = page.locator('#transfer_note_recorded_at');

  await campo.click();
  await page.keyboard.press('Escape');
  await campo.press('ControlOrMeta+a');
  await campo.pressSequentially(data);
  await expect(campo).toHaveValue(data, { timeout: 5000 });
  await page.keyboard.press('Tab');
}

// A opção em branco do aluno não tem texto; as demais trazem o nome.
function primeiroAluno(page) {
  return page.locator('#select2-drop .select2-results li', { hasText: /[A-Za-zÀ-ÿ]/ }).first();
}

// Abre o formulário já com a etapa de janela encerrada, a data de término dela e a lista de alunos
// carregada. Devolve a etapa usada e o aluno escolhido.
async function abrirFormularioComEtapaEncerrada(page) {
  await page.goto(NOVO);
  await expect(page.locator(FORMULARIO)).toBeVisible({ timeout: 15000 });

  const etapa = await etapaComJanelaEncerrada(page);

  const listaDeAlunos = page.waitForResponse(
    (resposta) =>
      resposta.request().method() === 'GET' && new URL(resposta.url()).pathname === '/alunos'
  );

  await preencherData(page, etapa.data);
  await listaDeAlunos;

  return etapa;
}

async function escolherAluno(page) {
  await escolher(page, 'transfer_note_student_id', primeiroAluno(page));

  const aluno = await page.evaluate(() => ({
    id: document.querySelector('#transfer_note_student_id').value,
    nome: jQuery('#s2id_transfer_note_student_id .select2-chosen').text().trim()
  }));

  expect(aluno.id, `nenhum aluno selecionado em "${aluno.nome}"`).not.toBe('');

  return aluno;
}

function respostaDasNotasAtuais(page) {
  return page.waitForResponse(
    (resposta) =>
      resposta.request().method() === 'GET' &&
      new URL(resposta.url()).pathname === NOTAS_ATUAIS
  );
}

test.describe('Nota de transferência: etapa fora da janela de lançamento', () => {
  test('CT-06: a tela carrega as notas da etapa com a janela de lançamento encerrada', async ({
    page
  }) => {
    const etapa = await abrirFormularioComEtapaEncerrada(page);

    const respostaNotas = respostaDasNotasAtuais(page);
    const aluno = await escolherAluno(page);
    const resposta = await respostaNotas;

    expect(
      resposta.status(),
      `notas-atuais respondeu ${resposta.status()} para a etapa "${etapa.rotulo}" e o aluno ${aluno.nome}`
    ).toBe(200);

    const notas = (await resposta.json()).transfer_notes;

    expect(
      notas.length,
      `a etapa "${etapa.rotulo}" não tem avaliação lançada para ${aluno.nome}: sem elas a tabela fica vazia`
    ).toBeGreaterThan(0);

    await expect(page.locator(LINHAS)).toHaveCount(notas.length);

    for (const [indice, nota] of notas.entries()) {
      await expect(page.locator(LINHAS).nth(indice).locator('td').first()).toHaveText(
        nota.avaliation.description_to_teacher
      );
    }

    await expect(page.locator(ALERTA_EXISTENTE)).toBeHidden();
    await expect(page.locator(MENSAGENS)).not.toContainText(ERRO_GENERICO);
    await expect(page.locator(MENSAGENS)).not.toContainText(FORA_DA_JANELA);
  });

  // O caminho da mensagem depende de a criação da nota do dia reprovar, o que exige um perfil sem a
  // permissão de lançar fora da janela e uma avaliação da etapa sem nota do dia. A sessão gravada em
  // spec/e2e/.auth/user.json é de administrador, que contorna a janela: o teste fica como fixme até
  // existir uma sessão de professor para este cenário.
  test.fixme(
    'CT-07: a tela mostra a mensagem da validação quando a nota do dia não pode ser criada',
    async ({ page }) => {
      await abrirFormularioComEtapaEncerrada(page);

      const respostaNotas = respostaDasNotasAtuais(page);
      await escolherAluno(page);
      const resposta = await respostaNotas;

      expect(resposta.status()).toBe(422);
      expect((await resposta.json()).error).toBe(FORA_DA_JANELA);
      await expect(page.locator(MENSAGENS)).toContainText(FORA_DA_JANELA);
      await expect(page.locator(MENSAGENS)).not.toContainText(ERRO_GENERICO);
    }
  );
});
