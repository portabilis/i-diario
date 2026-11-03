const { test, expect } = require('@playwright/test');

// Oráculo: a resposta ao envio do formulário de novo lançamento em lote e o que a tela mostra depois dele.
// Com o defeito, o `create` desreferencia `@step.id` com a etapa nula
// (app/controllers/conceptual_exams_in_batchs_controller.rb:63) e a resposta é a página de exceção, que não
// tem formulário nem rodapé de mensagens; com o conserto, a mesma submissão responde o formulário de novo,
// com a mensagem em #flash-messages e a turma que foi enviada no campo Turma.
//
// A etapa do formulário é um select2 sobre um input hidden (app/inputs/select2_input.rb), então o
// `required: true` de _form.html.erb não é aplicado pelo navegador: o envio com a etapa vazia é um caminho
// de tela, e não um parâmetro adulterado. Trocar a turma limpa a etapa
// (app/assets/javascripts/views/conceptual_exams_in_batchs/new.js:5-10), que é como o formulário chega ao
// envio vazio.

const NOVO = '/diario-de-avaliacoes-conceituais-em-lote/novo';
const COLECAO = '/diario-de-avaliacoes-conceituais-em-lote';
// O formulário de novo lançamento recebe só `class: 'smart-form'` de _form.html.erb, e o simple_form monta
// `simple_form smart-form`; a classe do model (conceptual_exam) só existe no formulário da edição em lote
// (edit_multiple.html.erb:6). O id vem do form_for do registro novo.
const FORM = 'form#new_conceptual_exam';
const ETAPA = '#conceptual_exam_step_id';
const CRIAR = '#btn-save';
const FLASH = '#flash-messages';
const MENSAGEM = 'Selecione uma etapa do calendário letivo da turma informada.';

// A tela do lançamento em lote não abre no app do E2E: `require_specific_teacher`
// (app/controllers/conceptual_exams_in_batchs_controller.rb:343-352) devolve para a raiz porque todos os
// vínculos de professor com turma da base de demonstração têm allow_absence_by_discipline zero, e antes dele
// o `new` recusa a disciplina sem avaliação conceitual no exame da turma (linhas 43-60). Sem a tela não há
// como reproduzir o defeito nem conferir o conserto por ela, e os cenários ficam pulados com o aviso que a
// raiz mostrou: eles voltam a rodar sozinhos quando a base de demonstração permitir.
async function abrirFormulario(page) {
  await page.goto(NOVO);

  if (new URL(page.url()).pathname === '/') {
    const aviso = (await page.locator(FLASH).innerText()).replace(/\s+/g, ' ').trim();
    test.skip(true, `o perfil do E2E não abre o lançamento em lote: ${aviso}`);
  }

  await expect(page.locator(FORM)).toBeVisible({ timeout: 15000 });
}

// O botão "Criar" envia POST para a coleção e a própria resposta do POST é o formulário de novo lançamento,
// com a mensagem do que faltou.
async function criar(page) {
  const [resposta] = await Promise.all([
    page.waitForResponse(
      (response) =>
        response.request().method() === 'POST' && new URL(response.url()).pathname === COLECAO
    ),
    page.waitForNavigation(),
    page.locator(CRIAR).click()
  ]);

  return resposta;
}

async function expectarVoltaAoFormulario(page, resposta) {
  // A submissão não pode terminar em erro: a página de exceção do defeito responde 500.
  expect(resposta.status(), 'a submissão volta ao formulário em vez de terminar em erro').toBeLessThan(400);

  expect(new URL(page.url()).pathname, 'a resposta do envio é o formulário, não outra tela').toBe(COLECAO);
  await expect(page.locator(FLASH)).toContainText(MENSAGEM);
  await expect(page.locator(FORM)).toBeVisible();
}

test.describe('CT-06: enviar o formulário com a etapa vazia volta ao formulário com a mensagem', () => {
  test('a tela volta ao formulário com o aviso da etapa, sem página de exceção', async ({ page }) => {
    await abrirFormulario(page);

    // A etapa nasce vazia e é o que o formulário envia depois de trocar a turma.
    await expect(page.locator(ETAPA)).toHaveValue('');

    const resposta = await criar(page);

    await expectarVoltaAoFormulario(page, resposta);
  });
});

test.describe('CT-07: enviar o formulário com a etapa de outro calendário volta ao formulário com a mensagem', () => {
  test('o select desatualizado não derruba a tela', async ({ page }) => {
    await abrirFormulario(page);

    // Um select desatualizado envia uma etapa que não está entre as do calendário da turma. Um id que
    // nenhum calendário tem chega ao mesmo nil que a etapa de outra turma (app/services/steps_fetcher.rb:33-37),
    // e a etapa real de outro calendário fica no spec de controller.
    await page.evaluate(() => {
      window.$('#conceptual_exam_step_id').val('99999999');
    });

    const resposta = await criar(page);

    await expectarVoltaAoFormulario(page, resposta);
  });
});
