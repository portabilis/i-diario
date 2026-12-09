const { test, expect } = require('@playwright/test');

// Oráculo: o status e o corpo da resposta da navegação para /teachers. A rota é só-JSON e não tem
// template HTML, então o pedido que não negocia JSON é recusado com 406 sem corpo; com um responder
// que aceite HTML a action roda, o template ausente estoura e a navegação recebe 500 no
// desenvolvimento (ou termina na raiz, onde o rescue_from do ApplicationController redireciona).
// O CT-02 é o outro lado da troca do respond_to: a listagem em JSON continua sendo entregue.
//
// Roteiro: docs/e2e/listagem-de-professores-recusa-de-formato-roteiro.md

const TEACHERS_NAVIGATION_PATH = '/teachers';
const TEACHERS_JSON_PATH = '/teachers.json';
const RESPONSE_TIMEOUT = 15000;

test.describe('CT-01: a listagem aberta no navegador recusa o formato que não aceita', () => {
  test('sem a extensão .json a rota responde 406 com corpo vazio', async ({ page }) => {
    const resposta = await page.goto(TEACHERS_NAVIGATION_PATH, { timeout: RESPONSE_TIMEOUT });

    expect(resposta.status()).toBe(406);
    expect(resposta.request().isNavigationRequest()).toBe(true);
    expect(await resposta.text()).toBe('');
  });
});

test.describe('CT-02: a listagem em JSON continua sendo entregue', () => {
  test('com a extensão .json a rota responde 200 com os professores', async ({ page }) => {
    const resposta = await page.goto(TEACHERS_JSON_PATH, { timeout: RESPONSE_TIMEOUT });

    expect(resposta.status()).toBe(200);

    const professores = JSON.parse(await resposta.text());

    expect(professores.length).toBeGreaterThan(1);
    expect(professores[0].name).toBeTruthy();
  });
});
