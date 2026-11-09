const { test, expect } = require('@playwright/test');

// Oráculo: a tela que a requisição devolve.
// O caminho legítimo é o formulário do registro, com a turma, a disciplina e a data que ficaram
// gravadas (é o que a policy de alcance confere antes de deixar editar e salvar). A recusa é o
// redirecionamento para a raiz com "Você não possui permissão para realizar esta ação.", e
// nenhuma das duas telas desenha o formulário.
// A sessão do run é de administrador, que alcança qualquer registro: o que estes cenários provam
// é que a autorização por alcance não fecha o registro para quem tem alcance. A recusa do
// professor fora do alcance da turma e da disciplina não é verificável por esta suíte, porque a
// base de demonstração não tem login de professor com senha conhecida - o roteiro em
// docs/e2e/diario-de-observacoes-alcance-do-registro-roteiro.md registra o motivo.

const DIARIO = '/diario-de-observacoes';

// Diário de 22/12/2025 da turma 92, disciplina 6, do professor 7, da base de demonstração.
// A turma do perfil do run não tem diário de observações, então a listagem da tela não tem de
// onde tirar um id: a edição é aberta pelo id, e o cenário se pula quando o registro saiu da base.
const REGISTRO = 29;

const FORMULARIO = '#observation_diary_records_form';
const TURMA = '#observation_diary_record_classroom_id';
const DISCIPLINA = '#observation_diary_record_discipline_id';
const DATA = '#observation_diary_record_date';
const SALVAR = `${FORMULARIO} input[type="submit"][value="Salvar"]`;
const MENSAGENS = '#flash-messages';
const RECUSA = 'Você não possui permissão para realizar esta ação.';

// O registro que saiu da base devolve 404 na própria URL da edição; a recusa do Pundit devolve a
// raiz com 200. Por isso a falta do registro pula o cenário e a recusa não pula: quem separa as
// duas é o status, e não o formulário ausente.
async function abrirEdicao(page) {
  const resposta = await page.goto(`${DIARIO}/${REGISTRO}/editar`);

  test.skip(!resposta || resposta.status() === 404, `o registro ${REGISTRO} não está na base`);

  await expect(page.locator(FORMULARIO)).toBeVisible();
}

async function registroNaTela(page) {
  return {
    turma: await page.locator(TURMA).inputValue(),
    disciplina: await page.locator(DISCIPLINA).inputValue()
  };
}

test.describe('CT-01: o administrador abre a edição do diário de observações', () => {
  test('a edição mostra a turma e a disciplina gravadas no registro, não as do perfil', async ({ page }) => {
    await abrirEdicao(page);

    const registro = await registroNaTela(page);

    expect(registro.turma).not.toBe('');
    expect(registro.disciplina).not.toBe('');
    await expect(page.locator(DATA)).not.toHaveValue('');
    await expect(page.locator(MENSAGENS)).not.toContainText(RECUSA);

    // A tela desenha o registro gravado, e não o registro que a sessão escolheu: recarregar
    // devolve a mesma turma e a mesma disciplina.
    await page.reload();
    await expect(page.locator(FORMULARIO)).toBeVisible();
    await expect(page.locator(TURMA)).toHaveValue(registro.turma);
    await expect(page.locator(DISCIPLINA)).toHaveValue(registro.disciplina);
  });
});

test.describe('CT-02: o salvamento do diário de observações não é recusado para quem alcança o registro', () => {
  test('o envio do formulário não termina na raiz com a recusa do Pundit', async ({ page }) => {
    await abrirEdicao(page);

    const registro = await registroNaTela(page);

    await Promise.all([page.waitForNavigation(), page.locator(SALVAR).click()]);

    expect(new URL(page.url()).pathname).not.toBe('/');
    await expect(page.locator(MENSAGENS)).not.toContainText(RECUSA);

    // Nenhum dos dois desfechos do salvamento apaga o registro: a edição reaberta mostra a
    // mesma turma e a mesma disciplina.
    await abrirEdicao(page);
    await expect(page.locator(TURMA)).toHaveValue(registro.turma);
    await expect(page.locator(DISCIPLINA)).toHaveValue(registro.disciplina);
  });
});
