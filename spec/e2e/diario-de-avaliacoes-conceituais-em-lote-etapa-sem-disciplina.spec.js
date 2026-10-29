const { test, expect } = require('@playwright/test');

// Oráculo: o HTML renderizado em /diario-de-avaliacoes-conceituais-em-lote, a tela de lançamento
// em lote que o botão "Editar" da linha abre e o que a listagem mostra depois do "Excluir".
// Na listagem, com o defeito, a resposta é a página de exceção (a linha chama .recorded_at em nil)
// e não existe table#resources; com o conserto, a tabela renderiza, a etapa aparece com o status
// "Incompleto" e o "Editar" abre a etapa com a data do lançamento da turma naquela etapa.
// No "Excluir", o oráculo é a mensagem de retorno da listagem: a etapa sem nenhum conceito da
// disciplina corrente responde com o aviso de que não havia o que excluir, e a etapa com conceito
// responde com a mensagem de sucesso sem sair da lista, porque o lançamento que guarda conceito de
// outra disciplina continua de pé.
//
// A tela depende de dois dados que o perfil do E2E precisa ter: o vínculo do professor com a turma
// com lançamento de faltas por componente habilitado, senão o require_specific_teacher devolve para
// a tela inicial, e uma etapa com lançamento em disciplina diferente da do perfil, que é o que
// coloca a linha na lista sem dar valor na disciplina corrente.

const LISTAGEM = '/diario-de-avaliacoes-conceituais-em-lote';
const TITULO = 'Diário de avaliações conceituais em lote';
const TABELA = 'table#resources';
const LINHA = '#resources-tbody tr';
const EDITAR = 'a.btn-success[title="Editar"]';
const EXCLUIR = 'a.btn-danger[title="Excluir"]';
const AVISO = '#flash-messages .alert';
const AVISO_SEM_CONCEITO = 'Não havia conceitos desta disciplina para excluir nesta etapa.';
const SUCESSO_EXCLUSAO = 'Avaliações conceituais foram excluídas com sucesso!';

async function abrirListagem(page) {
  await page.goto(LISTAGEM);

  if (new URL(page.url()).pathname === '/') {
    const aviso = (await page.locator('.alert').first().innerText()).trim();
    test.skip(true, `o perfil do E2E não abre a listagem em lote: ${aviso}`);
  }

  await expect(page).toHaveTitle(TITULO);
  await expect(page.locator(TABELA)).toBeVisible();
}

async function linhaDaEtapa(page) {
  const linha = page.locator(LINHA).filter({ has: page.locator(EDITAR) }).first();
  test.skip((await linha.count()) === 0, 'a turma do perfil não tem etapa com lançamento para listar');

  return linha;
}

// A data vai na query string do link (o "Editar" é um link com method: :post), no formato ISO.
function dataDoLink(href, urlAtual) {
  return new URL(href, urlAtual).searchParams.get('conceptual_exam[recorded_at]');
}

// O "Excluir" é um link com method: :delete e data-confirm, então o diálogo nativo tem de ser
// aceito antes de o clique navegar de volta para a listagem.
async function excluirLinha(page, linha) {
  page.once('dialog', (dialogo) => dialogo.accept());

  await linha.locator(EXCLUIR).click();
  await page.waitForURL(`**${LISTAGEM}`);
  await expect(page.locator(TABELA)).toBeVisible();
}

test.describe('CT-01: a listagem abre com a etapa que não tem lançamento na disciplina do perfil', () => {
  test('a linha da etapa aparece com o status Incompleto e os botões de ação', async ({ page }) => {
    await abrirListagem(page);
    const linha = await linhaDaEtapa(page);

    await expect(linha.locator('.label')).toHaveText('Incompleto');
    await expect(linha.locator(EDITAR)).toBeVisible();
    await expect(linha.locator(EXCLUIR)).toBeVisible();
  });
});

test.describe('CT-02: Editar abre o lançamento da etapa com a data do lançamento da turma', () => {
  test('a tela de lançamento em lote abre com a etapa da linha e a data do link', async ({ page }) => {
    await abrirListagem(page);
    const linha = await linhaDaEtapa(page);
    const botao = linha.locator(EDITAR);

    const dataEsperada = dataDoLink(await botao.getAttribute('href'), page.url());
    expect(dataEsperada).not.toBeNull();

    const [ano, mes, dia] = dataEsperada.split('-');

    await Promise.all([page.waitForNavigation(), botao.click()]);

    await expect(page.locator('form.smart-form.conceptual_exam')).toBeVisible();
    await expect(page.locator('#conceptual_exam_recorded_at')).toHaveValue(`${dia}/${mes}/${ano}`);
    await expect(page.locator('#conceptual_exam_values_table')).toBeVisible();
  });
});

// O "Excluir" da linha apaga os conceitos da disciplina corrente na etapa e só apaga o lançamento
// quando ele fica sem nenhum conceito de nenhuma disciplina (app/services/conceptual_exams_in_batchs/destroy_multiple.rb).
//
// Os dois cenários abaixo ficam em `test.fixme` por dois motivos independentes, e nenhum deles se
// resolve no código: a listagem não abre no app do E2E (o banco de demonstração não tem nenhum
// vínculo de professor com lançamento de faltas por componente, e `require_specific_teacher`
// devolve para a tela inicial), e o próprio clique é irreversível. Enquanto o clique puder apagar
// conceito de aluno, o spec não pode decidir em tempo de execução se aquele é o caso em que a
// exclusão não apaga nada: a listagem não distingue a etapa sem conceito da disciplina da etapa
// com conceito. Quem for habilitar estes cenários precisa de uma base descartável com a etapa da
// disciplina A sem nenhum conceito dela e com conceito da disciplina B.
test.describe('CT-04: Excluir na etapa sem conceito da disciplina avisa e não exclui nada', () => {
  test.fixme('a listagem volta com o aviso e a etapa continua listada', async ({ page }) => {
    await abrirListagem(page);
    const linha = await linhaDaEtapa(page);

    await excluirLinha(page, linha);

    await expect(page.locator(AVISO).filter({ hasText: AVISO_SEM_CONCEITO })).toBeVisible();
    await expect(page.locator(LINHA).filter({ has: page.locator(EDITAR) })).toHaveCount(1);
  });
});

test.describe('CT-05: Excluir na etapa com conceito da disciplina mantém o lançamento de outra disciplina', () => {
  test.fixme('a listagem volta com a mensagem de sucesso e a etapa continua listada', async ({ page }) => {
    await abrirListagem(page);
    const linha = await linhaDaEtapa(page);

    await excluirLinha(page, linha);

    await expect(page.locator(AVISO).filter({ hasText: SUCESSO_EXCLUSAO })).toBeVisible();
    // O lançamento que ainda guarda conceito de outra disciplina mantém a etapa listada: a
    // exclusão anterior apagava todos os lançamentos da turma na etapa e a linha desaparecia.
    await expect(page.locator(LINHA).filter({ has: page.locator(EDITAR) })).toHaveCount(1);
  });
});
