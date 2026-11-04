const { test, expect } = require('@playwright/test');

// Oráculo: o destino da resposta e o flash que a listagem devolve depois de cada envio. As três
// ações que gravam e apagam no lote recebem a turma e, em duas delas, a disciplina pelo pedido, e o
// Pundit do projeto autoriza a feature da tela, não o registro. Depois da correção, o envio de uma
// turma fora do alcance do usuário termina na tela inicial com a mensagem de falta de permissão, e
// o lançamento legítimo continua voltando para a listagem com a mensagem de sucesso.
//
// A tela inteira é fechada pelo `require_specific_teacher` do controller: sem vínculo do professor
// com a turma do perfil e com o lançamento de faltas por componente habilitado nesse vínculo,
// qualquer rota do lote devolve a tela inicial
// (`app/controllers/conceptual_exams_in_batchs_controller.rb`). A base de demonstração não tem
// nenhum vínculo com essa permissão, então o cenário que depende da tela pula com a mensagem que
// ela mostrou. O roteiro em `docs/e2e/lancamento-conceitual-em-lote-alcance-da-turma-roteiro.md`
// registra a conferência e o que fica coberto só pelos specs de controller.

const LISTAGEM = '/diario-de-avaliacoes-conceituais-em-lote';
const LINHA = '#resources-tbody tr';
const EDITAR = 'a.btn-success[title="Editar"]';
const EXCLUIR = 'a.btn-danger[title="Excluir"]';
const FORMULARIO = 'form.smart-form.conceptual_exam';
const TABELA_DE_VALORES = '#conceptual_exam_values_table';
const SALVAR = `${FORMULARIO} input[type="submit"]`;
const AVISO = '#flash-messages .alert';
const SUCESSO_GRAVACAO = 'Avaliações conceituais foram criadas ou atualizadas com sucesso!';
const SEM_PERMISSAO = 'Você não possui permissão para realizar esta ação.';

// A listagem só abre com o vínculo de professor que o `require_specific_teacher` procura. Quando
// ele falta, a tela mostrada é a inicial com o aviso do próprio app, e o cenário mediria outra
// coisa: o skip leva a mensagem observada para o relatório.
async function abrirListagemEmLote(page) {
  await page.goto(LISTAGEM);

  if (new URL(page.url()).pathname === '/') {
    const aviso = (await page.locator('.alert').first().innerText()).trim();

    test.skip(true, `o perfil do E2E não abre o lançamento em lote: ${aviso}`);
  }

  await expect(page).toHaveTitle('Diário de avaliações conceituais em lote');
  await expect(page.locator(LINHA).first()).toBeVisible();
}

// O "Editar" da linha é um link com `method: :post` para a própria listagem: a action `create`
// monta o lançamento da turma e da etapa da linha e renderiza o formulário de valores.
async function abrirLancamentoDaEtapa(page) {
  const linha = page.locator(LINHA).filter({ has: page.locator(EDITAR) }).first();

  test.skip((await linha.count()) === 0, 'a turma do perfil não tem etapa com lançamento para abrir');

  await Promise.all([page.waitForNavigation(), linha.locator(EDITAR).click()]);

  await expect(page.locator(FORMULARIO)).toBeVisible();
  await expect(page.locator(TABELA_DE_VALORES)).toBeVisible();

  return linha;
}

// CT-01: a recusa da turma fora do alcance não é verificável por esta suíte: o alcance por turma do
// `ClassroomReach` libera o administrador antes de qualquer consulta, e a única sessão do ambiente
// é a do usuário administrador (`spec/e2e/.auth/user.json`). Trocar o perfil pela tela é escrita na
// base de demonstração e não devolve a sessão do arquivo de autenticação para o resto da suíte. O
// cenário fica coberto pelos specs de controller do card e está declarado no roteiro de docs/e2e.
test.describe('CT-01: o envio para turma fora do alcance do usuário é recusado', () => {
  test.fixme('o pedido com a turma fora do alcance termina na tela inicial com a falta de permissão', async ({
    page
  }) => {
    await abrirListagemEmLote(page);

    const linha = page.locator(LINHA).filter({ has: page.locator(EXCLUIR) }).first();

    test.skip((await linha.count()) === 0, 'a turma do perfil não tem etapa com lançamento para enviar');

    const link = await linha.locator(EXCLUIR).getAttribute('href');
    const destino = new URL(link, page.url());
    const turmaDoPedido = destino.searchParams.get('conceptual_exam[classroom_id]');

    // A turma do pedido é trocada por outra, e o pedido sai de dentro da página para herdar o
    // cookie da sessão.
    destino.searchParams.set('conceptual_exam[classroom_id]', String(Number(turmaDoPedido) + 1));

    // O `fetch` segue o redirecionamento: a recusa chega como resposta que terminou na raiz do app,
    // e a mensagem da falta de permissão vai no corpo da página inicial.
    const resposta = await page.evaluate(async (url) => {
      const pedido = await fetch(url, { method: 'DELETE' });

      return { redirected: pedido.redirected, url: pedido.url, status: pedido.status, body: await pedido.text() };
    }, destino.toString());

    expect(resposta.redirected).toBe(true);
    expect(new URL(resposta.url).pathname).toBe('/');
    expect(resposta.body).toContain(SEM_PERMISSAO);
  });
});

// CT-02, o envio com disciplina diferente da do perfil, não entra aqui: o lançamento em lote só
// monta a disciplina do perfil, e nenhuma tela nem endpoint do app lista as disciplinas da turma,
// então o spec não tem de onde tirar um id que não seja o do perfil sem fixar id no arquivo. Fica
// coberto pelo spec de controller do card e declarado no roteiro de docs/e2e.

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
