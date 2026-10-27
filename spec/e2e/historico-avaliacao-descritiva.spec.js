const { test, expect } = require('@playwright/test');

// O histórico de uma avaliação descritiva renderiza uma linha por auditoria de parecer, e a linha
// imprime o nome do aluno. Com o aluno descartado depois do lançamento a associação `student`
// devolve nil (o `default_scope` de Student filtra os descartados), e o nome impresso em cima de
// nil derruba o histórico inteiro em vez de mostrar a lista.
//
// Oráculo: a resposta do salvamento e o documento renderizado do histórico.
// O salvamento respondido com 302 é a avaliação gravada (200 é a tela de registro re-renderizada
// com erro de validação), e a tabela `#history` precisa listar a alteração com o nome do aluno e o
// texto gravado.
//
// O caso é o de aluno ativo, que é o único que a base do run tem: ele guarda a tela do histórico
// contra uma quebra de render, e não o defeito do aluno descartado, que só o spec de view monta
// (`spec/views/descriptive_exams/history/_update.html.erb_spec.rb`).
//
// A avaliação descritiva da turma `1° Ano 1 - V` da base demo é a que atende aos pré-requisitos do
// roteiro: o professor do perfil leciona nela, a etapa tem janela de lançamento aberta e há
// pareceres gravados para os alunos.
const CAMINHO_DA_AVALIACAO = '/avaliacoes-descritivas/63';

// Só as linhas com `id` preenchido têm parecer gravado: são elas que geram auditoria de alteração,
// com valor anterior e novo. As demais são alunos matriculados ainda sem parecer.
// A célula do aluno mostra o código da matrícula e o nome (`DescriptiveExamStudentPresenter`), e
// acrescenta o nome de registro quando o aluno tem nome social: essas linhas ficam de fora para que
// o texto comparado com o histórico seja exatamente o nome.
async function primeiroAlunoComParecer(page) {
  const linhas = page.locator('#students tr');
  const total = await linhas.count();

  for (let indice = 0; indice < total; indice += 1) {
    const linha = linhas.nth(indice);
    const id = await linha.locator('input[name$="[id]"]').first().inputValue();

    if (id === '') continue;

    const identificacao = (await linha.locator('.multiline').innerText()).trim();

    if (identificacao.includes('Nome de registro:')) continue;

    return { indice, nome: identificacao.replace(/^\d+\s*-\s*/, '') };
  }

  throw new Error('a avaliação não tem nenhum parecer gravado para alterar');
}

// O parecer é editado no Summernote, que esconde o `textarea` e sincroniza o valor dele a cada
// alteração. O complemento é único por execução: um novo salvamento com o mesmo texto não muda o
// registro e não gera auditoria.
async function complementarParecer(page, indice, complemento) {
  const editor = page.locator(`#descriptive_exam_students_attributes_${indice}_value + .note-editor .note-editable`);

  await editor.click();
  await page.keyboard.press('ControlOrMeta+End');
  await page.keyboard.type(` ${complemento}`);

  await expect(page.locator(`#descriptive_exam_students_attributes_${indice}_value`)).toHaveValue(
    new RegExp(complemento.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
  );
}

// O formulário viaja como POST com `_method=patch` no campo oculto: o browser não emite PATCH, e
// quem converte o método é o Rails.
async function salvarRegistro(page) {
  const salvamento = page.waitForResponse(
    (resposta) => resposta.request().method() === 'POST' && resposta.url().endsWith(CAMINHO_DA_AVALIACAO)
  );

  await page.locator('input[type="submit"][value="Salvar"]').click();

  return salvamento;
}

async function abrirRegistro(page) {
  await page.goto(`${CAMINHO_DA_AVALIACAO}/editar`);
  await expect(page.locator('#students tr').first()).toBeVisible({ timeout: 30000 });
}

test.describe('Histórico da avaliação descritiva', () => {
  test.describe('CT-01: o histórico lista a alteração do parecer com o nome do aluno', () => {
    test('mostra o aluno e o parecer gravado na tabela de alterações', async ({ page }) => {
      await abrirRegistro(page);

      const aluno = await primeiroAlunoComParecer(page);
      const complemento = `Complemento E2E ${Date.now()}.`;

      await complementarParecer(page, aluno.indice, complemento);
      expect((await salvarRegistro(page)).status()).toBe(302);

      await page.goto(`${CAMINHO_DA_AVALIACAO}/historico`);

      const historico = page.locator('#history');

      await expect(historico).toBeVisible({ timeout: 30000 });

      // A linha da alteração é a que traz o texto desta execução, e a primeira coluna das alterações
      // dela é o nome do aluno: é essa célula que precisa do caminho de leitura do aluno descartado.
      const linhaDaAlteracao = historico.locator('> tbody > tr', { hasText: complemento });

      await expect(linhaDaAlteracao).toHaveCount(1);
      await expect(linhaDaAlteracao.locator('td.history-changes .records tbody td').first()).toHaveText(
        aluno.nome
      );
    });
  });

  // Depende de um aluno descartado depois do lançamento, e o aluno só é descartado pela
  // sincronização com o i-Educar: a base do run não tem aluno descartado, a sincronização está
  // desligada nela e nenhuma tela do app descarta aluno. O caminho fica coberto pelo spec de view
  // `spec/views/descriptive_exams/history/_update.html.erb_spec.rb`, que monta o cenário no banco
  // de teste.
  test.describe('CT-02: o histórico mostra o nome do aluno descartado em vez de derrubar a tela', () => {
    test.fixme('abre o histórico com o nome do aluno descartado', async () => {});
  });
});
