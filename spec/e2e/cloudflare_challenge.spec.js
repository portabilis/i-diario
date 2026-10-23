const { test, expect } = require('@playwright/test');

// O desafio da Cloudflare não se reproduz no ambiente local: quem o injeta aqui é a interceptação
// de rede do Playwright, com a mesma assinatura que a Cloudflare usa (403, header `cf-mitigated` e
// corpo HTML com marca do desafio). O que estes testes exercitam é a reação do front a essa resposta.
const CORPO_DO_DESAFIO =
  '<html><head><title>Just a moment...</title></head>' +
  '<body><script src="/cdn-cgi/challenge-platform/h/b/orchestrate/chl_page/v1"></script>' +
  '<script>window._cf_chl_opt = { cvId: "3" };</script></body></html>';

const DIARIO_NOVO = '/diario-de-observacoes/novo';
const ANOS_LETIVOS = '**/current_role/available_school_years*';
const DISCIPLINAS = '**/disciplinas.json*';

const MENSAGEM_RECARREGANDO = 'Verificação de segurança necessária. Recarregando a página…';
const MENSAGEM_BLOQUEADA = 'Verificação de segurança necessária. Recarregue a página para continuar.';
const ERRO_DISCIPLINAS = 'Ocorreu um erro ao buscar as disciplinas da turma selecionada.';

const DESAFIO = {
  status: 403,
  headers: { 'cf-mitigated': 'challenge', 'content-type': 'text/html; charset=UTF-8' },
  body: CORPO_DO_DESAFIO
};

const flash = (page) => page.locator('#flash-messages');

// Conta navegações da moldura principal. Registrado depois da carga inicial, o contador mede só a
// recarga do módulo — é o oráculo de "a página recarregou" sem depender da mensagem, que a recarga
// substitui.
function contarNavegacoes(page) {
  let navegacoes = 0;

  page.on('framenavigated', (frame) => {
    if (!frame.parentFrame()) navegacoes += 1;
  });

  return () => navegacoes;
}

// Desafia apenas a primeira resposta; as seguintes seguem para o servidor, que é o que permite ver
// o ciclo completo: aviso, recarga e tela utilizável.
async function desafiarApenasAPrimeira(page, padrao) {
  let chamadas = 0;

  await page.route(padrao, async (route) => {
    chamadas += 1;

    if (chamadas > 1) return route.continue();

    return route.fulfill(DESAFIO);
  });
}

async function trocarUnidade(page, unidade) {
  await page.locator('#user-info-selector').click();
  await page.locator('#current-unity-container .multiselect__select').click();
  await page.locator('#current-unity-container .multiselect__option', { hasText: unidade }).click();
}

test.describe('Desafio da Cloudflare nas requisições AJAX', () => {
  test.describe('Desafio detectado', () => {
    test('CT-01: desafio numa requisição axios avisa e recarrega a página', async ({ page }) => {
      await page.goto('/');
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      const navegacoes = contarNavegacoes(page);
      await desafiarApenasAPrimeira(page, ANOS_LETIVOS);

      await trocarUnidade(page, 'Escola Marvel');

      await expect(flash(page)).toContainText(MENSAGEM_RECARREGANDO);
      await expect.poll(navegacoes, { message: 'a página deveria recarregar uma vez' }).toBe(1);
      await expect(page).toHaveURL(/\/$/);
    });

    test('CT-02: desafio numa requisição jQuery avisa e recarrega a página', async ({ page }) => {
      await page.goto(DIARIO_NOVO);
      await expect(page.locator('#observation_diary_records_form')).toBeVisible({ timeout: 15000 });

      const navegacoes = contarNavegacoes(page);
      await desafiarApenasAPrimeira(page, DISCIPLINAS);

      await page.reload();

      await expect(flash(page)).toContainText(MENSAGEM_RECARREGANDO);
      await expect.poll(navegacoes, { message: 'a recarga explícita mais a do módulo' }).toBe(2);
    });

    test('CT-03: desafio repetido após a recarga não recarrega de novo', async ({ page }) => {
      await page.goto(DIARIO_NOVO);
      await expect(page.locator('#observation_diary_records_form')).toBeVisible({ timeout: 15000 });

      const navegacoes = contarNavegacoes(page);
      await page.route(DISCIPLINAS, (route) => route.fulfill(DESAFIO));

      await page.reload();

      await expect(flash(page)).toContainText(MENSAGEM_RECARREGANDO);
      await expect.poll(navegacoes, { message: 'a recarga do módulo acontece uma vez' }).toBe(2);
      await expect(flash(page)).toContainText(MENSAGEM_BLOQUEADA);

      // Espera maior que o atraso de recarga do módulo (1,5 s) para provar que não houve uma terceira.
      await page.waitForTimeout(3000);
      expect(navegacoes(), 'a página não deveria recarregar de novo').toBe(2);
    });

    test('CT-08: sem sessionStorage o desafio só avisa e não recarrega', async ({ page }) => {
      // Reproduz o navegador que bloqueia o armazenamento do site: o acesso ao sessionStorage lança.
      await page.addInitScript(() => {
        Object.defineProperty(window, 'sessionStorage', {
          configurable: true,
          get() {
            throw new DOMException('The operation is insecure.', 'SecurityError');
          }
        });
      });

      await page.goto(DIARIO_NOVO);
      await expect(page.locator('#observation_diary_records_form')).toBeVisible({ timeout: 15000 });

      const navegacoes = contarNavegacoes(page);
      await page.route(DISCIPLINAS, (route) => route.fulfill(DESAFIO));

      await page.reload();

      await expect(flash(page)).toContainText(MENSAGEM_BLOQUEADA);
      await page.waitForTimeout(3000);
      expect(navegacoes(), 'sem sessionStorage a página não pode recarregar sozinha').toBe(1);
      await expect(flash(page)).not.toContainText(MENSAGEM_RECARREGANDO);
    });
  });

  test.describe('403 legítimo do app', () => {
    test('CT-04: 403 em JSON não recarrega e mantém o aviso da tela', async ({ page }) => {
      await page.goto(DIARIO_NOVO);
      await expect(page.locator('#observation_diary_records_form')).toBeVisible({ timeout: 15000 });

      const navegacoes = contarNavegacoes(page);
      await page.route(DISCIPLINAS, (route) =>
        route.fulfill({
          status: 403,
          headers: { 'content-type': 'application/json; charset=UTF-8' },
          body: JSON.stringify({ error: 'sem permissao' })
        })
      );

      await page.reload();

      await expect(flash(page)).toContainText(ERRO_DISCIPLINAS);
      await page.waitForTimeout(3000);
      expect(navegacoes(), 'um 403 do app não pode virar recarga').toBe(1);
    });

    test('CT-05: 403 em HTML vazio não recarrega', async ({ page }) => {
      await page.goto(DIARIO_NOVO);
      await expect(page.locator('#observation_diary_records_form')).toBeVisible({ timeout: 15000 });

      const navegacoes = contarNavegacoes(page);
      await page.route(DISCIPLINAS, (route) =>
        route.fulfill({ status: 403, headers: { 'content-type': 'text/html; charset=UTF-8' }, body: '' })
      );

      await page.reload();

      await expect(flash(page)).toContainText(ERRO_DISCIPLINAS);
      await page.waitForTimeout(3000);
      expect(navegacoes(), '403 em HTML vazio não pode virar recarga').toBe(1);
    });
  });

  test.describe('Sem desafio', () => {
    test('CT-06: a troca de unidade continua carregando os anos letivos', async ({ page }) => {
      await page.goto('/');
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      const resposta = page.waitForResponse((response) => response.url().includes('available_school_years'));
      await trocarUnidade(page, 'Escola Marvel');

      const anosLetivos = await resposta;
      expect(anosLetivos.status()).toBe(200);

      const anos = (await anosLetivos.json()).school_years.map((ano) => String(ano.name));
      expect(anos.length).toBeGreaterThan(0);

      await page.locator('#current-school-year-container .multiselect__select').click();
      const opcoes = await page.locator('#current-school-year-container .multiselect__option').allInnerTexts();

      anos.forEach((ano) => expect(opcoes).toContain(ano));
    });

    test('CT-07: o Diário de observações continua carregando as disciplinas', async ({ page }) => {
      await page.goto(DIARIO_NOVO);
      await expect(page.locator('#observation_diary_records_form')).toBeVisible({ timeout: 15000 });

      // O select começa vazio: a disciplina só aparece pelo success da requisição jQuery.
      const disciplinaCarregada = () =>
        page.evaluate(() => {
          try {
            const data = window.jQuery('#observation_diary_record_discipline_id').select2('data');

            return data && data.text ? data.text : null;
          } catch (error) {
            return null;
          }
        });

      await expect.poll(disciplinaCarregada, { message: 'a disciplina deveria vir da requisição AJAX' }).toBeTruthy();
    });
  });
});
