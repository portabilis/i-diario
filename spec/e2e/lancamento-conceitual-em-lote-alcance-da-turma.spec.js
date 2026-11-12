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
