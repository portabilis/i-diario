const { test, expect } = require('@playwright/test');

// Oráculo: o corpo JSON que a rota devolve. O `q` é o filtro genérico que o
// ApplicationController aplica a toda listagem; no cadastro que não define `search` ele é
// ignorado, e a listagem sai igual à de sem filtro. Antes do conserto a rota respondia a
// página de exceção (500), então o status e o parse do JSON separam os dois estados.
//
// Roteiro: docs/e2e/busca-textual-listagem-conteudos-roteiro.md

const CONTENTS_PATH = '/contents.json';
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

    // Acima de 10 para que o limit(10) do bloco antigo apareça na comparação.
    expect(semFiltro.contents.length).toBeGreaterThan(10);
    expect(idsOrdenados(comFiltro.contents)).toEqual(idsOrdenados(semFiltro.contents));
  });
});

test.describe('CT-16: a busca textual continua filtrando os cadastros que a têm', () => {
  test('o nome de um professor devolve só quem casa com o termo', async ({ page }) => {
    const todos = await corpoJson(page, TEACHERS_PATH);
    const alvo = todos[0].name;
    const filtrados = await corpoJson(page, `${TEACHERS_PATH}?q=${encodeURIComponent(alvo)}`);

    expect(todos.length).toBeGreaterThan(1);
    expect(filtrados.map((professor) => professor.name)).toEqual([alvo]);
  });

  test('um termo sem correspondência devolve lista vazia', async ({ page }) => {
    const filtrados = await corpoJson(page, `${TEACHERS_PATH}?q=zzzznaoexiste`);

    expect(filtrados).toEqual([]);
  });
});
