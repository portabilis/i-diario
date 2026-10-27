const { test, expect } = require('@playwright/test');

// Oráculo: o que a listagem do Diário de observações renderiza - o resumo da paginação
// (`#page_entries_info`), as células de `#resources-tbody` e o rótulo escolhido no filtro de
// disciplina (`#s2id_filter_by_discipline`) - mais o `data-elements` do próprio filtro, que é a
// lista de opções que o servidor manda para o select2.
//
// A listagem consulta pelos ids de disciplina da área de conhecimento da disciplina escolhida:
// numa área que agrupa descritores, a agrupadora e os descritores aparecem na tela com o nome da
// área e o lançamento pode estar gravado em qualquer uma delas. A base de demonstração não tem
// nenhuma área com descritores agrupados, então a expansão em si não tem como ser exercitada
// daqui, e este arquivo NÃO fica vermelho sem a mudança: a prova da expansão é
// `spec/controllers/observation_diary_record_controller_spec.rb`, com registro real de agrupadora
// e descritora. O que este arquivo prende é o que a expansão não pode quebrar - a disciplina do
// perfil continua sendo a do filtro, a listagem continua mostrando só os lançamentos dela, e a
// opção em branco do select continua significando "sem filtro" em vez de "nenhum lançamento".

const LISTAGEM = '/diario-de-observacoes';
const TABELA = 'table#resources';
const CORPO = '#resources-tbody';
const RESUMO = '#page_entries_info';
const FILTRO_DISCIPLINA = '#s2id_filter_by_discipline';
const CAMPO_DISCIPLINA = '#filter_by_discipline';
const SENTINELA = 'empty';
const COLUNA_DISCIPLINA = 3;

async function abrirListagem(page, url = LISTAGEM) {
  await page.goto(url);
  await expect(page.locator(TABELA)).toBeVisible({ timeout: 15000 });
}

async function resumoDaListagem(page) {
  return (await page.locator(RESUMO).innerText()).replace(/\s+/g, ' ').trim();
}

async function totalDaListagem(page) {
  const texto = await resumoDaListagem(page);
  const total = texto.match(/de ([\d.,]+) no total/);

  expect(total, `total fora do formato esperado em "${texto}"`).not.toBeNull();

  return Number(total[1].replace(/\D/g, ''));
}

async function colunaDaListagem(page, indice) {
  return page
    .locator(`${CORPO} tr`)
    .evaluateAll(
      (linhas, coluna) => linhas.filter((linha) => linha.cells.length > coluna).map((linha) => linha.cells[coluna].innerText.trim()),
      indice
    );
}

// A tabela, as linhas e o resumo da consulta: é o que distingue "o mesmo recorte" de "a tela
// apenas abriu".
async function estadoDaListagem(page) {
  return {
    resumo: await resumoDaListagem(page),
    disciplinas: await colunaDaListagem(page, COLUNA_DISCIPLINA)
  };
}

async function disciplinaDoFiltro(page) {
  return (await page.locator(`${FILTRO_DISCIPLINA} .select2-chosen`).innerText()).trim();
}

async function opcoesDoFiltro(page) {
  return page.locator(CAMPO_DISCIPLINA).evaluate((campo) => JSON.parse(campo.getAttribute('data-elements')));
}

function urlComFiltro(filtros) {
  const parametros = new URLSearchParams();

  Object.entries(filtros).forEach(([campo, valor]) => parametros.set(`filter[${campo}]`, valor));

  return `${LISTAGEM}?${parametros.toString()}`;
}

// Sem lançamento na turma do perfil, "filtro descartado" e "filtro aplicado" renderizam a mesma
// listagem vazia: o cenário não distingue nada e sai como pulado em vez de passar por engano.
const semLancamentos = async (page) =>
  test.skip(
    (await totalDaListagem(page)) === 0,
    'a turma do perfil não tem lançamentos na base de demonstração: listagem vazia não distingue filtro descartado de filtro aplicado'
  );

test.describe('Diário de observações: recorte pela disciplina do perfil', () => {
  test('CT-01: a listagem abre pela disciplina do perfil e não traz lançamento de outra', async ({ page }) => {
    await abrirListagem(page);

    const disciplina = await disciplinaDoFiltro(page);
    expect(disciplina).not.toBe('');

    const outrasDisciplinas = [...new Set(await colunaDaListagem(page, COLUNA_DISCIPLINA))].filter(
      (outra) => outra !== disciplina
    );

    // A coluna mostra o nome da área de conhecimento quando ela agrupa descritores, que é o mesmo
    // nome que o filtro exibe: a linha da agrupadora e a da descritora continuam sendo "a disciplina
    // do perfil" para quem olha a tela.
    expect(outrasDisciplinas).toEqual([]);
  });

  test('CT-02: a opção em branco do filtro de disciplina não filtra a listagem', async ({ page }) => {
    await abrirListagem(page);
    const semFiltro = await estadoDaListagem(page);

    await semLancamentos(page);

    const [primeiraOpcao] = await opcoesDoFiltro(page);
    expect(primeiraOpcao.id).toBe(SENTINELA);

    await abrirListagem(page, urlComFiltro({ by_discipline: SENTINELA }));

    expect(await estadoDaListagem(page)).toEqual(semFiltro);
  });

  test('CT-03: escolher a opção em branco no filtro mantém a listagem que estava na tela', async ({ page }) => {
    await abrirListagem(page);
    const semFiltro = await estadoDaListagem(page);

    await semLancamentos(page);

    const recarga = page.waitForResponse(
      (resposta) => resposta.request().method() === 'GET' && resposta.url().includes(LISTAGEM)
    );

    await page.locator(`${FILTRO_DISCIPLINA} a.select2-choice`).click();
    await page.locator('#select2-drop .select2-results li:first-child').click();
    await recarga;

    await expect.poll(async () => (await estadoDaListagem(page)).resumo).toBe(semFiltro.resumo);
    expect(await estadoDaListagem(page)).toEqual(semFiltro);
  });
});
