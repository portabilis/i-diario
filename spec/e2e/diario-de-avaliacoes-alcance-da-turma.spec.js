const { test, expect } = require('@playwright/test');

// Oráculo: o cabeçalho do diário na tela de edição (o que ficou gravado no registro) e a
// resposta do endpoint de notas antigas (status e corpo). O formulário de edição não tem campo
// de avaliação: quando o corpo da requisição traz `daily_note[avaliation_id]`, a nota e as notas
// dos alunos mudam de avaliação antes da correção e ficam onde estavam depois dela. As notas
// antigas de um aluno de outra turma saem como lista JSON antes da correção e como
// redirecionamento para a tela inicial depois dela.

const DIARIO = '/diario-de-avaliacoes';
const NOVO_DIARIO = '/diario-de-avaliacoes/novo';
const NOTAS_ANTIGAS = '/alunos-do-diario-de-notas/old_notes.json';
const ETAPAS = '/daily_notes/fetch_steps.json';

// Aluno da base de demonstração enturmado em outra turma da mesma rede e sem enturmação na
// turma do perfil: é ele que o pedido de notas antigas tenta ler de fora da turma.
const ALUNO_DE_OUTRA_TURMA = '50';
const STATUS_COMPLETO = 'Completo';

const tabelaDoCabecalho = (page) => page.locator('.widget-body > table').first();
const avaliacaoDoDiario = (page) => tabelaDoCabecalho(page).locator('tbody tr td').nth(3);
const formularioDoDiario = (page) => page.locator('form.smart-form').first();
const alunosDoDiario = (page) => page.locator('#students input[name$="[student_id]"]');

// A lista de diários traz um "Editar" por linha; a descrição da avaliação e o status ficam nas
// células da tabela. Os ids saem dos próprios links, então nada aqui depende de id fixo.
async function diariosDaLista(page) {
  await page.goto(DIARIO);
  const linhas = page.locator('#resources-tbody tr');
  await expect(linhas.first()).toBeVisible();

  const total = await linhas.count();
  const diarios = [];

  for (let indice = 0; indice < total; indice += 1) {
    const linha = linhas.nth(indice);
    const edicao = await linha.locator('a.btn-success').getAttribute('href');
    const celulas = linha.locator('td');

    diarios.push({
      edicao,
      avaliacao: (await celulas.nth(3).innerText()).trim(),
      status: (await celulas.nth(5).innerText()).trim(),
    });
  }

  return diarios;
}

async function abrirEdicao(page, diario) {
  await page.goto(diario.edicao);
  await expect(formularioDoDiario(page)).toBeVisible();
  await expect(avaliacaoDoDiario(page)).toContainText(diario.avaliacao);
}

// A avaliação de outro diário sai do campo escondido do modal de dispensa, que é o único lugar
// da tela de edição com o id da avaliação.
async function avaliacaoDoDiarioEdicao(page, diario) {
  await page.goto(diario.edicao);
  return page.locator('#exemption_avaliation_id').inputValue();
}

// A etapa vem do endpoint que o filtro da tela consome; o pedido é feito de dentro da página
// para herdar a sessão do navegador.
async function parametrosDaTurma(page) {
  await page.goto(NOVO_DIARIO);

  const classroomId = await page.locator('#daily_note_classroom_id').inputValue();
  const disciplineId = await page.locator('#daily_note_discipline_id').inputValue();

  const etapas = await page.evaluate(
    (url) => fetch(url).then((resposta) => resposta.json()),
    `${ETAPAS}?classroom_id=${classroomId}`
  );
  const etapa = etapas.find((item) => item.id !== 'empty');

  return {
    classroom_id: classroomId,
    discipline_id: disciplineId,
    step_id: etapa.id.split(':')[0],
  };
}

// O pedido sai de dentro da página porque é ela que carrega o cookie da sessão. O `fetch` segue
// o redirecionamento: a recusa chega como resposta que terminou na raiz do app.
async function pedirNotasAntigas(page, parametros, studentId) {
  const query = new URLSearchParams({ ...parametros, student_id: studentId });

  return page.evaluate(async (url) => {
    const resposta = await fetch(url);

    return {
      status: resposta.status,
      redirected: resposta.redirected,
      url: resposta.url,
      contentType: resposta.headers.get('content-type'),
      body: await resposta.text(),
    };
  }, `${NOTAS_ANTIGAS}?${query}`);
}

test.describe('CT-01: a edição da nota ignora a avaliação enviada no formulário', () => {
  test('o diário continua na avaliação dele depois do POST com outra avaliação', async ({ page }) => {
    const diarios = await diariosDaLista(page);
    const diarioCompleto = diarios.find((diario) => diario.status === STATUS_COMPLETO);

    test.skip(!diarioCompleto, `a base não tem diário "${STATUS_COMPLETO}" na turma e disciplina do perfil`);

    // A outra avaliação precisa ter descrição que não seja trecho da do diário editado, senão a
    // asserção de "não é a outra" não distingue as duas.
    const outroDiario = diarios.find(
      (diario) =>
        diario.avaliacao !== diarioCompleto.avaliacao &&
        !diario.avaliacao.includes(diarioCompleto.avaliacao) &&
        !diarioCompleto.avaliacao.includes(diario.avaliacao)
    );

    test.skip(!outroDiario, 'a base não tem outro diário com avaliação distinta na turma e disciplina do perfil');

    const avaliacaoAlheia = await avaliacaoDoDiarioEdicao(page, outroDiario);
    const avaliacaoDoDiarioEditado = await avaliacaoDoDiarioEdicao(page, diarioCompleto);
    expect(avaliacaoAlheia).not.toBe(avaliacaoDoDiarioEditado);

    await abrirEdicao(page, diarioCompleto);

    const alunosAntes = await alunosDoDiario(page).evaluateAll((inputs) => inputs.map((input) => input.value));

    await Promise.all([
      page.waitForNavigation(),
      page.evaluate((avaliationId) => {
        const formulario = document.querySelector('form.smart-form');
        const campo = document.createElement('input');
        campo.type = 'hidden';
        campo.name = 'daily_note[avaliation_id]';
        campo.value = avaliationId;
        formulario.appendChild(campo);
        formulario.submit();
      }, avaliacaoAlheia)
    ]);

    // O caminho legítimo do salvamento continua: a resposta é a lista de diários.
    await expect(page).toHaveURL(new RegExp(`${DIARIO}/?$`));

    await page.goto(diarioCompleto.edicao);
    await expect(formularioDoDiario(page)).toBeVisible();
    await expect(avaliacaoDoDiario(page)).toContainText(diarioCompleto.avaliacao);
    await expect(avaliacaoDoDiario(page)).not.toContainText(outroDiario.avaliacao);
    expect(await alunosDoDiario(page).evaluateAll((inputs) => inputs.map((input) => input.value))).toEqual(alunosAntes);
  });
});

test.describe('CT-02: as notas antigas de aluno de outra turma não são servidas', () => {
  test('o pedido de fora da turma é redirecionado para a tela inicial', async ({ page }) => {
    const parametros = await parametrosDaTurma(page);
    const diarios = await diariosDaLista(page);

    // A lista de alunos do diário é a enturmação na turma do perfil: se o aluno usado aqui
    // aparecer nela, ele deixou de ser um aluno de fora e o cenário mediria outra coisa.
    const diarioComAlunos = diarios.find((diario) => diario.status === STATUS_COMPLETO) || diarios[0];
    await page.goto(diarioComAlunos.edicao);
    const alunosDaTurma = await alunosDoDiario(page).evaluateAll((inputs) => inputs.map((input) => input.value));

    test.skip(
      alunosDaTurma.includes(ALUNO_DE_OUTRA_TURMA),
      'a base enturmou o aluno usado como aluno de fora na turma do perfil'
    );

    const resposta = await pedirNotasAntigas(page, parametros, ALUNO_DE_OUTRA_TURMA);

    expect(resposta.redirected).toBe(true);
    expect(new URL(resposta.url).pathname).toBe('/');
    expect(resposta.contentType).toContain('text/html');
  });
});

test.describe('CT-03: o aluno da turma continua recebendo as notas antigas', () => {
  test('o pedido do aluno do diário devolve a lista de notas antigas', async ({ page }) => {
    const parametros = await parametrosDaTurma(page);
    const diarios = await diariosDaLista(page);
    const diarioComAlunos = diarios.find((diario) => diario.status === STATUS_COMPLETO) || diarios[0];

    await page.goto(diarioComAlunos.edicao);
    const alunoDaTurma = await alunosDoDiario(page).first().inputValue();

    test.skip(!alunoDaTurma, 'a base não tem aluno na lista do diário');

    const resposta = await pedirNotasAntigas(page, parametros, alunoDaTurma);

    expect(resposta.status).toBe(200);
    expect(resposta.redirected).toBe(false);
    expect(resposta.contentType).toContain('application/json');
    expect(Array.isArray(JSON.parse(resposta.body).old_notes)).toBe(true);
  });
});

// CT-04: a recusa do professor fora do alcance da turma não é verificável por esta suíte: a única
// sessão do ambiente é a do usuário administrador, que passa pela checagem antes de qualquer
// consulta, e trocar o perfil pela tela é escrita na base de demonstração. O cenário fica coberto
// pelos specs de controller do card e está declarado no roteiro de docs/e2e.
