const { test, expect } = require('@playwright/test');

// Oráculo: o documento renderizado da tela de Configurações gerais numa requisição nova ao
// servidor (depois do `PATCH` e depois de um `reload`), e não o estado que o clique deixou no
// formulário. O salvamento não devolve aviso próprio: o que prova a gravação é o campo voltar no
// estado escolhido quando o servidor redesenha a tela.
//
// O estado inicial do parâmetro é lido da tela no `beforeAll`, não presumido: na base demo ele
// nasce desligado, mas um run interrompido pode tê-lo deixado ligado, e o valor lido é o que o
// `afterAll` devolve no fim, inclusive quando um cenário falha.
//
// A coluna que o parâmetro liga é impressa no PDF do Registro de frequência, que este ambiente não
// gera: o `POST` do relatório responde 500 com `ArgumentError (must pass :url)` em
// `app/services/report_generator.rb:20`, porque não há serviço de renderização configurado
// (`Rails.application.secrets.report_html_url` é nulo). O CT-04 fica em `test.fixme` e o cálculo
// está coberto pelos specs do service, do paginador e da view do relatório.

const TELA_DE_CONFIGURACAO = '/configuracoes-gerais/editar';
const CAMPO_TOTAL_DE_FALTAS = '#general_configuration_show_total_absences_on_attendance_record_report';
const ROTULO_TOTAL_DE_FALTAS =
  'Exibir o total de faltas do período na última página do Registro de frequência';
const RENDER_TIMEOUT = 15000;

const campoTotalDeFaltas = (page) => page.locator(CAMPO_TOTAL_DE_FALTAS);

// O input do checkbox é escondido por CSS; quem recebe o clique é o `<i>` do próprio label.
const alcaDoTotalDeFaltas = (page) => page.locator(`label.checkbox:has(${CAMPO_TOTAL_DE_FALTAS}) i`);

async function abrirConfiguracoesGerais(page) {
  await page.goto(TELA_DE_CONFIGURACAO);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: RENDER_TIMEOUT });
  await expect(campoTotalDeFaltas(page)).toBeAttached({ timeout: RENDER_TIMEOUT });
}

async function salvarConfiguracoesGerais(page) {
  await page.getByRole('button', { name: 'Salvar' }).click();
  await page.waitForLoadState('load');
  await expect(page).toHaveURL(new RegExp(`${TELA_DE_CONFIGURACAO}$`));
}

// Grava o parâmetro pela tela e confere no documento que o servidor devolve, primeiro depois do
// salvamento e depois de uma requisição nova.
async function escreverTotalDeFaltas(page, ligado) {
  await abrirConfiguracoesGerais(page);

  if ((await campoTotalDeFaltas(page).isChecked()) !== ligado) {
    await alcaDoTotalDeFaltas(page).click();
  }

  await salvarConfiguracoesGerais(page);
  await expect(campoTotalDeFaltas(page)).toBeChecked({ checked: ligado });

  await page.reload();
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: RENDER_TIMEOUT });
  await expect(campoTotalDeFaltas(page)).toBeChecked({ checked: ligado });
}

// A configuração é do tenant inteiro: o valor original volta no afterAll mesmo se um cenário falhar.
let totalDeFaltasOriginal = null;

test.beforeAll(async ({ browser }) => {
  const context = await browser.newContext({ storageState: 'spec/e2e/.auth/user.json' });
  const page = await context.newPage();

  await abrirConfiguracoesGerais(page);
  totalDeFaltasOriginal = await campoTotalDeFaltas(page).isChecked();

  await context.close();
});

test.afterAll(async ({ browser }) => {
  if (totalDeFaltasOriginal === null) {
    return;
  }

  const context = await browser.newContext({ storageState: 'spec/e2e/.auth/user.json' });
  const page = await context.newPage();

  await escreverTotalDeFaltas(page, totalDeFaltasOriginal);

  await context.close();
});

test.describe('CT-01: o parâmetro do total de faltas em Configurações gerais', () => {
  test('a tela mostra o checkbox do total de faltas com o rótulo traduzido', async ({ page }) => {
    await abrirConfiguracoesGerais(page);

    const campo = campoTotalDeFaltas(page);

    const rotulo = page.locator('label.checkbox', { hasText: ROTULO_TOTAL_DE_FALTAS });

    await expect(campo).toHaveAttribute('type', 'checkbox');
    // O nome acessível vem do label e leva junto o glifo do `<i>` que desenha o checkbox.
    await expect(campo).toHaveAccessibleName(new RegExp(ROTULO_TOTAL_DE_FALTAS));
    await expect(rotulo).toBeVisible();
    await expect(rotulo).not.toContainText('translation missing');
  });
});

test.describe('CT-02 e CT-03: gravação do parâmetro', () => {
  test('CT-02: trocar o parâmetro e salvar grava o valor escolhido', async ({ page }) => {
    await escreverTotalDeFaltas(page, !totalDeFaltasOriginal);

    await expect(campoTotalDeFaltas(page)).toBeChecked({ checked: !totalDeFaltasOriginal });
  });

  test('CT-03: devolver o parâmetro ao estado original', async ({ page }) => {
    await escreverTotalDeFaltas(page, totalDeFaltasOriginal);

    await expect(campoTotalDeFaltas(page)).toBeChecked({ checked: totalDeFaltasOriginal });
  });
});

test.describe('CT-04: a coluna Total de faltas no Registro de frequência', () => {
  test.fixme(
    'as páginas do último bloco trazem o total de faltas e as do primeiro bloco não',
    async () => {}
  );
});
