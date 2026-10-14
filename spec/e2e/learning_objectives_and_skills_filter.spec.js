const { test, expect } = require('@playwright/test');

// Oráculo: o HTML do formulário renderizado, o texto que o Select2 desenha em cada campo
// e a query string da requisição que a busca seguinte dispara. O valor do input escondido
// sozinho não prova o conserto: o defeito só se revela quando a busca seguinte parte sem
// os filtros que vieram na URL.

const LISTAGEM = '/objetivos-de-aprendizagem-e-habilidades';

const campoCodigo = (page) => page.locator('#filter_by_code');
const campoDescricao = (page) => page.locator('#filter_by_description');
const campoEtapa = (page) => page.locator('#filter_by_step');
const campoSerie = (page) => page.locator('#filter_by_grade');
const etapaEscolhida = (page) => page.locator('#s2id_filter_by_step .select2-chosen');
const serieEscolhida = (page) => page.locator('#s2id_filter_by_grade .select2-chosen');
const infoPaginacao = (page) => page.locator('#page_entries_info');
const codigosNaLista = (page) => page.locator('#resources tbody tr td:first-child');

// A URL com filtro é o caso do card: quem chega por link salvo ou compartilhado cai aqui.
function urlComFiltros(filtros) {
  const query = Object.entries(filtros)
    .map(([campo, valor]) => `filter%5B${campo}%5D=${encodeURIComponent(valor)}`)
    .join('&');

  return `${LISTAGEM}?${query}`;
}

async function totalNaListagem(page) {
  const texto = await infoPaginacao(page).textContent();
  const total = texto.match(/de (\d+) no total/);

  expect(total, `paginador fora do formato esperado: ${texto}`).not.toBeNull();

  return Number(total[1]);
}

async function codigosRenderizados(page) {
  const codigos = await codigosNaLista(page).allTextContents();

  expect(codigos.length).toBeGreaterThan(0);

  return codigos.map((codigo) => codigo.trim());
}

test.describe('CT-01: filtros da URL no formulário', () => {
  test('exibe o código e a etapa da URL e filtra a lista', async ({ page }) => {
    await page.goto(urlComFiltros({ by_step: 'elementary_school', by_code: 'EF01' }));

    await expect(campoCodigo(page)).toHaveValue('EF01');
    await expect(campoEtapa(page)).toHaveValue('elementary_school');

    const codigos = await codigosRenderizados(page);
    codigos.forEach((codigo) => expect(codigo).toMatch(/^EF01/));
  });
});

test.describe('CT-02: etapa e série escolhidas dentro do select2', () => {
  test('desenha o rótulo do valor da URL no lugar do placeholder', async ({ page }) => {
    await page.goto(urlComFiltros({ by_step: 'elementary_school', by_grade: 'first_year' }));

    await expect(etapaEscolhida(page)).toHaveText('Ensino fundamental');
    await expect(serieEscolhida(page)).toHaveText('1º ano');
  });
});

test.describe('CT-03: nova busca mantém os filtros da URL', () => {
  test('reenvia código e etapa junto com a descrição digitada', async ({ page }) => {
    await page.goto(urlComFiltros({ by_description: 'corpo' }));
    const totalSemFiltroDeCodigo = await totalNaListagem(page);

    await page.goto(urlComFiltros({ by_step: 'elementary_school', by_code: 'EF01' }));

    const busca = page.waitForRequest((requisicao) => {
      if (!requisicao.url().includes(LISTAGEM)) {
        return false;
      }

      return new URL(requisicao.url()).searchParams.get('filter[by_description]') === 'corpo';
    });

    await campoDescricao(page).pressSequentially('corpo', { delay: 50 });

    const parametros = new URL((await busca).url()).searchParams;
    expect(parametros.get('filter[by_code]')).toBe('EF01');
    expect(parametros.get('filter[by_step]')).toBe('elementary_school');

    await expect.poll(() => totalNaListagem(page)).toBeLessThan(totalSemFiltroDeCodigo);

    await expect(campoCodigo(page)).toHaveValue('EF01');
    await expect(campoEtapa(page)).toHaveValue('elementary_school');
    await expect(campoDescricao(page)).toHaveValue('corpo');

    const codigos = await codigosRenderizados(page);
    codigos.forEach((codigo) => expect(codigo).toMatch(/^EF01/));
  });
});

test.describe('CT-04: sem filtro na URL', () => {
  test('abre o formulário vazio e com o placeholder no select2', async ({ page }) => {
    await page.goto(LISTAGEM);

    await expect(campoCodigo(page)).toHaveValue('');
    await expect(campoDescricao(page)).toHaveValue('');
    await expect(campoEtapa(page)).toHaveValue('');
    await expect(campoSerie(page)).toHaveValue('');
    await expect(etapaEscolhida(page)).toHaveText('Filtrar etapa');
    await expect(codigosNaLista(page).first()).toBeVisible();
  });
});
