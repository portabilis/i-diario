const { test, expect } = require('@playwright/test');

// O filtro de data do acompanhamento pedagógico é texto livre. Uma data que não existe no
// calendário não pode derrubar o dashboard: o período cai no primeiro e no último dia do
// calendário letivo, o mesmo que a tela mostra sem filtro nenhum.
// Oráculo: os campos #search_start_date/#search_end_date e o hidden #school_days comparados com
// os da tela aberta sem filtro, mais os gráficos renderizados. A tela de erro 500 não tem nenhum
// desses elementos, então a comparação distingue o comportamento consertado do defeito.
const TELA = '/acompanhamento-pedagogico';
const CAMPO_INICIO = '#search_start_date';
const CAMPO_FIM = '#search_end_date';
const CAMPO_DIAS = '#school_days';

async function abrir(page, query) {
  await page.goto(query ? `${TELA}?${query}` : TELA);
  await expect(page.locator(CAMPO_INICIO)).toBeVisible({ timeout: 15000 });
}

async function periodoExibido(page) {
  return {
    inicio: await page.locator(CAMPO_INICIO).inputValue(),
    fim: await page.locator(CAMPO_FIM).inputValue(),
    dias: await page.locator(CAMPO_DIAS).inputValue()
  };
}

test.describe('CT-01: data inexistente no filtro da tela cai no período padrão', () => {
  test('o dashboard abre com o período do calendário letivo e os gráficos', async ({ page }) => {
    await abrir(page);
    const padrao = await periodoExibido(page);

    await abrir(page, 'search%5Bstart_date%5D=31%2F06%2F2026&search%5Bend_date%5D=31%2F06%2F2026');

    expect(await periodoExibido(page)).toEqual(padrao);
    await expect(page.locator('#frequency_chart')).toBeVisible();
    await expect(page.locator('#content_record_chart')).toBeVisible();
  });
});

test.describe('CT-02: data inexistente no parâmetro de topo cai no período padrão', () => {
  test('o dashboard abre com o período do calendário letivo', async ({ page }) => {
    await abrir(page);
    const padrao = await periodoExibido(page);

    await abrir(page, 'start_date=31%2F06%2F2026&end_date=abc');

    expect(await periodoExibido(page)).toEqual(padrao);
  });
});

test.describe('CT-03: data válida no filtro continua recortando o período', () => {
  test('os campos mantêm as datas informadas e os dias letivos mudam', async ({ page }) => {
    await abrir(page);
    const padrao = await periodoExibido(page);
    const ano = padrao.inicio.split('/')[2];

    await abrir(page, `search%5Bstart_date%5D=01%2F02%2F${ano}&search%5Bend_date%5D=28%2F02%2F${ano}`);

    const exibido = await periodoExibido(page);

    expect(exibido.inicio).toBe(`01/02/${ano}`);
    expect(exibido.fim).toBe(`28/02/${ano}`);
    expect(exibido.dias).not.toBe(padrao.dias);
  });
});

test.describe('CT-04: uma data válida e outra inexistente recortam só o lado válido', () => {
  test('o início válido é mantido e o fim cai no período padrão', async ({ page }) => {
    await abrir(page);
    const padrao = await periodoExibido(page);
    const ano = padrao.inicio.split('/')[2];

    await abrir(page, `search%5Bstart_date%5D=01%2F02%2F${ano}&search%5Bend_date%5D=31%2F06%2F${ano}`);

    const exibido = await periodoExibido(page);

    expect(exibido.inicio).toBe(`01/02/${ano}`);
    expect(exibido.fim).toBe(padrao.fim);
  });
});
