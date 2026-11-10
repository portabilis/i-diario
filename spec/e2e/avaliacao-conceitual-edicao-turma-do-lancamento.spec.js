const { test, expect } = require('@playwright/test');

// Oráculo: o HTML renderizado em /diario-de-avaliacoes-conceituais/:id/editar e as linhas da tabela de componentes
// curriculares. Com o defeito, a action responde com o redirecionamento para a raiz e o alerta de erro, e a tabela não
// existe; com o conserto, o formulário renderiza e a tabela mostra as disciplinas que o lançamento ainda não tem.
// No CT-02, o oráculo é o conjunto de linhas: a disciplina da série da turma do lançamento aparece, e a que só existe
// na série da primeira turma do perfil não aparece.
//
// Os dois cenários ficam em `test.fixme` por dois bloqueios independentes, nenhum deles de código:
//
// 1. O defeito só acontece no perfil de professor. Para administrador e servidor, `set_options_by_user` usa
//    `[current_user_classroom]` (app/controllers/conceptual_exams_controller.rb:661) e `require_current_classroom`
//    (app/controllers/application_controller.rb:272-278) redireciona antes de a tela montar quando ela não existe, então
//    a lista nunca fica vazia e a tela não quebra. A única sessão deste ambiente é a do usuário administrador do
//    `.env.e2e`, que tem um papel só, e a troca de perfil pela tela não oferece outro.
// 2. A tela do lançamento não abre com o perfil do run: os lançamentos da base de demonstração pertencem a turmas de
//    anos anteriores ao do perfil, e `redirect_to_index_if_classroom_year_mismatch`
//    (app/controllers/conceptual_exams_controller.rb:649-657) devolve para a listagem. Levar o perfil ao ano da turma é
//    escrita no banco de demonstração, que a suíte não faz.
//
// Quem for habilitar estes cenários precisa de um perfil de professor cujo vínculo, na unidade e no ano correntes, não
// tenha turma com nota conceitual, e de um lançamento de uma turma que o vínculo dele alcance.

const LISTAGEM = '/diario-de-avaliacoes-conceituais';
const LINHA = '#resources-tbody tr';
const EDITAR = 'a[data-original-title="Editar"]';
const FORMULARIO = 'form.smart-form.conceptual_exam';
const TABELA = '#conceptual_exams_values_table';
const LINHAS = '#conceptual_exam_values tr';
const CONCEITO = '#conceptual_exam_values tr select';

async function abrirEdicaoDoPrimeiroLancamento(page) {
  await page.goto(LISTAGEM);

  const linha = page.locator(LINHA).filter({ has: page.locator(EDITAR) }).first();

  test.skip((await linha.count()) === 0, 'a turma do perfil não tem lançamento de avaliação conceitual para abrir');

  await Promise.all([page.waitForNavigation(), linha.locator(EDITAR).click()]);
}

test.describe('CT-01: editar o lançamento abre o formulário em vez da página de exceção', () => {
  test.fixme('o formulário renderiza com a tabela de componentes curriculares', async ({ page }) => {
    await abrirEdicaoDoPrimeiroLancamento(page);

    await expect(page).toHaveURL(/\/diario-de-avaliacoes-conceituais\/\d+\/editar$/);
    await expect(page.locator(FORMULARIO)).toBeVisible();
    await expect(page.locator(TABELA)).toBeVisible();
  });
});

test.describe('CT-02: as disciplinas faltantes vêm da série da turma do lançamento', () => {
  test.fixme('a tabela mostra a disciplina da série do lançamento', async ({ page }) => {
    await abrirEdicaoDoPrimeiroLancamento(page);

    const linhaDaDisciplina = page.locator(LINHAS).filter({ has: page.locator(CONCEITO) }).first();

    await expect(linhaDaDisciplina).toBeVisible();
  });
});
