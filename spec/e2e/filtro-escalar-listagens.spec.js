const { test, expect } = require('@playwright/test');

// Cada listagem de diário monta o próprio filtro a partir de `params[:filter]`.
// O caminho vem da rota pt-BR e o título, do locale da listagem.
const LISTAGENS = [
  { caminho: '/diario-de-observacoes', titulo: 'Diário de observações' },
  { caminho: '/avaliacoes', titulo: 'Avaliações numéricas' },
  { caminho: '/diario-de-avaliacoes', titulo: 'Diário de avaliações' },
  { caminho: '/diario-de-avaliacoes-conceituais', titulo: 'Diário de avaliações conceituais' },
  { caminho: '/diario-de-avaliacoes-complementares', titulo: 'Diário de avaliações complementares' },
  { caminho: '/notas-de-transferencia', titulo: 'Notas de transferência' },
  { caminho: '/dispensa-de-avaliacoes', titulo: 'Dispensa de avaliações' },
  { caminho: '/diario-de-recuperacoes-finais', titulo: 'Diário de recuperações finais' },
  { caminho: '/diario-de-recuperacoes-de-avaliacoes', titulo: 'Diário de recuperações de avaliações' },
  {
    caminho: '/diario-de-recuperacoes-de-avaliacoes-da-menor-nota',
    titulo: 'Diário de recuperações de avaliações da menor nota'
  },
  { caminho: '/diario-de-recuperacoes-de-etapas', titulo: 'Diário de recuperações de etapas' }
];

// `table#resources` é a tabela de registros da listagem: não existe na tela inicial.
// É ela que separa a listagem aberta do redirect e da página de exceção, e o texto
// dela é o que compara "sem filtro" com "filtro descartado".
const LISTA = 'table#resources';

const escapar = (texto) => texto.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

async function abrirListagem(page, url) {
  await page.goto(url);
  await expect(page.locator(LISTA)).toBeVisible({ timeout: 15000 });
}

async function conteudoDaListagem(page, url) {
  await abrirListagem(page, url);

  const texto = await page.locator(LISTA).innerText();

  return texto.replace(/\s+/g, ' ').trim();
}

test.describe('CT-05: filtro escalar abre a listagem como se não houvesse filtro', () => {
  for (const listagem of LISTAGENS) {
    test(`${listagem.titulo} (${listagem.caminho})`, async ({ page }) => {
      await abrirListagem(page, `${listagem.caminho}?filter=abc`);

      await expect(page).toHaveURL(new RegExp(`${escapar(listagem.caminho)}\\?filter=abc$`));
      await expect(page).toHaveTitle(listagem.titulo);
    });
  }
});

test.describe('CT-06: filtro em lista abre a listagem sem filtro', () => {
  test('avaliações numéricas mostra os mesmos registros de quando não há filtro', async ({ page }) => {
    const semFiltro = await conteudoDaListagem(page, '/avaliacoes');
    const comLista = await conteudoDaListagem(page, '/avaliacoes?filter[]=abc');

    await expect(page).toHaveURL(/\/avaliacoes\?filter\[\]=abc$/);
    expect(comLista).toBe(semFiltro);
  });
});

test.describe('CT-07: filtro vazio abre a listagem sem filtro', () => {
  test('avaliações numéricas mostra os mesmos registros de quando não há filtro', async ({ page }) => {
    const semFiltro = await conteudoDaListagem(page, '/avaliacoes');
    const comVazio = await conteudoDaListagem(page, '/avaliacoes?filter=');

    await expect(page).toHaveURL(/\/avaliacoes\?filter=$/);
    expect(comVazio).toBe(semFiltro);
  });
});

test.describe('CT-08: filtro escalar não muda a listagem em relação a nenhum filtro', () => {
  const COM_REGISTROS = ['/avaliacoes', '/diario-de-avaliacoes'];

  for (const caminho of COM_REGISTROS) {
    test(`${caminho} mostra os mesmos registros com e sem o filtro escalar`, async ({ page }) => {
      const semFiltro = await conteudoDaListagem(page, caminho);
      const comEscalar = await conteudoDaListagem(page, `${caminho}?filter=abc`);

      expect(semFiltro).toContain('no total');
      expect(comEscalar).toBe(semFiltro);
    });
  }
});
