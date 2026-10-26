const { test, expect } = require('@playwright/test');

// Oráculo: a resposta e a tela que o navegador recebe. O período da frequência em lote chega pela
// URL, e quem abre a tela por link direto, favorito, recarregamento ou pelo link do e-mail de
// confirmação pode chegar sem ele, ou com uma data que não existe no calendário. Com o defeito a
// conversão da data estoura na montagem da tela e a resposta é a página de exceção do Rails, sem
// formulário; com o conserto a navegação termina no formulário da frequência em lote, com o aviso
// de que o período precisa ser informado.
//
// O cenário não passa pelo formulário de escolha: navega direto para a rota que monta a tabela,
// que é por onde o link sem o período chega.

const TELA_DO_FORMULARIO = '/frequencia-em-lote/novo';
const TELA_DO_PERIODO = '/frequencia-em-lote/create_or_update_multiple';
const AVISO_DO_PERIODO = 'Informe uma data inicial e uma data final válidas para lançar a frequência em lote.';

// Dia letivo da turma do perfil na base de demonstração: segunda-feira, dentro da terceira etapa
// do calendário do ano letivo e com frequência já gravada.
const DIA_LETIVO = '17/08/2026';

// Data que não existe no calendário: junho não tem dia 31.
const DIA_INEXISTENTE = '31/06/2026';

// A turma e a disciplina saem do próprio formulário, que abre com o perfil da sessão nos campos
// ocultos do select2: o cenário não depende de id fixo da base de demonstração. A leitura é feita
// uma vez, antes dos cenários, para que cada um navegue só para a rota do período.
let perfil = {};

test.beforeAll(async ({ browser }) => {
  const page = await browser.newPage();

  await page.goto(TELA_DO_FORMULARIO);

  perfil = {
    classroom: await page.locator('#frequency_in_batch_form_classroom_id').inputValue(),
    discipline: await page.locator('#frequency_in_batch_form_discipline_id').inputValue()
  };

  await page.close();
});

function urlDoPeriodo(periodo) {
  const query = new URLSearchParams();

  Object.entries(periodo).forEach(([campo, valor]) => query.set(campo, valor));
  query.set('classroom_id', perfil.classroom);
  query.set('discipline_id', perfil.discipline);

  return `${TELA_DO_PERIODO}?${query.toString()}`;
}

async function abrirComPeriodo(page, periodo) {
  const resposta = await page.goto(urlDoPeriodo(periodo));

  // A navegação segue o redirect, então o status é o da tela final. Sem o conserto é a página de
  // exceção do Rails que responde.
  expect(resposta.status()).toBe(200);
}

async function esperarFormularioComAviso(page) {
  await expect(page).toHaveURL(new RegExp(`${TELA_DO_FORMULARIO}$`));
  await expect(page).toHaveTitle('Frequência em lote');
  await expect(page.locator('#flash-messages .alert-danger')).toContainText(AVISO_DO_PERIODO);
  await expect(page.locator('#frequency_in_batch_form_start_date')).toBeVisible();
}

test.describe('frequência em lote aberta sem o período', () => {
  test('CT-01: sem as datas volta ao formulário com o aviso do período', async ({ page }) => {
    await abrirComPeriodo(page, {});

    await esperarFormularioComAviso(page);
  });

  test('CT-02: só com a data inicial volta ao formulário com o aviso do período', async ({ page }) => {
    await abrirComPeriodo(page, { start_date: DIA_LETIVO });

    await esperarFormularioComAviso(page);
  });

  test('CT-03: com data inexistente volta ao formulário com o aviso do período', async ({ page }) => {
    await abrirComPeriodo(page, { start_date: DIA_LETIVO, end_date: DIA_INEXISTENTE });

    await esperarFormularioComAviso(page);
  });
});

test.describe('frequência em lote com período válido', () => {
  test('CT-04: a tela de lançamento abre com a tabela da turma e sem aviso do período', async ({ page }) => {
    await abrirComPeriodo(page, { start_date: DIA_LETIVO, end_date: DIA_LETIVO });

    await expect(page).toHaveURL(new RegExp(`${TELA_DO_PERIODO}\\?`));
    await expect(page).toHaveTitle('Frequência em lote');
    await expect(page.locator('#frequency-batch-form tbody tr').first()).toBeVisible();
    await expect(page.locator('#flash-messages .alert-danger')).toHaveCount(0);
  });
});
