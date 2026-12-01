const { test, expect } = require('@playwright/test');

// Oráculo: a resposta e o documento renderizado da listagem, da visualização e do PDF de planos de
// ensino por disciplina para o perfil do seletor de contexto. Com o perfil completo a listagem
// responde 200, é a própria listagem e o cabeçalho traz a unidade e a turma do perfil; a visualização
// abre o plano da linha da listagem, com o formulário dele preenchido; e o PDF sai como arquivo
// `%PDF-`. Com o perfil com turma e sem unidade as três requisições terminam no Início com o aviso
// pedindo a unidade, em vez de chegar à leitura da unidade do perfil
// (`TeacherClassroomAndDisciplineFetcher.fetch!` devolve nulo, a leitura estoura e o `rescue_from` do
// controller devolve a requisição ao Início com outro aviso).
//
// O perfil é coluna de `users` no banco, não de sessão. O seletor de perfil exige unidade para
// administrador, servidor e professor (`app/forms/current_role_form.rb`), então o estado "com turma e
// sem unidade" só aparece quando a unidade some do banco depois de escolhida, e o único caminho de
// tela até ele é a edição do vínculo de papel do próprio usuário, que zera o perfil inteiro em
// `User#clear_allocation` (`app/models/user.rb`) e não é restaurável com fidelidade na base que as
// fases seguintes do card usam. Por isso CT-02, CT-04 e CT-06 ficam escritos com `test.fixme()`.
// A sessão do professor do E2E também não alcança estas telas: o papel semeado para ele só tem as
// permissões de avaliação conceitual, e a política da tela pede a de planos de ensino.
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

const LINHA_DA_LISTAGEM = '#resources-tbody tr';
const FORMULARIO_DO_PLANO = 'form.smart-form';
const ROTULO_DOS_CONTEUDOS = 'Conteúdos';

// O link da visualização e o do PDF da mesma linha da listagem, e só eles: a linha tem também os da
// cópia, da edição e da exclusão.
const VISUALIZACAO = /^\/planos-de-ensino-por-disciplina\/\d+$/;
const PDF = /^\/planos-de-ensino-por-disciplina\/\d+\.pdf$/;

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

// O PDF não sai no corpo da ação: ela grava o arquivo em `public/relatorios` e redireciona para ele.
// A busca sai da própria página, que segue o redirecionamento com a sessão do navegador: o cliente
// HTTP do teste fica pendurado no arquivo estático até estourar o teto do cenário.
async function pedirPdf(page, caminho) {
  return page.evaluate(async (url) => {
    const resposta = await fetch(url);
    const corpo = await resposta.arrayBuffer();
    const tipo = resposta.headers.get('content-type') || '';
    const inicio = String.fromCharCode.apply(null, new Uint8Array(corpo.slice(0, 5)));

    return {
      status: resposta.status,
      caminho: new URL(resposta.url).pathname,
      tipo,
      tamanho: corpo.byteLength,
      inicio
    };
  }, caminho);
}

// O plano que o perfil enxerga sai da própria listagem: é o link da primeira linha, o mesmo que a
// tela oferece para a visualização e para o PDF.
async function caminhoDoPlano(page, padrao) {
  await page.goto(LISTAGEM);
  await expect(page.locator(LINHA_DA_LISTAGEM).first()).toBeVisible({ timeout: 15000 });

  const links = await page
    .locator(`${LINHA_DA_LISTAGEM} a[href]`)
    .evaluateAll((ancoras) => ancoras.map((ancora) => ancora.getAttribute('href')));

  const caminho = links.find((href) => padrao.test(href || ''));

  expect(caminho, `a listagem oferece o link que casa ${padrao}`).toBeTruthy();

  return caminho;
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

test.describe('CT-03: visualização com o perfil completo', () => {
  test('abre o plano da listagem com os conteúdos dele e sem aviso de contexto', async ({ page }) => {
    const caminho = await caminhoDoPlano(page, VISUALIZACAO);

    const resposta = await page.goto(caminho);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle(TITULO_DA_LISTAGEM);
    expect(new URL(page.url()).pathname).toBe(caminho);

    const formulario = page.locator(FORMULARIO_DO_PLANO);

    await expect(formulario).toBeVisible();
    await expect(formulario).toContainText(ROTULO_DOS_CONTEUDOS);
    expect(await avisosDoContexto(page)).toEqual([]);
  });
});

// A visualização é a ação que o guard passou a cobrir nesta tela, e ela estoura no mesmo estado da
// listagem: sem unidade no perfil, quem separa o conserto do defeito é o texto do aviso, como no
// CT-02.
test.describe('CT-04: visualização com o perfil sem unidade', () => {
  test.fixme('volta ao Início com o aviso da unidade em vez da página de erro', async ({ page }) => {
    const caminho = await caminhoDoPlano(page, VISUALIZACAO);

    const resposta = await page.goto(caminho);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle(TITULO_DO_INICIO);
    expect(new URL(page.url()).pathname).toBe(INICIO);
    expect(await avisosDoContexto(page)).toEqual([AVISO_DE_UNIDADE]);
  });
});

test.describe('CT-05: PDF da visualização com o perfil completo', () => {
  test('responde o arquivo do plano em vez do Início', async ({ page }) => {
    const caminho = await caminhoDoPlano(page, PDF);

    const pdf = await pedirPdf(page, caminho);

    expect(pdf.status).toBe(200);
    expect(pdf.tipo).toContain('application/pdf');
    expect(pdf.inicio).toBe('%PDF-');
    expect(pdf.tamanho).toBeGreaterThan(1000);
  });
});

// O PDF é a outra representação da mesma ação: o guard o alcança antes de o plano ser renderizado, e
// o pedido termina no Início com o aviso da unidade, em documento HTML, no lugar do arquivo.
test.describe('CT-06: PDF da visualização com o perfil sem unidade', () => {
  test.fixme('volta ao Início com o aviso da unidade em vez de gerar o PDF', async ({ page }) => {
    const caminho = await caminhoDoPlano(page, PDF);

    const pedido = await page.evaluate(async (url) => {
      const resposta = await fetch(url);
      const corpo = await resposta.text();
      const documento = new DOMParser().parseFromString(corpo, 'text/html');

      return {
        status: resposta.status,
        caminho: new URL(resposta.url).pathname,
        tipo: resposta.headers.get('content-type') || '',
        avisos: Array.from(documento.querySelectorAll('#flash-messages .alert-danger')).map((aviso) =>
          aviso.textContent.replace('×', '').trim()
        )
      };
    }, caminho);

    expect(pedido.status).toBe(200);
    expect(pedido.caminho).toBe(INICIO);
    expect(pedido.tipo).toContain('text/html');
    expect(pedido.avisos).toContain(AVISO_DE_UNIDADE);
  });
});
