const { test, expect } = require('@playwright/test');

// Oráculo: o HTML renderizado em /diario-de-avaliacoes-complementares. Com o defeito, a resposta é
// a página de exceção do Rails (NoMethodError em set_filters, porque o filtro padrão chama `.id` na
// turma e na disciplina do perfil, que ficam nulas) e não existe table#resources; com o conserto, a
// tabela renderiza, o filtro de turma vem em branco quando o perfil não tem turma, e o filtro
// continua vindo preenchido quando o perfil tem turma e disciplina.
//
// O estado do defeito não é alcançável pela tela nesta base: o seletor de perfil oferece a turma em
// branco ao administrador, mas o formulário limpa o professor assumido junto com a turma, e sem
// professor o `require_current_teacher` devolve para a tela inicial antes de a listagem ser
// montada. Na base demo a turma do perfil só desaparece quando o vínculo é removido pela
// sincronização, e o spec não cria nem apaga esse dado. O CT-02 fica em test.fixme por isso, e a
// linha do rastro é coberta por spec/controllers/complementary_exams_controller_spec.rb.

const LISTAGEM = '/diario-de-avaliacoes-complementares';
const TITULO = 'Diário de avaliações complementares';
const TABELA = 'table#resources';
const FILTRO_TURMA = '#filter_by_classroom_id';
const FILTRO_DISCIPLINA = '#filter_by_discipline_id';
const RODAPE = '#page_entries_info';

// O perfil corrente vem nos campos escondidos do seletor de perfil do layout, em qualquer tela. Sem
// turma ou sem disciplina no perfil, o campo correspondente não é renderizado e vale vazio.
async function valorDoPerfil(page, seletor) {
  const campo = page.locator(seletor);

  return (await campo.count()) === 0 ? '' : campo.first().inputValue();
}

async function perfilDoUsuario(page) {
  await page.goto('/');
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

  return {
    turma: await valorDoPerfil(page, 'input[name="user[current_classroom_id]"]'),
    disciplina: await valorDoPerfil(page, 'input[name="user[current_discipline_id]"]')
  };
}

test.describe('CT-01: com turma e disciplina no perfil, o filtro padrão da listagem vem preenchido', () => {
  test('a listagem abre com a turma e a disciplina do perfil nos filtros', async ({ page }) => {
    const perfil = await perfilDoUsuario(page);

    test.skip(
      !perfil.turma || !perfil.disciplina,
      'o perfil do E2E está sem turma ou sem disciplina: é o estado do CT-02, e não o deste cenário'
    );

    await page.goto(LISTAGEM);

    await expect(page).toHaveTitle(TITULO);
    await expect(page.locator(TABELA)).toBeVisible();
    await expect(page.locator(FILTRO_TURMA)).toHaveValue(perfil.turma);
    await expect(page.locator(FILTRO_DISCIPLINA)).toHaveValue(perfil.disciplina);
    await expect(page.locator(RODAPE)).toContainText(/de \d+ no total/);
  });
});

test.describe('CT-02: sem turma no perfil, a listagem abre vazia em vez da página de exceção', () => {
  test.fixme('a tabela renderiza com o filtro de turma em branco e o total zerado', async ({ page }) => {
    await page.goto(LISTAGEM);

    await expect(page).toHaveTitle(TITULO);
    await expect(page.locator(TABELA)).toBeVisible();
    await expect(page.locator(FILTRO_TURMA)).toHaveValue('');
    await expect(page.locator(RODAPE)).toContainText('de 0 no total');
  });
});
