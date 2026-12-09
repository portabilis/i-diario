const { test, expect } = require('@playwright/test');

// Oráculo: a resposta do POST e o texto renderizado. A recusa da validação desenha a tela do
// formulário de novo (mesma URL do envio), com a mensagem do campo e sem a página genérica de
// erro do `rescue_from Exception` do ApplicationController. Só o desenho do formulário não serve:
// a página genérica também responde 200 e também tem texto.
//
// O defeito é do perfil de professor, e a sessão do run é de administrador, para quem o caminho
// está fora de alcance: `fetch_disciplines_by_classroom` devolve antes do trecho corrigido
// (app/controllers/avaliations_controller.rb:555) e a Turma do formulário é um campo travado com a
// turma do perfil (app/inputs/select2_classroom_input.rb:7), então não há como enviá-la vazia pela
// tela. A base de demonstração não tem login de professor com senha conhecida, então o CT-01 fica
// em test.fixme e a regressão é coberta por spec/controllers/avaliations_controller_spec.rb, no
// describe `#create without a classroom for a teacher`, que reprova sem a correção.
//
// Roteiro: docs/e2e/avaliacao-numerica-sem-turma-roteiro.md

const FORMULARIO = '/avaliacoes/novo';
const FORM = 'form.smart-form';
const TURMA = '#avaliation_classroom_id';
const DESCRICAO = '#avaliation_description';
const SALVAR = `${FORM} input[type=submit][value="Salvar"]`;
const ALERTA_DO_SERVIDOR = '.alert.alert-danger.fade.in';

const MENSAGEM_DA_TURMA = 'Turma não pode ficar em branco';
const MENSAGEM_DA_DESCRICAO = 'Descrição não pode ficar em branco';
const PAGINA_GENERICA = 'Ops! Ocorreu um erro';

test.describe('CT-01: o professor salva a avaliação numérica sem turma', () => {
  // O formulário do professor traz a Turma como select editável (a tela escolhe o input pela
  // condição de perfil em app/views/avaliations/_form.html.erb:41), com a opção em branco.
  test.fixme('o formulário volta com a mensagem da turma em vez da página genérica de erro', async ({
    page,
  }) => {
    await page.goto(FORMULARIO);
    await expect(page.locator(FORM)).toBeVisible();

    await page.locator(TURMA).selectOption('');
    await page.locator(DESCRICAO).fill('Avaliação sem turma');
    await page.locator(SALVAR).click();

    await expect(page.locator(FORM)).toBeVisible();
    await expect(page.locator(ALERTA_DO_SERVIDOR)).toContainText(MENSAGEM_DA_TURMA);
    await expect(page.locator('body')).not.toContainText(PAGINA_GENERICA);
  });
});

test.describe('CT-02: o salvamento recusado devolve o formulário com a mensagem do campo', () => {
  test('a tela volta com o formulário e a mensagem, no lugar da página genérica de erro', async ({
    page,
  }) => {
    await page.goto(FORMULARIO);
    await expect(page.locator(FORM)).toBeVisible();
    await expect(page.locator(DESCRICAO)).toBeVisible();

    // A Descrição em branco é a recusa de validação que o cenário usa: a tela já abre com ela
    // vazia, e o model a exige quando o campo é exibido (app/models/avaliation.rb:46).
    await expect(page.locator(DESCRICAO)).toHaveValue('');
    await page.locator(SALVAR).click();

    await expect(page.locator(ALERTA_DO_SERVIDOR)).toContainText(MENSAGEM_DA_DESCRICAO);
    await expect(page.locator(DESCRICAO).locator('xpath=..')).toContainText(
      'não pode ficar em branco'
    );

    // O formulário desenhado de novo é o da tela de cadastro, com os botões e a turma que a
    // listagem de disciplinas e séries do erro precisa: não é a página genérica de erro.
    await expect(page.locator(FORM)).toBeVisible();
    await expect(page.locator(SALVAR)).toBeVisible();
    await expect(page.locator(TURMA)).not.toHaveValue('');
    await expect(page.locator('body')).not.toContainText(PAGINA_GENERICA);
    expect(new URL(page.url()).pathname).toBe('/avaliacoes');
  });
});
