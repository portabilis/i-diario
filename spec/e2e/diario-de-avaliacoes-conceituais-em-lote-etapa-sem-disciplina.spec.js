const { test, expect } = require('@playwright/test');
const { TEACHER_STATE, TEACHER_EMAIL, TEACHER_SKIP_MESSAGE } = require('./support/teacher');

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
// A sessão é a do professor do E2E, semeada pelo `rake e2e:seed`: o vínculo dele com a turma libera
// lançamento de faltas por componente, e o lançamento semeado tem conceito só na segunda disciplina
// da série, o que põe a etapa na lista sem dar valor na disciplina do perfil.

test.skip(!TEACHER_EMAIL, TEACHER_SKIP_MESSAGE);
test.use({ storageState: TEACHER_STATE });

const LISTAGEM = '/diario-de-avaliacoes-conceituais-em-lote';
const TITULO = 'Diário de avaliações conceituais em lote';
const TABELA = 'table#resources';
const LINHA = '#resources-tbody tr';
// O tooltip do Bootstrap move o `title` para `data-original-title` depois do load, então a classe é o
// seletor estável do botão de cada ação.
const EDITAR = 'a.btn-success';
const EXCLUIR = 'a.btn-danger';
const AVISO = '#flash-messages .alert';
const AVISO_SEM_CONCEITO = 'Não havia conceitos desta disciplina para excluir nesta etapa.';
const SUCESSO_EXCLUSAO = 'Avaliações conceituais foram excluídas com sucesso!';

async function abrirListagem(page) {
  await page.goto(LISTAGEM);

  expect(new URL(page.url()).pathname, 'o perfil do professor do E2E abre a listagem em lote').toBe(LISTAGEM);

  await expect(page).toHaveTitle(TITULO);
  await expect(page.locator(TABELA)).toBeVisible();
}

async function linhaDaEtapa(page) {
  const linha = page.locator(LINHA).filter({ has: page.locator(EDITAR) }).first();

  await expect(linha).toBeVisible();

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
// Os dois cenários abaixo ficam em `test.fixme` porque o clique é irreversível e altera o lançamento
// que os outros specs leem em paralelo: o CT-05 apaga o conceito da segunda disciplina, e a
// pré-condição do CT-04 (nenhum conceito da disciplina do perfil na etapa) cai assim que o CT-03 do
// spec de alcance reenvia o formulário da mesma etapa. A listagem não distingue a etapa sem conceito
// da disciplina da etapa com conceito, então o spec não pode decidir em tempo de execução qual dos
// dois casos está diante dele. Quem for habilitar estes cenários precisa de um segundo lançamento
// semeado só para a exclusão, ou de um grupo serial isolado dos demais specs.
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
    // O lançamento que ainda guarda conceito de outra disciplina mantém a etapa listada depois da
    // exclusão dos conceitos da disciplina corrente.
    await expect(page.locator(LINHA).filter({ has: page.locator(EDITAR) })).toHaveCount(1);
  });
});
