const { test, expect } = require('@playwright/test');

// Oráculo: o status da resposta e o conteúdo que a página de histórico do lançamento renderiza.
// Sem a action, a rota cai no render implícito do template genérico de histórico, que lê o registro
// de uma variável de instância que ninguém atribui: a resposta é a página de exceção (500) com
// "NoMethodError" no corpo. Com a action, a mesma URL devolve 200 e a tabela do histórico, com a
// criação do lançamento registrada na auditoria.
//
// A base de demonstração não tem nenhuma recuperação da menor nota, e o botão "Histórico" do
// formulário só aparece para um lançamento salvo: o spec cria um pela própria tela de novo
// lançamento, como o usuário faria, e exclui o que criou no fim, para a listagem da tela voltar a
// ficar vazia como estava.

const LISTAGEM = '/diario-de-recuperacoes-de-avaliacoes-da-menor-nota';
const NOVO = `${LISTAGEM}/novo`;
const TABELA = 'table#resources';
const CORPO = '#resources-tbody';
const FORMULARIO = '#new_avaliation_recovery_lowest_note';
const CAMPO_ETAPA = '#s2id_avaliation_recovery_lowest_note_step_id';
const CAMPO_DATA = '#avaliation_recovery_lowest_note_recorded_at';
const ALUNOS = '#recovery-diary-record-students';
const TABELA_DE_HISTORICO = 'table#history';
const SEM_REGISTROS = 'Nenhum registro encontrado';
const STORAGE_STATE = 'spec/e2e/.auth/user.json';

test.describe.configure({ mode: 'serial', timeout: 180000 });

const hoje = () => {
  const agora = new Date();

  return new Date(agora.getFullYear(), agora.getMonth(), agora.getDate());
};

const formatarData = (data) => {
  const pad = (valor) => String(valor).padStart(2, '0');

  return `${pad(data.getDate())}/${pad(data.getMonth() + 1)}/${data.getFullYear()}`;
};

const paraData = (texto) => {
  const [dia, mes, ano] = texto.split('/');

  return new Date(Number(ano), Number(mes) - 1, Number(dia));
};

// O campo de data do formulário só aceita uma data dentro da etapa escolhida, e a lista de etapas
// vem do calendário da turma do perfil: a etapa do spec é a que contém a data corrente do app.
async function etapaDeHoje(page) {
  const elementos = await page.locator('#avaliation_recovery_lowest_note_step_id').getAttribute('data-elements');
  const referencia = hoje();

  return JSON.parse(elementos).find((etapa) => {
    const periodo = /\((\d{2}\/\d{2}\/\d{4}) a (\d{2}\/\d{2}\/\d{4})\)/.exec(etapa.text || '');

    if (periodo === null) {
      return false;
    }

    return paraData(periodo[1]) <= referencia && referencia <= paraData(periodo[2]);
  });
}

async function abrirListagem(page) {
  await page.goto(LISTAGEM);
  await expect(page.locator(TABELA)).toBeVisible({ timeout: 20000 });
}

// O lançamento que a listagem mostra para a turma e a disciplina do perfil, quando já existe um.
async function lancamentoDaListagem(page) {
  await abrirListagem(page);

  const editar = page.locator(`${CORPO} a.btn-success`).first();

  if ((await editar.count()) === 0) {
    return null;
  }

  const href = await editar.getAttribute('href');

  return { id: href.match(/\/(\d+)\/editar$/)[1], href };
}

// A nota da recuperação vai no primeiro aluno que aceita nota: os que já têm nota na etapa saem
// com o campo somente leitura, e o `5,00` está dentro do teto de 10 da regra de avaliação padrão.
async function preencherNota(page) {
  const valor = await page.evaluate((seletor) => {
    const campo = [...document.querySelectorAll(`${seletor} input.decimal`)].find((input) => !input.readOnly);

    if (campo === undefined) {
      return null;
    }

    campo.value = '5,00';
    campo.dispatchEvent(new Event('input', { bubbles: true }));
    campo.dispatchEvent(new Event('change', { bubbles: true }));

    return campo.value;
  }, ALUNOS);

  test.skip(valor === null, 'a recuperação da etapa não tem aluno que aceite nota');
  expect(valor, 'a nota digitada não ficou no campo do aluno').toBe('5,00');
}

async function criarLancamento(page) {
  await page.goto(NOVO);
  await expect(page.locator(FORMULARIO)).toBeVisible({ timeout: 20000 });

  const etapa = await etapaDeHoje(page);

  test.skip(!etapa, 'nenhuma etapa do calendário da turma do perfil contém a data de hoje');

  await page.locator(`${CAMPO_ETAPA} a.select2-choice`).click();
  await page.locator('.select2-results .select2-result-label', { hasText: etapa.text }).click();

  const data = formatarData(hoje());
  const campoData = page.locator(CAMPO_DATA);

  await campoData.click();
  await page.keyboard.press('Escape');
  await campoData.pressSequentially(data.replace(/\//g, ''));
  await expect(campoData).toHaveValue(data, { timeout: 5000 });
  await page.keyboard.press('Tab');

  // A lista de alunos só é montada com a data dentro da etapa e com notas lançadas para a turma e a
  // disciplina nela: sem as duas coisas o formulário recusa o envio e não há lançamento para salvar.
  const alunos = await page
    .waitForFunction((seletor) => document.querySelectorAll(`${seletor} input.decimal`).length > 0, ALUNOS, {
      timeout: 60000
    })
    .then(() => true)
    .catch(() => false);

  test.skip(!alunos, 'a turma e a disciplina do perfil não têm notas lançadas na etapa de hoje');

  await preencherNota(page);

  await Promise.all([page.waitForURL(`**${LISTAGEM}`), page.getByRole('button', { name: 'Salvar' }).click()]);

  const lancamento = await lancamentoDaListagem(page);

  expect(lancamento, 'o lançamento criado pela tela não apareceu na listagem').not.toBeNull();

  return lancamento;
}

async function excluirLancamento(page, id) {
  await abrirListagem(page);

  const excluir = page.locator(`${CORPO} a.btn-danger[href$="/${id}"]`);

  if ((await excluir.count()) === 0) {
    return;
  }

  page.once('dialog', (dialogo) => dialogo.accept());
  await excluir.click();
  await expect(page.locator(`${CORPO} a.btn-danger[href$="/${id}"]`)).toHaveCount(0, { timeout: 30000 });
}

let idDoLancamento = null;
let criadoPorEsteSpec = false;

test.describe('CT-01: o botão Histórico da edição abre o histórico do lançamento', () => {
  test('o histórico abre com a criação do lançamento registrada, e não com a página de erro', async ({ page }) => {
    const lancamento = await lancamentoDaListagem(page);

    if (lancamento === null) {
      const criado = await criarLancamento(page);

      idDoLancamento = criado.id;
      criadoPorEsteSpec = true;
    } else {
      idDoLancamento = lancamento.id;
    }

    await page.goto(`${LISTAGEM}/${idDoLancamento}/editar`);
    await expect(page.getByRole('link', { name: 'Histórico' })).toBeVisible({ timeout: 20000 });

    const respostaDaPagina = page.waitForResponse(
      (resposta) => resposta.request().method() === 'GET' && resposta.url().endsWith(`/${idDoLancamento}/historico`)
    );

    await page.getByRole('link', { name: 'Histórico' }).click();

    const resposta = await respostaDaPagina;

    expect(resposta.status(), 'o histórico respondeu com a página de exceção').toBe(200);
    await expect(page.locator(TABELA_DE_HISTORICO)).toBeVisible({ timeout: 20000 });
    await expect(page.locator(TABELA_DE_HISTORICO)).toContainText('Criação');
    await expect(page.locator('body')).not.toContainText('NoMethodError');
  });
});

test.describe('CT-02: o histórico abre também pelo endereço direto', () => {
  test('a mesma página carrega pelo endereço, com a tabela do histórico', async ({ page }) => {
    test.skip(idDoLancamento === null, 'o lançamento do cenário anterior não foi obtido');

    const resposta = await page.goto(`${LISTAGEM}/${idDoLancamento}/historico`);

    expect(resposta.status(), 'o histórico respondeu com a página de exceção').toBe(200);
    await expect(page.locator(TABELA_DE_HISTORICO)).toBeVisible({ timeout: 20000 });
    await expect(page.locator(TABELA_DE_HISTORICO)).toContainText('Criação');
  });
});

// O lançamento que este spec criou sai da base: a listagem da tela é o que outro spec do projeto
// confere vazia, e a exclusão é o mesmo caminho da tela, com a confirmação do rodapé.
test.afterAll(async ({ browser }) => {
  if (!criadoPorEsteSpec || idDoLancamento === null) {
    return;
  }

  const contexto = await browser.newContext({ storageState: STORAGE_STATE, baseURL: process.env.E2E_BASE_URL });
  const page = await contexto.newPage();

  try {
    await excluirLancamento(page, idDoLancamento);
  } finally {
    await contexto.close();
  }
});
