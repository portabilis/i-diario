const { test, expect } = require('@playwright/test');

// Oráculo: o texto do `#resources-tbody` depois da corrida é comparado com o texto que a
// última busca produz sozinha, medido antes com buscas serializadas. É o próprio resultado
// renderizado na tabela - o conserto existe para que a tabela termine no resultado da
// última busca, e não no da busca cuja resposta chegou por último.
//
// A listagem filtrável busca por XHR e executa a resposta (`index.js.erb`), que substitui o
// `#resources-tbody`. Atrasar a primeira busca faz a resposta dela chegar depois da segunda:
// sem o cancelamento da busca anterior, a tabela termina com o resultado da busca antiga.

const DELAY_MS = 2500;

const tbody = (page) => page.locator('#resources-tbody');

function isListingSearch(url, listPath) {
  const parsed = new URL(url);

  return parsed.pathname === listPath && parsed.search.length > 0;
}

async function waitIdle(page) {
  await page.waitForFunction(() => window.jQuery.active === 0);
}

async function searchAndCapture(page, listPath, apply) {
  const responded = page.waitForResponse((response) => isListingSearch(response.url(), listPath));

  await page.evaluate(apply);
  const body = await (await responded).text();
  await waitIdle(page);

  return { body, text: (await tbody(page).innerText()).trim() };
}

// A resposta da primeira busca é entregue depois da segunda. Sem o cancelamento, o navegador
// executa o script atrasado e a tabela termina com o resultado antigo; com ele, a requisição
// abortada é descartada e a tabela mantém o resultado da última busca.
// `route.fetch()` não serve para segurar a resposta: quando a página aborta a requisição ele
// fica pendente e o caso trava até o timeout. Por isso a resposta atrasada é entregue por
// `route.fulfill`, com o corpo real da primeira busca capturado antes.
async function raceSearches(page, listPath, staleBody, applyFirst, applySecond) {
  let routed = false;
  let releaseFirst;
  const firstSettled = new Promise((resolve) => { releaseFirst = resolve; });
  const matcher = (url) => isListingSearch(url.href, listPath);
  // O script real da busca antiga, marcado: se o navegador o executar depois da última busca,
  // a marca fica na página. É o sinal de que a resposta atrasada venceu a corrida.
  const staleScript = `${staleBody}\n;window.__staleSearchApplied = true;`;

  await page.route(matcher, async (route) => {
    if (routed) return route.continue();
    routed = true;

    try {
      await new Promise((resolve) => setTimeout(resolve, DELAY_MS));
      await route.fulfill({ status: 200, contentType: 'text/javascript', body: staleScript });
    } finally {
      releaseFirst();
    }
  });

  const secondResponded = page.waitForResponse((response) => isListingSearch(response.url(), listPath));

  await page.evaluate(applyFirst);
  await page.evaluate(applySecond);
  await secondResponded;
  await firstSettled;
  await waitIdle(page);
  await page.unroute(matcher);
}

test.describe('Objetivos de aprendizagem e habilidades', () => {
  const LIST_PATH = '/objetivos-de-aprendizagem-e-habilidades';
  const applyFirst = () => {
    window.jQuery('#filter_by_step').val('child_school').trigger('change');
  };
  const applySecond = () => {
    window.jQuery('#filter_by_step').val('elementary_school').trigger('change');
  };

  test.beforeEach(async ({ page }) => {
    await page.goto(LIST_PATH);
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
    await expect(tbody(page)).toBeVisible();
  });

  test('a troca rápida de etapa mantém o resultado da última etapa escolhida', async ({ page }) => {
    const expected = await searchAndCapture(page, LIST_PATH, applySecond);
    const stale = await searchAndCapture(page, LIST_PATH, applyFirst);

    test.skip(expected.text === stale.text, 'a base não tem objetivos que diferenciem as duas etapas');

    await page.evaluate(() => { window.__staleSearchApplied = false; });
    await raceSearches(page, LIST_PATH, stale.body, applyFirst, applySecond);

    expect(await page.evaluate(() => window.__staleSearchApplied === true)).toBe(false);
    expect((await tbody(page).innerText()).trim()).toBe(expected.text);
  });
});

test.describe('Unidades', () => {
  const LIST_PATH = '/unidades';
  const applyFirst = () => {
    window.jQuery('#search_search_name').val('nenhuma-unidade-com-este-nome');
    window.jQuery('form.filterable_search_form').submit();
  };
  const applySecond = () => {
    window.jQuery('#search_search_name').val('');
    window.jQuery('form.filterable_search_form').submit();
  };

  test.beforeEach(async ({ page }) => {
    await page.goto(LIST_PATH);
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
    await expect(tbody(page)).toBeVisible();
  });

  test('a nova busca por nome mantém o resultado da última busca enviada', async ({ page }) => {
    const expected = await searchAndCapture(page, LIST_PATH, applySecond);
    const stale = await searchAndCapture(page, LIST_PATH, applyFirst);

    test.skip(expected.text === stale.text, 'a base não tem unidades cadastradas');

    await page.evaluate(() => { window.__staleSearchApplied = false; });
    await raceSearches(page, LIST_PATH, stale.body, applyFirst, applySecond);

    expect(await page.evaluate(() => window.__staleSearchApplied === true)).toBe(false);
    expect((await tbody(page).innerText()).trim()).toBe(expected.text);
  });
});
