const { test, expect } = require('@playwright/test');

// Oráculo: as linhas de "Notas de aluno na turma atual" (#current-notes-rows) e o corpo que o
// formulário enviaria - um input oculto de daily_note_id por linha. Cada avaliação da etapa tem de
// aparecer uma vez só, e o envio tem de levar um daily_note_id por avaliação.
//
// A tela busca as notas do aluno a cada troca de etapa, disciplina, data e aluno, e cada busca passa
// por duas requisições encadeadas: a verificação de nota de transferência já existente e a das notas
// da turma atual. Duas buscas sobrepostas são o caso da rede lenta: a tabela é limpa pela busca mais
// nova e a resposta da mais antiga chega depois. Sem guarda de sequência ela acrescenta as linhas de
// novo, a tela repete cada avaliação e o envio leva o mesmo par (daily_note_id, student_id) duas
// vezes, que o índice único de daily_note_students recusa na gravação.
//
// O retorno da busca mais antiga é segurado pela própria página e executado depois da busca mais
// nova, que é a ordem que a rede lenta produz.

const NOVO = '/notas-de-transferencia/novo';
const FORMULARIO = 'form.smart-form';
const LINHAS = '#current-notes-rows tr';
const ALERTA_EXISTENTE = '#transfer_note_already_exists_alert';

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

// As etapas se distinguem pelo intervalo no rótulo ("3º Trimestre (01/07/2026 a 30/12/2026)"); a
// opção em branco não tem data.
function ultimaEtapa(page) {
  return page
    .locator('#select2-drop .select2-results li', { hasText: /\d{2}\/\d{2}\/\d{4}/ })
    .last();
}

// A opção em branco do aluno não tem texto; as demais trazem o nome.
function primeiroAluno(page) {
  return page.locator('#select2-drop .select2-results li', { hasText: /[A-Za-zÀ-ÿ]/ }).first();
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

async function parametrosDaTela(page) {
  return page.evaluate(() => ({
    classroom_id: document.querySelector('#transfer_note_classroom_id').value,
    discipline_id: document.querySelector('#transfer_note_discipline_id').value,
    step_id: document.querySelector('#transfer_note_step_id').value
  }));
}

// Consulta o mesmo endpoint que a tela consome, para que a expectativa venha do servidor e não das
// linhas que o JavaScript acabou de montar.
async function avaliacoesNoServidor(page, parametros) {
  return page.evaluate(async (consulta) => {
    const query = new URLSearchParams({ ...consulta, format: 'json' });
    const resposta = await fetch(`/notas-de-transferencia/notas-atuais?${query.toString()}`);

    if (!resposta.ok) {
      throw new Error(`notas-atuais respondeu ${resposta.status} para ${query.toString()}`);
    }

    const dados = await resposta.json();

    return dados.transfer_notes.map((nota) => ({
      id: String(nota.daily_note_id),
      avaliacao: nota.avaliation.description_to_teacher
    }));
  }, parametros);
}

async function alunoJaTemNota(page, parametros) {
  return page.evaluate(async (consulta) => {
    const query = new URLSearchParams({ ...consulta, format: 'json' });
    const resposta = await fetch(
      `/notas-de-transferencia/existing_transfer_note?${query.toString()}`
    );

    return (await resposta.json()).exists;
  }, parametros);
}

async function identificadoresDoEnvio(page) {
  return page.evaluate(() => {
    const formulario = document.querySelector('form.smart-form');

    return Array.from(new FormData(formulario))
      .filter(([campo]) => /daily_note_students_attributes\]\[\d+\]\[daily_note_id\]$/.test(campo))
      .map(([, valor]) => valor);
  });
}

// A data usada é o fim da etapa: o servidor devolve todas as avaliações dela até essa data, e é dia
// com aluno matriculado na turma. A lista de alunos da tela é a mesma consulta do servidor, e é ela
// que diz se a base do run tem com o que rodar o cenário.
async function abrirFormulario(page) {
  await page.goto(NOVO);
  await expect(page.locator(FORMULARIO)).toBeVisible({ timeout: 15000 });

  await escolher(page, 'transfer_note_step_id', ultimaEtapa(page));

  const parametros = await parametrosDaTela(page);
  const faixa = await page.evaluate(() =>
    jQuery('#s2id_transfer_note_step_id .select2-chosen').text()
  );
  const datas = faixa.match(/\d{2}\/\d{2}\/\d{4}/g) || [];

  expect(datas, `faixa de datas fora do formato esperado em "${faixa}"`).toHaveLength(2);

  const data = datas[1];
  const listaDeAlunos = page.waitForResponse(
    (resposta) =>
      resposta.request().method() === 'GET' && new URL(resposta.url()).pathname === '/alunos'
  );

  await preencherData(page, data);

  const alunos = (await (await listaDeAlunos).json()).students.filter(
    (aluno) => !aluno.exempted_from_discipline
  );

  test.skip(alunos.length === 0, `a turma não tem aluno em ${data}, na etapa "${faixa}"`);

  return { parametros, data };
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

// As avaliações que a etapa tem para o aluno, conferidas no servidor. A tabela da tela tem de
// mostrar exatamente essas.
async function notasEsperadas(page, { parametros, aluno, data }) {
  const parametrosDoAluno = { ...parametros, student_id: aluno.id, recorded_at: data };

  expect(
    await alunoJaTemNota(page, parametrosDoAluno),
    `o aluno ${aluno.nome} já tem nota de transferência nesta etapa: a tela mostra o aviso e não carrega as notas`
  ).toBe(false);

  const avaliacoes = await avaliacoesNoServidor(page, parametrosDoAluno);

  test.skip(
    avaliacoes.length === 0,
    `a etapa não tem avaliação lançada para ${aluno.nome}: sem elas a tabela de notas da turma atual fica vazia`
  );

  return avaliacoes;
}

// Segura o retorno da próxima busca das notas dentro da página. A resposta chega, mas o callback só
// roda quando o teste o liberar, depois da busca seguinte.
async function segurarProximaBusca(page) {
  await page.evaluate(() => {
    const original = jQuery.ajax;

    jQuery.ajax = function (options) {
      if (/notas-atuais/.test(options.url || '') && !window.__buscaAntiga) {
        const sucesso = options.success;

        window.__buscaAntiga = { respostaRecebida: false };
        options.success = function () {
          const argumentos = arguments;
          const contexto = this;

          window.__buscaAntiga.respostaRecebida = true;
          window.__buscaAntiga.liberar = function () {
            window.__buscaAntiga.liberada = true;
            sucesso.apply(contexto, argumentos);
          };
        };
      }

      return original.apply(this, arguments);
    };
  });
}

async function esperarRespostaDaBuscaAntiga(page) {
  await expect
    .poll(
      () =>
        page.evaluate(() => Boolean(window.__buscaAntiga && window.__buscaAntiga.respostaRecebida)),
      { timeout: 20000 }
    )
    .toBe(true);
}

test.describe('Notas de transferência: buscas de notas sobrepostas', () => {
  test('CT-01: a tabela da turma atual mostra cada avaliação da etapa uma vez', async ({ page }) => {
    const { parametros, data } = await abrirFormulario(page);
    const aluno = await escolherAluno(page);
    const esperadas = await notasEsperadas(page, { parametros, aluno, data });

    await expect(page.locator(LINHAS)).toHaveCount(esperadas.length);
    await expect(page.locator(ALERTA_EXISTENTE)).toBeHidden();
    expect(await identificadoresDoEnvio(page), 'o envio leva avaliação repetida').toEqual(
      esperadas.map((avaliacao) => avaliacao.id)
    );
  });

  test('CT-02: a resposta de uma busca já substituída não repete as avaliações na tabela', async ({
    page
  }) => {
    const { parametros, data } = await abrirFormulario(page);

    // A retenção entra antes da escolha do aluno: a primeira busca das notas da turma atual a partir
    // daqui é a que vai chegar fora de hora.
    await segurarProximaBusca(page);

    const aluno = await escolherAluno(page);

    await esperarRespostaDaBuscaAntiga(page);

    const esperadas = await notasEsperadas(page, { parametros, aluno, data });
    const ids = esperadas.map((avaliacao) => avaliacao.id);

    // A busca nova é disparada por código, como a própria tela faz ao carregar a etapa e a
    // disciplina: o select2 não dispara change ao reescolher o aluno já selecionado.
    await page.evaluate(() => jQuery('#transfer_note_student_id').trigger('change'));

    await expect(page.locator(LINHAS)).toHaveCount(esperadas.length);

    await page.evaluate(() => window.__buscaAntiga.liberar());

    await expect(page.locator(LINHAS)).toHaveCount(esperadas.length);
    expect(await identificadoresDoEnvio(page), 'o envio leva avaliação repetida').toEqual(ids);
  });
});
