const { test, expect } = require('@playwright/test');

// Oráculo: o HTML renderizado em /diario-de-avaliacoes-conceituais-em-lote e a tela de lançamento
// em lote que o botão "Editar" da linha abre. Com o defeito, a listagem responde com a página de
// exceção (a linha chama .recorded_at em nil) e não existe table#resources; com o conserto, a
// tabela renderiza, a etapa aparece com o status "Incompleto" e o "Editar" abre a etapa com a data
// do lançamento da turma naquela etapa.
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
