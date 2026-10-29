const { test, expect } = require('@playwright/test');

// O campo "Filtrar data" da listagem do diário de recuperações da menor nota envia a data no
// formato da tela (dd/mm/aaaa) e o filtro a compara com a data do lançamento, a mesma da coluna
// "Data". O oráculo é a requisição que o formulário faz: o nome do filtro e o status da resposta.
// A listagem da base de demonstração não tem lançamentos, então o corpo da tabela fica igual
// antes e depois da busca e não distingue nada por si só.
const LISTAGEM = '/diario-de-recuperacoes-de-avaliacoes-da-menor-nota';
const CAMPO_DATA = 'Filtrar data';
const TABELA = 'table#resources';
const CORPO = '#resources-tbody';
const ROTULO_SEM_REGISTROS = 'Nenhum registro encontrado';

const campoTemData = (page) => page.getByPlaceholder(CAMPO_DATA);

// O campo é mascarado (dd/mm/aaaa) e o jQuery UI abre o datepicker no foco. Digitar só os
// dígitos deixa a máscara montar a data, e o `keyup` do campo dispara a busca do formulário
// depois de um debounce de 1 s. `fill` não serve: ele troca o valor sem passar pelo teclado,
// e a listagem não refaz a consulta.
async function digitarData(page, data) {
  const campo = campoTemData(page);

  await campo.click();
  await campo.pressSequentially(data.replace(/\//g, ''));
  await expect(campo).toHaveValue(data);
}

const listagemRenderizada = async (page) => {
  await expect(page.locator(TABELA)).toBeVisible({ timeout: 15000 });
  await expect(page.locator(CORPO)).toContainText(ROTULO_SEM_REGISTROS);
};

// As listagens recarregam o corpo da tabela por AJAX, sem trocar a URL da página: a busca
// responde `.js` e reescreve o `#resources-tbody`. Sem observar a resposta, a tela fica igual
// com a busca vazia e com o erro do servidor.
const buscaDoFiltro = (page) =>
  page.waitForResponse(
    (resposta) =>
      resposta.request().method() === 'GET' &&
      resposta.url().includes(LISTAGEM) &&
      resposta.url().includes('filter%5Bby_'),
    { timeout: 30000 }
  );

const filtroDaUrl = (resposta, nome) => new URL(resposta.url()).searchParams.get(`filter[${nome}]`);

test.describe('CT-01: filtro de data da listagem pela tela responde a lista, sem erro', () => {
  test('dia maior que 12 é aceito e a busca responde 200', async ({ page }) => {
    await page.goto(LISTAGEM);
    await listagemRenderizada(page);

    const respostaPromise = buscaDoFiltro(page);
    await digitarData(page, '13/10/2026');
    const resposta = await respostaPromise;
    await listagemRenderizada(page);

    expect(resposta.status()).toBe(200);
    expect(filtroDaUrl(resposta, 'by_recorded_at')).toBe('13/10/2026');
  });
});

test.describe('CT-02: data válida na URL é aceita pela listagem e volta no campo', () => {
  test('o campo mostra a data que a listagem recebeu', async ({ page }) => {
    const resposta = await page.goto(`${LISTAGEM}?filter%5Bby_recorded_at%5D=13%2F10%2F2026`);

    expect(resposta.status()).toBe(200);
    await listagemRenderizada(page);
    await expect(campoTemData(page)).toHaveValue('13/10/2026');
  });
});

test.describe('CT-03: data inexistente no filtro não derruba a listagem', () => {
  test('a tela abre vazia, com a data recusada preservada no campo', async ({ page }) => {
    const resposta = await page.goto(`${LISTAGEM}?filter%5Bby_recorded_at%5D=31%2F02%2F2026`);

    expect(resposta.status()).toBe(200);
    await listagemRenderizada(page);
    await expect(campoTemData(page)).toHaveValue('31/02/2026');
  });
});
