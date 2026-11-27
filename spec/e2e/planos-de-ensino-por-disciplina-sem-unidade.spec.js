const { test, expect } = require('@playwright/test');

// Oráculo: a resposta e o documento renderizado da listagem de planos de ensino por disciplina para o
// perfil do seletor de contexto. Com o perfil completo a tela responde 200, é a própria listagem e o
// cabeçalho traz a unidade e a turma do perfil, sem aviso de contexto. Com o perfil com turma e sem
// unidade a requisição termina no Início com o aviso pedindo a unidade, em vez de chegar à leitura da
// unidade do perfil (`TeacherClassroomAndDisciplineFetcher.fetch!` devolve nulo, a leitura estoura e o
// `rescue_from` do controller devolve a requisição ao Início com outro aviso).
//
// O perfil é coluna de `users` no banco, não de sessão. O seletor de perfil exige unidade para
// administrador, servidor e professor (`app/forms/current_role_form.rb`), então o estado "com turma e
// sem unidade" só aparece quando a unidade some do banco depois de escolhida; nenhum caminho de tela
// grava esse estado na base de demonstração, e por isso CT-02 fica escrito com `test.fixme()`.
// A sessão do professor do E2E também não alcança a listagem: o papel semeado para ele só tem as
// permissões de avaliação conceitual, e a política da listagem pede a de planos de ensino.
//
// Roteiro: docs/e2e/planos-de-ensino-por-disciplina-sem-unidade-roteiro.md

const LISTAGEM = '/planos-de-ensino-por-disciplina';
const INICIO = '/';
const TITULO_DA_LISTAGEM = 'Planos de ensino por disciplina';
const TITULO_DO_INICIO = 'Início';

const TABELA = '#resources';
const FILTRO = 'form.filterable_search_form';
const CONTADOR = '#page_entries_info';
const AVISOS_DO_LAYOUT = '#flash-messages .alert-danger';

const AVISO_DE_UNIDADE = 'É necessário vincular uma unidade ao perfil atual para acessar esse cadastro';

async function perfilDoCabecalho(page) {
  return page.evaluate(() => ({
    unidade: window.state.current_unity,
    turma: window.state.current_classroom
  }));
}

// A base de demonstração tem avisos próprios na tela, e eles dividem o mesmo bloco do layout: o
// recorte deixa só o aviso de contexto, que é o que separa a listagem normal da tela que o guard
// devolveu ao Início.
async function avisosDoContexto(page) {
  const avisos = await page
    .locator(AVISOS_DO_LAYOUT)
    .evaluateAll((nodes) => nodes.map((node) => node.textContent.replace('×', '').trim()));

  return avisos.filter((aviso) => aviso === AVISO_DE_UNIDADE);
}

test.describe('CT-01: listagem com o perfil completo', () => {
  test('abre a listagem com a unidade e a turma do perfil e sem aviso de contexto', async ({ page }) => {
    const resposta = await page.goto(LISTAGEM);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle(TITULO_DA_LISTAGEM);

    const perfil = await perfilDoCabecalho(page);

    expect(perfil.unidade, 'unidade do perfil no cabeçalho').not.toBeNull();
    expect(perfil.turma, 'turma do perfil no cabeçalho').not.toBeNull();

    await expect(page.locator(FILTRO)).toBeVisible();
    await expect(page.locator(TABELA)).toBeVisible();
    await expect(page.locator(CONTADOR)).toContainText('no total');
    expect(await avisosDoContexto(page)).toEqual([]);
  });
});

// Sem unidade no perfil, a listagem devolve a requisição ao Início com o aviso do contexto em vez de
// chegar à leitura da unidade. O caminho e o título do Início são os mesmos do estado quebrado, então
// quem separa os dois é o texto do aviso. O estado não é alcançável pela tela (ver o cabeçalho do
// arquivo) e as asserções ficam escritas para quando houver caminho até ele.
test.describe('CT-02: listagem com o perfil sem unidade', () => {
  test.fixme('volta ao Início com o aviso da unidade em vez do aviso genérico de erro', async ({ page }) => {
    const resposta = await page.goto(LISTAGEM);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle(TITULO_DO_INICIO);
    expect(new URL(page.url()).pathname).toBe(INICIO);
    expect(await avisosDoContexto(page)).toEqual([AVISO_DE_UNIDADE]);
  });
});
