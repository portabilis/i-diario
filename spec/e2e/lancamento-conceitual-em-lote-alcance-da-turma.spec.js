const { test, expect } = require('@playwright/test');
const { TEACHER_STATE, TEACHER_EMAIL, TEACHER_SKIP_MESSAGE } = require('./support/teacher');

// Oráculo: o destino da resposta e o flash que a listagem devolve depois de cada envio. As três
// ações que gravam e apagam no lote recebem a turma e, em duas delas, a disciplina pelo pedido, e o
// Pundit do projeto autoriza a feature da tela, não o registro. O envio de uma turma fora do alcance
// do usuário termina na tela inicial com a mensagem do vínculo, e o lançamento legítimo volta para a
// listagem com a mensagem de sucesso.
//
// A sessão é a do professor do E2E, semeada pelo `rake e2e:seed`: o vínculo dele com a turma libera
// lançamento de faltas por componente, e o alcance das ações é o das turmas do vínculo. O roteiro em
// `docs/e2e/lancamento-conceitual-em-lote-alcance-da-turma-roteiro.md` registra a conferência e o
// que fica coberto só pelos specs de controller.

test.skip(!TEACHER_EMAIL, TEACHER_SKIP_MESSAGE);
test.use({ storageState: TEACHER_STATE });

const LISTAGEM = '/diario-de-avaliacoes-conceituais-em-lote';
const LINHA = '#resources-tbody tr';
// O tooltip do Bootstrap move o `title` para `data-original-title` depois do load, então a classe é o
// seletor estável do botão de cada ação.
const EDITAR = 'a.btn-success';
const EXCLUIR = 'a.btn-danger';
const FORMULARIO = 'form.smart-form.conceptual_exam';
const TABELA_DE_VALORES = '#conceptual_exam_values_table';
const SALVAR = `${FORMULARIO} input[type="submit"]`;
const AVISO = '#flash-messages .alert';
const SUCESSO_GRAVACAO = 'Avaliações conceituais foram criadas ou atualizadas com sucesso!';
const SEM_PERMISSAO = 'Você não possui permissão para realizar esta ação.';
const NOVO = '/diario-de-avaliacoes-conceituais-em-lote/novo';
const CAMPO_DE_TURMA = '#conceptual_exam_classroom_id';
const SEM_VINCULO = 'Você não tem mais vínculo com esta turma.';

// A listagem só abre com o vínculo de professor que o `require_specific_teacher` procura, e o seed
// dá esse vínculo ao professor do E2E.
async function abrirListagemEmLote(page) {
  await page.goto(LISTAGEM);

  expect(new URL(page.url()).pathname, 'o perfil do professor do E2E abre o lançamento em lote').toBe(LISTAGEM);

  await expect(page).toHaveTitle('Diário de avaliações conceituais em lote');
  await expect(page.locator(LINHA).first()).toBeVisible();
}

// O "Editar" da linha é um link com `method: :post` para a própria listagem: a action `create`
// monta o lançamento da turma e da etapa da linha e renderiza o formulário de valores.
async function abrirLancamentoDaEtapa(page) {
  const linha = page.locator(LINHA).filter({ has: page.locator(EDITAR) }).first();

  await expect(linha).toBeVisible();

  await Promise.all([page.waitForNavigation(), linha.locator(EDITAR).click()]);

  await expect(page.locator(FORMULARIO)).toBeVisible();
  await expect(page.locator(TABELA_DE_VALORES)).toBeVisible();

  return linha;
}

async function abrirFormularioNovo(page) {
  await page.goto(NOVO);

  if (new URL(page.url()).pathname === '/') {
    const aviso = (await page.locator('.alert').first().innerText()).trim();

    test.skip(true, `o perfil do E2E não abre o formulário do lote: ${aviso}`);
  }

  await expect(page.locator(FORMULARIO)).toBeVisible();
}

// O select2 do simple_form não renderiza um <select>: o `Select2Input` do projeto
// (`app/inputs/select2_input.rb`) escreve um campo oculto com as opções serializadas em
// `data-elements`, no formato `{ id, name, text }`, com a opção em branco de id `empty` na frente
// quando há alguma. A lista que a tela oferece sai daí, sem abrir o dropdown.
async function turmasOferecidas(page) {
  const elementos = JSON.parse(await page.locator(CAMPO_DE_TURMA).getAttribute('data-elements'));

  return elementos.filter((elemento) => elemento.id !== 'empty');
}

// CT-01: a turma do pedido sai do alcance do professor, que é o das turmas do vínculo. O administrador
// não serve para este cenário: o `ClassroomReach` o libera antes de qualquer consulta. A turma trocada
// é a do pedido, e não a do perfil, então o `require_specific_teacher` continua passando e quem recusa
// é o alcance por turma, com a mensagem de vínculo.
test.describe('CT-01: o envio para turma fora do alcance do usuário é recusado', () => {
  test('o pedido com a turma fora do alcance termina na tela inicial com a falta de vínculo', async ({
    page
  }) => {
    await abrirListagemEmLote(page);

    const linha = page.locator(LINHA).filter({ has: page.locator(EXCLUIR) }).first();

    await expect(linha).toBeVisible();

    const link = await linha.locator(EXCLUIR).getAttribute('href');
    const destino = new URL(link, page.url());
    const turmaDoPedido = destino.searchParams.get('conceptual_exam[classroom_id]');

    // A turma do pedido é trocada por outra, e o pedido sai de dentro da página para herdar o
    // cookie da sessão.
    destino.searchParams.set('conceptual_exam[classroom_id]', String(Number(turmaDoPedido) + 1));

    // O `fetch` segue o redirecionamento: a recusa chega como resposta que terminou na raiz do app,
    // e a mensagem do vínculo vai no corpo da página inicial. Sem o token, o `protect_from_forgery
    // with: :null_session` derruba a sessão e a resposta é a tela de login.
    const resposta = await page.evaluate(async (url) => {
      const token = document.querySelector('meta[name="csrf-token"]').content;
      const pedido = await fetch(url, { method: 'DELETE', headers: { 'X-CSRF-Token': token } });

      return { redirected: pedido.redirected, url: pedido.url, status: pedido.status, body: await pedido.text() };
    }, destino.toString());

    expect(resposta.redirected).toBe(true);
    expect(new URL(resposta.url).pathname).toBe('/');
    expect(resposta.body).toContain(SEM_VINCULO);
  });
});

// CT-02, o envio com disciplina diferente da do perfil, não entra aqui: o lançamento em lote só
// monta a disciplina do perfil, e nenhuma tela nem endpoint do app lista as disciplinas da turma,
// então o spec não tem de onde tirar um id que não seja o do perfil sem fixar id no arquivo. Fica
// coberto pelo spec de controller e declarado no roteiro de docs/e2e.

test.describe('CT-03: o lançamento legítimo continua gravando pela tela', () => {
  test('o envio da etapa da turma do perfil volta para a listagem com a mensagem de sucesso', async ({ page }) => {
    await abrirListagemEmLote(page);
    await abrirLancamentoDaEtapa(page);

    // O formulário é reenviado como está: os valores são os que a tela já mostra, e o que se mede é
    // que a permissão da tela e o alcance da turma do pedido não recusam o uso legítimo.
    await Promise.all([page.waitForNavigation(), page.locator(SALVAR).click()]);

    expect(new URL(page.url()).pathname).toBe(LISTAGEM);
    await expect(page.locator(AVISO).filter({ hasText: SUCESSO_GRAVACAO })).toBeVisible();
  });
});

// CT-04 e CT-05, o seletor de turma do formulário e a recusa do servidor para a turma em que o
// professor não leciona a disciplina do perfil, ficam em `test.fixme`: o professor semeado tem
// vínculo com uma única turma, nas duas disciplinas dela, então a lista filtrada sai igual à lista
// sem filtro e não existe turma em que o vínculo dele seja só em outra disciplina. Habilitar os dois
// cenários pede que o seed crie uma segunda turma da unidade com vínculo só na outra disciplina.
test.describe('CT-04: o seletor de turma não oferece a turma em que o professor leciona outra disciplina', () => {
  test.fixme('o seletor lista só a turma em que o vínculo do professor é na disciplina do perfil', async ({ page }) => {
    await abrirFormularioNovo(page);

    const turmas = await turmasOferecidas(page);

    // O pré-requisito é a disciplina do perfil em uma única turma da unidade. Com o defeito o
    // seletor oferece também as turmas em que o professor só leciona outra disciplina, e a lista
    // traz mais de uma turma ao lançamento da disciplina do perfil.
    expect(turmas).toHaveLength(1);
  });
});

// A outra metade do conserto é do servidor: a turma do pedido passa a ser recusada quando o vínculo
// do professor com ela não é na disciplina do perfil, com a mesma resposta de recusa da disciplina
// alheia. O pedido é montado à mão a partir do "Excluir" de uma linha, que já carrega a turma na
// query string, como no CT-01, e o cenário precisa de uma turma em que o vínculo do professor seja
// só em outra disciplina: sem esse dado o pedido cai no caso do CT-01, que mede outra guarda.
test.describe('CT-05: o envio para a turma em que o professor leciona outra disciplina é recusado', () => {
  test.fixme('o pedido com a turma sem vínculo na disciplina do perfil termina na tela inicial', async ({ page }) => {
    await abrirListagemEmLote(page);

    const linha = page.locator(LINHA).filter({ has: page.locator(EXCLUIR) }).first();

    test.skip((await linha.count()) === 0, 'a turma do perfil não tem etapa com lançamento para montar o pedido');

    const link = await linha.locator(EXCLUIR).getAttribute('href');
    const destino = new URL(link, page.url());
    const turmaDoPerfil = destino.searchParams.get('conceptual_exam[classroom_id]');

    destino.searchParams.set('conceptual_exam[classroom_id]', String(Number(turmaDoPerfil) + 1));

    // O `fetch` segue o redirecionamento: a recusa chega como resposta que terminou na raiz do app,
    // e a mensagem da falta de permissão vai no corpo da página inicial. Sem o token, o
    // `protect_from_forgery with: :null_session` derruba a sessão e a resposta é a tela de login.
    const resposta = await page.evaluate(async (url) => {
      const token = document.querySelector('meta[name="csrf-token"]').content;
      const pedido = await fetch(url, { method: 'DELETE', headers: { 'X-CSRF-Token': token } });

      return { redirected: pedido.redirected, url: pedido.url, body: await pedido.text() };
    }, destino.toString());

    expect(resposta.redirected).toBe(true);
    expect(new URL(resposta.url).pathname).toBe('/');
    expect(resposta.body).toContain(SEM_PERMISSAO);
  });
});
