const { test, expect } = require('@playwright/test');

// Oráculo: o documento renderizado do diário de frequência. A linha do aluno em busca ativa chega
// ao navegador com a decisão do servidor (`data-ignore-student="false"`) e com o checkbox de
// presença habilitado, igual ao das demais linhas. Com o defeito o script da tela travava a linha
// pelo badge de situação, e o aluno em busca ativa aparecia com o badge e sem poder lançar
// frequência: a linha não trazia a decisão do servidor e, com a configuração geral "Tipo de
// ensino" ativa, o checkbox e a modalidade de ensino saíam desabilitados.
//
// O cenário não grava frequência: confere o estado da linha antes do salvamento. A única escrita é
// a da configuração geral "Tipo de ensino", que o próprio cenário liga e devolve ao valor
// original no fim do arquivo.
//
// A turma, a disciplina e o período saem do próprio perfil do usuário da sessão, na tela de
// abertura do diário: o diário recusa turma diferente da do perfil, e id fixo amarraria o spec a
// um perfil específico da base demo.

const TELA_DE_ABERTURA = '/diario-de-frequencia/novo';
const TELA_DA_CHAMADA = '/diario-de-frequencia/edit_multiple';
const TELA_DE_CONFIGURACAO = '/configuracoes-gerais/editar';

const CAMPO_TIPO_DE_ENSINO = '#general_configuration_type_of_teaching';
const STORAGE_STATE = 'spec/e2e/.auth/user.json';
const RENDER_TIMEOUT = 15000;

// Dia letivo de 2026 dentro da terceira etapa do calendário da turma do perfil, com a aluna em
// busca ativa em andamento desde 01/09/2026.
const DIA_LETIVO = '15/09/2026';

// Duas aulas: a modalidade de ensino da segunda aula é um campo próprio da linha, renderizado
// fora do primeiro select, e é ele que a linha travada não pode enviar.
const AULAS = ['1', '2'];

const LINHA_DO_ALUNO = 'tr.nested-fields';
const BADGE_DE_BUSCA_ATIVA = '.badge-status--active-search';
const CHECKBOX_DE_PRESENCA = '[data-id="checkbox-id"]';
const MODALIDADE_DA_PRIMEIRA_AULA = '[data-id="type_of_teaching"]';
const MODALIDADE_DAS_AULAS_SEGUINTES = '[data-id="type_of_teaching_input"]';

async function perfilDaChamada(page) {
  await page.goto(TELA_DE_ABERTURA);
  await expect(page.locator('#daily_frequency_frequency_date')).toBeVisible({ timeout: RENDER_TIMEOUT });

  const valorDe = async (campo) => page.locator(`input[name="${campo}"]`).inputValue();

  return {
    unidade: await valorDe('user[current_unity_id]'),
    turma: await valorDe('user[current_classroom_id]'),
    disciplina: await valorDe('user[current_discipline_id]'),
    periodo: await valorDe('daily_frequency[period]')
  };
}

function urlDaChamada(perfil) {
  const query = new URLSearchParams();

  query.set('daily_frequency[unity_id]', perfil.unidade);
  query.set('daily_frequency[classroom_id]', perfil.turma);
  query.set('daily_frequency[frequency_date]', DIA_LETIVO);
  query.set('daily_frequency[discipline_id]', perfil.disciplina);
  query.set('daily_frequency[period]', perfil.periodo);
  AULAS.forEach((aula) => query.append('class_numbers[]', aula));

  return `${TELA_DA_CHAMADA}?${query.toString()}`;
}

// O input do checkbox é escondido por CSS; quem recebe o clique é o `<i>` do próprio label.
const alcaDoTipoDeEnsino = (page) => page.locator(`label.checkbox:has(${CAMPO_TIPO_DE_ENSINO}) i`);
const campoTipoDeEnsino = (page) => page.locator(CAMPO_TIPO_DE_ENSINO);

async function salvarConfiguracao(page) {
  await page.getByRole('button', { name: 'Salvar' }).click();
  await page.waitForLoadState('load');
}

async function escreverTipoDeEnsino(page, ligado) {
  await page.goto(TELA_DE_CONFIGURACAO);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: RENDER_TIMEOUT });

  if ((await campoTipoDeEnsino(page).isChecked()) === ligado) {
    return;
  }

  await alcaDoTipoDeEnsino(page).click();
  await salvarConfiguracao(page);
  await expect(campoTipoDeEnsino(page)).toBeChecked({ checked: ligado });
}

// A configuração é do tenant inteiro: o valor original volta no afterAll mesmo se um cenário
// falhar, para a suíte não deixar a coluna de modalidade de ensino ligada na base.
let tipoDeEnsinoOriginal = null;

test.beforeAll(async ({ browser }) => {
  const context = await browser.newContext({ storageState: STORAGE_STATE });
  const page = await context.newPage();

  await page.goto(TELA_DE_CONFIGURACAO);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: RENDER_TIMEOUT });
  tipoDeEnsinoOriginal = await campoTipoDeEnsino(page).isChecked();
  await escreverTipoDeEnsino(page, true);

  await context.close();
});

test.afterAll(async ({ browser }) => {
  if (tipoDeEnsinoOriginal === null) {
    return;
  }

  const context = await browser.newContext({ storageState: STORAGE_STATE });
  const page = await context.newPage();

  await escreverTipoDeEnsino(page, tipoDeEnsinoOriginal);

  await context.close();
});

test.describe('CT-01: aluno em busca ativa no diário de frequência', () => {
  test('a aluna em busca ativa continua com o lançamento liberado', async ({ page }) => {
    const perfil = await perfilDaChamada(page);
    const resposta = await page.goto(urlDaChamada(perfil));

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle('Diário de frequência');

    const linhaEmBuscaAtiva = page
      .locator(LINHA_DO_ALUNO)
      .filter({ has: page.locator(BADGE_DE_BUSCA_ATIVA) });

    await expect(
      linhaEmBuscaAtiva,
      'a base precisa de um aluno em busca ativa na turma e na data do cenário'
    ).toHaveCount(1);

    await expect(linhaEmBuscaAtiva).toHaveAttribute('data-ignore-student', 'false');

    // Uma linha tem um checkbox por aula da chamada: todos acompanham a liberação da linha.
    const checkboxesDePresenca = linhaEmBuscaAtiva.locator(CHECKBOX_DE_PRESENCA);

    await expect(checkboxesDePresenca).toHaveCount(AULAS.length);

    for (const checkbox of await checkboxesDePresenca.all()) {
      await expect(checkbox).toBeEnabled();
    }

    // Com "Tipo de ensino" ligado a linha ganha as colunas de modalidade, e era nelas que o script
    // se apoiava para decidir o travamento: a modalidade da primeira aula e a das seguintes também
    // precisam sair utilizáveis para o aluno liberado.
    await expect(linhaEmBuscaAtiva.locator(MODALIDADE_DA_PRIMEIRA_AULA)).toBeEnabled();
    await expect(linhaEmBuscaAtiva.locator(MODALIDADE_DAS_AULAS_SEGUINTES)).toBeEnabled();
  });
});
