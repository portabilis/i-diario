const { test, expect } = require('@playwright/test');

// Oráculo: o HTML que o navegador recebe. Com o defeito o render estoura em `start_at` de nil e
// a resposta é a página de exceção do Rails (500); com o conserto a resposta é 200 com o item
// "Por etapa" desabilitado e o motivo escrito, e "Por mês" continua um link para o relatório.
//
// A chamada gravada fora de qualquer etapa do calendário é a da Pré I de 2024: a etapa foi
// redefinida depois do lançamento e 07/02/2024 ficou sem etapa. Essa turma não é a do perfil do
// usuário do `.env.e2e`, e o diário de frequência recusa turma diferente da do perfil, então o
// arquivo troca o perfil no começo e devolve o que encontrou no fim, inclusive quando a asserção
// falha. O perfil é coluna de users no banco, não de sessão: enquanto o arquivo roda, toda
// requisição do usuário atende com a turma trocada, e por isso ele se declara serial e pede
// rodada isolada (`npx playwright test spec/e2e/frequencia-impressao-por-etapa-sem-etapa.spec.js`).
//
// A chamada em lote fica na turma do próprio perfil: o menu Imprimir dela só existe para turma
// com quadro de aulas, e a única turma da base demo com quadro de aulas e sem etapa para uma
// chamada gravada não existe. O ramo sem etapa dessa tela está coberto pelo spec do controller
// da chamada em lote, que renderiza a view com `render_views`.

const TELA_DA_CHAMADA = '/diario-de-frequencia/edit_multiple';
const TELA_DA_CHAMADA_EM_LOTE = '/frequencia-em-lote/create_or_update_multiple';
const MOTIVO_SEM_ETAPA = 'Por etapa (a data não pertence a nenhuma etapa do calendário)';

// Chamada de 07/02/2024 da Pré I, disciplina 1, aulas 1 a 4: fora de todas as etapas do
// calendário da turma (a primeira começa em 10/02/2024).
const CHAMADA_SEM_ETAPA = { data: '07/02/2024', disciplina: '1', periodo: '1', aulas: ['1', '2', '3', '4'] };

// Chamada de 18/03/2024 da Pré I, disciplina 1, aulas 3 e 4: dentro da primeira etapa
// (10/02/2024 a 14/04/2024).
const CHAMADA_COM_ETAPA = { data: '18/03/2024', disciplina: '1', periodo: '4', aulas: ['3', '4'] };

// Chamada em lote de 17/08/2026 da turma do próprio usuário do `.env.e2e` (6º Ano 1 - M, 2026),
// segunda-feira com aula da disciplina do perfil e frequência já gravada: o menu Imprimir aparece
// e a data cai na terceira etapa (01/07/2026 a 30/12/2026).
const CHAMADA_EM_LOTE_COM_ETAPA = {
  data: '2026-08-17',
  classroom: '136',
  disciplina: '6',
  periodo: '1',
  inicioDaEtapa: '01/07/2026',
  fimDaEtapa: '30/12/2026'
};

const PERFIL_DA_CHAMADA = {
  unity: 'Creche um lugar ao Sol',
  year: '2024',
  classroom: 'Pré I',
  teacher: 'Jan Kratos',
  discipline: 'Aceita alimentos diversificados.'
};

const CAMPOS_DO_PERFIL = [
  ['unity', 'current-unity-container'],
  ['year', 'current-school-year-container'],
  ['classroom', 'current-classroom-container'],
  ['teacher', 'current-teacher-container'],
  ['discipline', 'current-discipline-container']
];

function urlDaChamada({ data, disciplina, periodo, aulas }) {
  const query = new URLSearchParams();

  query.set('daily_frequency[unity_id]', '3');
  query.set('daily_frequency[classroom_id]', '62');
  query.set('daily_frequency[frequency_date]', data);
  query.set('daily_frequency[discipline_id]', disciplina);
  query.set('daily_frequency[period]', periodo);
  aulas.forEach((aula) => query.append('class_numbers[]', aula));

  return `${TELA_DA_CHAMADA}?${query.toString()}`;
}

function urlDaChamadaEmLote({ data, classroom, disciplina, periodo }) {
  const query = new URLSearchParams();

  query.set('start_date', data);
  query.set('end_date', data);
  query.set('classroom_id', classroom);
  query.set('discipline_id', disciplina);
  query.set('period', periodo);

  return `${TELA_DA_CHAMADA_EM_LOTE}?${query.toString()}`;
}

async function abrirSeletorDePerfil(page) {
  const painel = page.locator('#current-role-selector');

  if (!(await painel.isVisible())) {
    await page.locator('#user-info-selector').dispatchEvent('click');
  }

  await expect(painel).toBeVisible();
}

async function rotuloEscolhido(page, container) {
  const rotulo = page.locator(`#${container} .multiselect__single`);

  if (!(await rotulo.count())) return '';

  return (await rotulo.innerText()).trim();
}

// Lê o perfil que a sessão do `.env.e2e` tem agora, para devolver exatamente ele no fim em vez de
// um perfil fixo no código.
async function lerPerfilAtual(page) {
  await page.goto('/conta/editar');
  await abrirSeletorDePerfil(page);

  const perfil = {};

  for (const [campo, container] of CAMPOS_DO_PERFIL) {
    perfil[campo] = await rotuloEscolhido(page, container);
  }

  return perfil;
}

// Cada seleção recarrega as opções do campo seguinte, então a escolha só termina quando o campo
// mostra o rótulo escolhido. Enquanto as opções recarregam o campo fica desabilitado e o clique
// não abre a lista, por isso a abertura é tentada de novo.
async function escolher(page, container, rotulo) {
  const campo = page.locator(`#${container} .multiselect`);
  const opcao = page.locator(`#${container} .multiselect__option`, { hasText: rotulo }).first();

  await expect(campo).not.toHaveClass(/multiselect--disabled/, { timeout: 30000 });

  for (let tentativa = 0; tentativa < 5; tentativa += 1) {
    if (await opcao.isVisible()) break;

    await campo.click();
    await page.waitForTimeout(300);
  }

  await expect(opcao).toBeVisible();
  await opcao.click();
  await expect(page.locator(`#${container} .multiselect__single`)).toHaveText(rotulo);
}

async function trocarPerfil(page, perfil) {
  await page.goto('/conta/editar');
  await abrirSeletorDePerfil(page);

  // Mudar a unidade zera ano, turma e professor; mudar o ano zera turma e professor.
  for (const [campo, container] of CAMPOS_DO_PERFIL) {
    if (perfil[campo]) await escolher(page, container, perfil[campo]);
  }

  await Promise.all([
    page.waitForNavigation(),
    page.locator('#user-role-form .role-selector button').click()
  ]);

  await abrirSeletorDePerfil(page);

  for (const [campo, container] of CAMPOS_DO_PERFIL) {
    if (perfil[campo]) await expect(page.locator(`#${container} .multiselect__single`)).toHaveText(perfil[campo]);
  }
}

async function abrirMenuImprimir(page) {
  await page.getByRole('button', { name: 'Imprimir' }).click();
  await expect(page.locator('.dropdown-menu li').first()).toBeVisible();
}

// A troca de perfil passa por cinco seleções encadeadas e dois envios de formulário, e o teto
// padrão do arquivo de configuração não cabe. Serial porque os casos do primeiro bloco dependem
// do mesmo perfil trocado e o do segundo depende da devolução dele.
test.describe.configure({ mode: 'serial', timeout: 240000 });

test.describe('chamada gravada fora de qualquer etapa', () => {
  let perfilDoUsuario;

  test.beforeAll(async ({ browser }) => {
    const page = await browser.newPage();

    perfilDoUsuario = await lerPerfilAtual(page);
    await page.close();
  });

  test.afterAll(async ({ browser }) => {
    const page = await browser.newPage();

    await trocarPerfil(page, perfilDoUsuario);
    await page.close();
  });

  test.beforeEach(async ({ page }) => {
    await trocarPerfil(page, PERFIL_DA_CHAMADA);
  });

  test('CT-01: o diário de frequência abre com o item Por etapa desabilitado e o motivo', async ({ page }) => {
    const resposta = await page.goto(urlDaChamada(CHAMADA_SEM_ETAPA));

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle('Diário de frequência');

    await abrirMenuImprimir(page);

    const itemSemEtapa = page.locator('.dropdown-menu li.disabled', { hasText: MOTIVO_SEM_ETAPA });

    await expect(itemSemEtapa).toBeVisible();
    await expect(itemSemEtapa.locator('a')).not.toHaveAttribute('href');

    const linkPorMes = page.locator('.dropdown-menu li', { hasText: 'Por mês' }).locator('a');
    const href = decodeURIComponent(await linkPorMes.getAttribute('href'));

    expect(href).toContain('start_at]=01/02/2024');
    expect(href).toContain('end_at]=29/02/2024');
  });

  test('CT-02: com a data dentro de uma etapa, Por etapa imprime o período da etapa', async ({ page }) => {
    const resposta = await page.goto(urlDaChamada(CHAMADA_COM_ETAPA));

    expect(resposta.status()).toBe(200);

    await abrirMenuImprimir(page);

    const linkPorEtapa = page.locator('.dropdown-menu li', { hasText: 'Por etapa' }).locator('a');
    const href = decodeURIComponent(await linkPorEtapa.getAttribute('href'));

    expect(href).toContain('start_at]=10/02/2024');
    expect(href).toContain('end_at]=14/04/2024');
    await expect(page.locator('.dropdown-menu li.disabled')).toHaveCount(0);
  });
});

test.describe('chamada em lote com a data dentro de uma etapa', () => {
  test('CT-03: o menu Imprimir da chamada em lote imprime o período da etapa', async ({ page }) => {
    const resposta = await page.goto(urlDaChamadaEmLote(CHAMADA_EM_LOTE_COM_ETAPA));

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle('Frequência em lote');

    await abrirMenuImprimir(page);

    const linkPorEtapa = page.locator('.dropdown-menu li', { hasText: 'Por etapa' }).locator('a');
    const href = decodeURIComponent(await linkPorEtapa.getAttribute('href'));

    expect(href).toContain(`start_at]=${CHAMADA_EM_LOTE_COM_ETAPA.inicioDaEtapa}`);
    expect(href).toContain(`end_at]=${CHAMADA_EM_LOTE_COM_ETAPA.fimDaEtapa}`);
    await expect(page.locator('.dropdown-menu li.disabled')).toHaveCount(0);
  });
});
