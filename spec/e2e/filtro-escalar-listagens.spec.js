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

// Listagens de planos e de registros de conteúdo, mais o PEI: cada uma monta o próprio
// filtro a partir de `params[:filter]` e lê as chaves do hash direto.
const LISTAGENS_DE_PLANOS = [
  { caminho: '/registros-de-conteudos-por-disciplina', titulo: 'Registros de conteúdos por disciplina' },
  { caminho: '/planos-de-aulas-por-disciplina', titulo: 'Planos de aula por disciplina' },
  { caminho: '/planos-de-ensino-por-disciplina', titulo: 'Planos de ensino por disciplina' },
  {
    caminho: '/registros-de-conteudos-por-areas-de-conhecimento',
    titulo: 'Registros de conteúdos por áreas de conhecimento'
  },
  { caminho: '/planos-de-aula-por-areas-de-conhecimento', titulo: 'Planos de aula por áreas de conhecimento' },
  { caminho: '/planos-de-ensino-por-areas-de-conhecimento', titulo: 'Planos de ensino por áreas de conhecimento' },
  { caminho: '/planos-educacionais-individualizados', titulo: 'Plano Educacional Individualizado' }
];

// `table#resources` é a tabela de registros da listagem: não existe na tela inicial.
// É ela que separa a listagem aberta do redirect e da página de exceção, e o texto
// dela é o que compara "sem filtro" com "filtro descartado".
const LISTA = 'table#resources';
// O rodapé da paginação e o corpo da tabela são a parte da listagem que depende da
// consulta: é o que distingue "os mesmos registros" de "tela que só abriu".
const PAGINACAO = '#page_entries_info';
const CORPO = '#resources-tbody';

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

// Resumo do que a consulta devolveu: quantos registros e quais linhas.
async function resumoDaListagem(page, url) {
  await abrirListagem(page, url);
  await expect(page.locator(PAGINACAO)).toBeVisible();

  const normalizar = async (seletor) => (await page.locator(seletor).innerText()).replace(/\s+/g, ' ').trim();

  return { paginacao: await normalizar(PAGINACAO), linhas: await normalizar(CORPO) };
}

// A busca de notas é consumida pelo JavaScript da tela e responde só JSON: o oráculo é
// o corpo da resposta, não a página.
async function corpoJson(page, url) {
  const resposta = await page.goto(url, { timeout: 15000 });

  expect(resposta.status()).toBe(200);

  return JSON.parse(await resposta.text());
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

test.describe('CT-09: filtro escalar abre as listagens de planos, registros e PEI sem filtro', () => {
  for (const listagem of LISTAGENS_DE_PLANOS) {
    test(`${listagem.titulo} (${listagem.caminho})`, async ({ page }) => {
      const semFiltro = await resumoDaListagem(page, listagem.caminho);
      const comEscalar = await resumoDaListagem(page, `${listagem.caminho}?filter=abc`);

      await expect(page).toHaveURL(new RegExp(`${escapar(listagem.caminho)}\\?filter=abc$`));
      await expect(page).toHaveTitle(listagem.titulo);
      expect(semFiltro.paginacao).toContain('no total');
      expect(comEscalar).toEqual(semFiltro);
    });
  }
});

test.describe('CT-10: filtro escalar abre a listagem de objetivos de aprendizagem sem filtro', () => {
  const LISTAGEM = '/objetivos-de-aprendizagem-e-habilidades';

  test('a listagem traz os mesmos registros de quando não há filtro', async ({ page }) => {
    const semFiltro = await resumoDaListagem(page, LISTAGEM);
    const comEscalar = await resumoDaListagem(page, `${LISTAGEM}?filter=abc`);

    await expect(page).toHaveURL(new RegExp(`${escapar(LISTAGEM)}\\?filter=abc$`));
    await expect(page).toHaveTitle('Objetivos de aprendizagem e habilidades');
    // A listagem pagina de dez em dez: um total maior que a página prova que o filtro
    // descartado não deixou a consulta com o recorte da paginação.
    const total = Number((semFiltro.paginacao.match(/de (\d+) no total/) || [])[1]);
    expect(total).toBeGreaterThan(10);
    expect(comEscalar).toEqual(semFiltro);
  });
});

test.describe('CT-11: filtro e busca escalares abrem o acompanhamento pedagógico no período padrão', () => {
  const TELA = '/acompanhamento-pedagogico';
  const CAMPO_INICIO = '#search_start_date';
  const CAMPO_FIM = '#search_end_date';
  const CAMPO_DIAS = '#school_days';

  async function periodoExibido(page, url) {
    await page.goto(url);
    await expect(page.locator(CAMPO_INICIO)).toBeVisible({ timeout: 15000 });

    return {
      inicio: await page.locator(CAMPO_INICIO).inputValue(),
      fim: await page.locator(CAMPO_FIM).inputValue(),
      dias: await page.locator(CAMPO_DIAS).inputValue()
    };
  }

  test('o painel abre com o período do calendário letivo e os gráficos', async ({ page }) => {
    const padrao = await periodoExibido(page, TELA);
    const comEscalares = await periodoExibido(page, `${TELA}?filter=abc&search=abc`);

    await expect(page).toHaveURL(new RegExp(`${escapar(TELA)}\\?filter=abc&search=abc$`));
    await expect(page).toHaveTitle('Acompanhamento pedagógico');
    expect(padrao.inicio).not.toBe('');
    expect(comEscalares).toEqual(padrao);
    await expect(page.locator('#frequency_chart')).toBeVisible();
    await expect(page.locator('#content_record_chart')).toBeVisible();
  });
});

test.describe('CT-12: filtro escalar não derruba a busca de notas', () => {
  const BUSCA_DE_NOTAS = '/diario-de-avaliacoes/busca.json';
  const ids = (notas) => notas.map((nota) => nota.id).sort((a, b) => a - b);

  test('a rota devolve as mesmas notas de quando não há filtro', async ({ page }) => {
    const semFiltro = await corpoJson(page, BUSCA_DE_NOTAS);
    const comEscalar = await corpoJson(page, `${BUSCA_DE_NOTAS}?filter=abc`);

    expect(semFiltro.daily_notes.length).toBeGreaterThan(0);
    expect(ids(comEscalar.daily_notes)).toEqual(ids(semFiltro.daily_notes));
  });
});
