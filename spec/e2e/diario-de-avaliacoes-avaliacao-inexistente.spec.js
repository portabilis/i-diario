const { test, expect } = require('@playwright/test');

// Oráculo: o HTML que o navegador renderiza depois do POST do formulário de diário de
// avaliações. Com o defeito, o POST com uma avaliação inexistente responde a página de
// exceção (500) e não existe formulário nem erro de validação; com o conserto, a resposta é
// o formulário de novo diário com o erro em "Avaliação".
//
// A URL da resposta é a mesma nos dois casos (`/diario-de-avaliacoes`), então o oráculo é o
// conteúdo renderizado, não a URL.

const NOVO_DIARIO = '/diario-de-avaliacoes/novo';
const CRIAR_DIARIO = '/diario-de-avaliacoes';
const AVALIACAO_INEXISTENTE = '999999999';
const TITULO = 'Diário de avaliações';
const AVISO_OBRIGATORIOS = 'Por favor, verifique os campos obrigatórios e tente novamente.';
const ERRO_AVALIACAO = 'não pode ficar em branco';

const formulario = (page) => page.locator('form.smart-form');
const campoAvaliacao = (page) => page.locator('#daily_note_avaliation_id');
const erroDaAvaliacao = (page) =>
  page.locator('.controls.input').filter({ has: campoAvaliacao(page) }).locator('.help-inline');
const avisoDeValidacao = (page) => page.locator('.alert-danger');
const turmaEscolhida = (page) => page.locator('#s2id_daily_note_classroom_id .select2-chosen');
const disciplinaEscolhida = (page) => page.locator('#s2id_daily_note_discipline_id .select2-chosen');

// O formulário é enviado como o usuário envia: com o valor da avaliação no input escondido do
// select2 e o submit nativo do form. O botão "Carregar" fica desabilitado sem avaliação válida,
// então o envio é pelo próprio formulário, que é o mesmo caminho do clique.
async function carregarComAvaliacao(page, avaliationId) {
  await page.goto(NOVO_DIARIO);
  await expect(formulario(page)).toBeVisible();

  await Promise.all([
    page.waitForNavigation(),
    page.evaluate((id) => {
      document.querySelector('input[name="daily_note[avaliation_id]"]').value = id;
      document.querySelector('form.smart-form').submit();
    }, avaliationId),
  ]);
}

test.describe('CT-01: avaliação inexistente devolve o formulário com o erro de validação', () => {
  test('o POST volta para o formulário em vez da página de exceção', async ({ page }) => {
    await carregarComAvaliacao(page, AVALIACAO_INEXISTENTE);

    await expect(page).toHaveURL(new RegExp(`${CRIAR_DIARIO}$`));
    await expect(page).toHaveTitle(TITULO);
    await expect(formulario(page)).toBeVisible();
    await expect(avisoDeValidacao(page)).toHaveText(AVISO_OBRIGATORIOS);
    await expect(erroDaAvaliacao(page)).toHaveText(ERRO_AVALIACAO);
    await expect(campoAvaliacao(page)).toBeAttached();
  });
});

test.describe('CT-02: o formulário devolvido volta com a Turma e a Disciplina do usuário', () => {
  test('os selects continuam preenchidos depois do POST que falhou', async ({ page }) => {
    await page.goto(NOVO_DIARIO);
    await expect(formulario(page)).toBeVisible();

    const turmaDaAbertura = (await turmaEscolhida(page).innerText()).trim();
    const disciplinaDaAbertura = (await disciplinaEscolhida(page).innerText()).trim();
    expect(turmaDaAbertura).not.toBe('');
    expect(disciplinaDaAbertura).not.toBe('');

    await carregarComAvaliacao(page, AVALIACAO_INEXISTENTE);

    await expect(turmaEscolhida(page)).toHaveText(turmaDaAbertura);
    await expect(disciplinaEscolhida(page)).toHaveText(disciplinaDaAbertura);
  });
});
