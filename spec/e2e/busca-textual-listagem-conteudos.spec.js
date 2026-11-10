const { test, expect } = require('@playwright/test');

// Oráculo: o corpo JSON que a rota devolve. O `q` é o filtro genérico que o
// ApplicationController aplica a toda listagem; no cadastro que não define `search` ele é
// ignorado, e a listagem sai igual à de sem filtro, com status 200 e corpo JSON.
//
// No CT-17 o oráculo é a resposta da navegação: o status e o corpo vazio da recusa, o par que
// separa a recusa de formato da página de erro por template ausente.
// No CT-18 o oráculo é a resposta que o select2 de conteúdos recebe, sem extensão na URL, e o
// texto que ela rendeiza na lista de sugestões.
//
// Roteiro: docs/e2e/busca-textual-listagem-conteudos-roteiro.md

const CONTENTS_PATH = '/contents.json';
// A mesma rota sem a extensão: é por ela que o navegador chega e que o select2 consulta.
const CONTENTS_NAVIGATION_PATH = '/contents';
const TEACHERS_PATH = '/teachers.json';
// A tela que consome a rota é JSON puro; o goto devolve a resposta do documento, e é dela
// que saem o status e o corpo.
const JSON_TIMEOUT = 15000;

async function corpoJson(page, url) {
  const resposta = await page.goto(url, { timeout: JSON_TIMEOUT });

  expect(resposta.status()).toBe(200);

  return JSON.parse(await resposta.text());
}

const idsOrdenados = (conteudos) => conteudos.map((conteudo) => conteudo.id).sort((a, b) => a - b);

test.describe('CT-15: o filtro de texto não derruba a listagem de conteúdos', () => {
  test('a rota devolve os mesmos conteúdos com e sem o parâmetro q', async ({ page }) => {
    const semFiltro = await corpoJson(page, CONTENTS_PATH);
    const comFiltro = await corpoJson(page, `${CONTENTS_PATH}?q=termo`);

    // Acima de 10 para que um limit(10) aplicado ao termo apareça na comparação.
    expect(semFiltro.contents.length).toBeGreaterThan(10);
    expect(idsOrdenados(comFiltro.contents)).toEqual(idsOrdenados(semFiltro.contents));
  });
});

test.describe('CT-16: a busca textual continua filtrando os cadastros que a têm', () => {
  test('o nome de um professor devolve só quem casa com o termo', async ({ page }) => {
    const todos = await corpoJson(page, TEACHERS_PATH);
    const alvo = todos[0].name;
    const filtrados = await corpoJson(page, `${TEACHERS_PATH}?q=${encodeURIComponent(alvo)}`);
    const nomes = filtrados.map((professor) => professor.name);

    // O search casa por ILIKE %termo%: outro professor cujo nome contém o do alvo também volta.
    expect(todos.length).toBeGreaterThan(1);
    expect(nomes).toContain(alvo);
    expect(nomes.length).toBeLessThan(todos.length);
    nomes.forEach((nome) => expect(nome.toLowerCase()).toContain(alvo.toLowerCase()));
  });

  test('um termo sem correspondência devolve lista vazia', async ({ page }) => {
    const filtrados = await corpoJson(page, `${TEACHERS_PATH}?q=zzzznaoexiste`);

    expect(filtrados).toEqual([]);
  });
});

test.describe('CT-17: a listagem aberta no navegador recusa o formato que não aceita', () => {
  // O navegador manda Accept de HTML e não pede JSON: a rota não tem o que renderizar, e a
  // recusa de formato chega antes de qualquer consulta. Sem ela o responder procura o template
  // ausente, a exceção vira a página de erro e a navegação termina fora da rota.
  test('sem a extensão .json a rota responde 406 com corpo vazio', async ({ page }) => {
    const resposta = await page.goto(CONTENTS_NAVIGATION_PATH, { timeout: JSON_TIMEOUT });

    expect(resposta.status()).toBe(406);
    expect(resposta.request().isNavigationRequest()).toBe(true);
    expect(await resposta.text()).toBe('');
  });
});

test.describe('CT-18: o autocomplete de conteúdos continua recebendo as sugestões', () => {
  const NEW_RECORD_PATH = '/registros-de-conteudos-por-disciplina/novo';
  const CONTENTS_FIELD = '#s2id_discipline_content_record_content_record_attributes_contents_tags';
  const CONTENTS_INPUT = `${CONTENTS_FIELD} input.select2-input`;
  const SUGGESTIONS = '#select2-drop li.select2-result-selectable';
  // O select2 só consulta a rota a partir de 3 caracteres.
  const MINIMUM_INPUT_LENGTH = 3;
  const AUTOCOMPLETE_TIMEOUT = 15000;

  // O caminho do AJAX não pode ser recusado junto com a navegação: ele pede a mesma URL sem
  // extensão e negocia JSON pelo cabeçalho, como o jQuery do select2 faz.
  test('a negociação por Accept continua entregando a lista', async ({ page }) => {
    // O fetch é relativo à origem: a página precisa estar no app antes de disparar o pedido.
    await page.goto('/');
    const resposta = await page.evaluate(async (caminho) => {
      const pedido = await fetch(caminho, {
        headers: { Accept: 'application/json, text/javascript, */*; q=0.01', 'X-Requested-With': 'XMLHttpRequest' }
      });

      return { status: pedido.status, corpo: await pedido.text() };
    }, CONTENTS_NAVIGATION_PATH);

    expect(resposta.status).toBe(200);
    expect(JSON.parse(resposta.corpo).contents.length).toBeGreaterThan(0);
  });

  test('o campo Adicionar Conteúdos sugere os conteúdos do professor', async ({ page }) => {
    const { contents } = await corpoJson(page, CONTENTS_PATH);

    // O termo sai do próprio conteúdo cadastrado: um professor sem conteúdo devolveria a lista
    // vazia e o cenário não provaria nada, então a pré-condição falha alto.
    expect(contents.length).toBeGreaterThan(0);
    const termo = contents[0].description.split(' ')[0];
    expect(termo.length).toBeGreaterThanOrEqual(MINIMUM_INPUT_LENGTH);

    await page.goto(NEW_RECORD_PATH);
    await page.locator(CONTENTS_FIELD).click();

    const consulta = page.waitForResponse(
      (resposta) => resposta.url().includes('by_description') && resposta.request().method() === 'GET'
    );
    await page.locator(CONTENTS_INPUT).pressSequentially(termo);

    // A recusa de formato não pode alcançar a rota que alimenta o select2: a consulta é a mesma
    // URL sem extensão, aceitando JSON pelo cabeçalho.
    expect((await consulta).status()).toBe(200);

    await expect(page.locator(SUGGESTIONS).first()).toBeVisible({ timeout: AUTOCOMPLETE_TIMEOUT });
    // A opção "(Novo)" é criada no navegador; só uma sugestão sem esse sufixo veio do servidor.
    const sugestoes = await page.locator(SUGGESTIONS).allInnerTexts();
    expect(sugestoes.filter((sugestao) => !sugestao.includes('(Novo)')).length).toBeGreaterThan(0);
  });
});
