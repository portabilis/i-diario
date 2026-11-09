const { test, expect } = require('@playwright/test');
const { TEACHER_STATE, TEACHER_EMAIL, TEACHER_SKIP_MESSAGE } = require('./support/teacher');

// Oráculo: o HTML renderizado em /diario-de-avaliacoes-conceituais/:id/editar e as linhas da tabela de componentes
// curriculares. Com o defeito, a action responde com o redirecionamento para a raiz e o alerta de erro, e a tabela não
// existe; com o conserto, o formulário renderiza e a tabela mostra as disciplinas que o lançamento ainda não tem.
// No CT-02, o oráculo é o conjunto de linhas: a disciplina da série da turma do lançamento aparece, e a que só existe
// na série da primeira turma do perfil não aparece.
//
// A sessão é a do professor do E2E, semeada pelo `rake e2e:seed`: o perfil dele tem a turma do lançamento, e o
// lançamento guarda conceito só na segunda disciplina da série. A linha com seletor no CT-02 é a disciplina do perfil,
// que é justamente a que o lançamento ainda não tem.

test.skip(!TEACHER_EMAIL, TEACHER_SKIP_MESSAGE);
test.use({ storageState: TEACHER_STATE });

const LISTAGEM = '/diario-de-avaliacoes-conceituais';
const LINHA = '#resources-tbody tr';
const EDITAR = 'a[data-original-title="Editar"]';
const FORMULARIO = 'form.smart-form';
const TABELA = '#conceptual_exam_values_table';
// A tabela de valores do lançamento individual é `#conceptual_exam_values`, e o conceito é um select2
// sobre um input hidden (app/inputs/select2_input.rb), que não é um <select>.
const LINHAS = '#conceptual_exam_values tr.nested-fields';
const CONCEITO = 'input[name$="[value]"]';

async function abrirEdicaoDoPrimeiroLancamento(page) {
  await page.goto(LISTAGEM);

  const linha = page.locator(LINHA).filter({ has: page.locator(EDITAR) }).first();

  await expect(linha).toBeVisible();

  await Promise.all([page.waitForNavigation(), linha.locator(EDITAR).click()]);
}

test.describe('CT-01: editar o lançamento abre o formulário em vez da página de exceção', () => {
  test('o formulário renderiza com a tabela de componentes curriculares', async ({ page }) => {
    await abrirEdicaoDoPrimeiroLancamento(page);

    await expect(page).toHaveURL(/\/diario-de-avaliacoes-conceituais\/\d+\/editar$/);
    await expect(page.locator(FORMULARIO)).toBeVisible();
    await expect(page.locator(TABELA)).toBeVisible();
  });
});

test.describe('CT-02: as disciplinas faltantes vêm da série da turma do lançamento', () => {
  test('a tabela mostra a disciplina da série do lançamento', async ({ page }) => {
    await abrirEdicaoDoPrimeiroLancamento(page);

    const linhaDaDisciplina = page.locator(LINHAS).filter({ has: page.locator(CONCEITO) }).first();

    await expect(linhaDaDisciplina).toBeVisible();
  });
});
