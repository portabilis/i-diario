const { test, expect } = require('@playwright/test');

// Oráculo: o alerta de erro renderizado em #flash-messages e o valor do campo de nota da linha
// do aluno. O campo do documento aberto mostra o que a tela acredita; depois de recarregar ele é
// renderizado pelo servidor a partir do DailyNoteStudent gravado, e é essa leitura que prova que
// o zeramento da nota foi desfeito junto com a dispensa recusada.
//
// A recusa vem do próprio servidor: o formulário do modal exige o motivo preenchido para liberar o
// botão, e o cenário envia o motivo em branco. É a mesma recusa que a validação de data de
// lançamento produz (ActiveRecord::RecordInvalid no save! da dispensa), pelo mesmo rescue e a
// mesma view.

const DIARIO = '/diario-de-avaliacoes';
const STATUS_COMPLETO = 'Completo';
const MOTIVO_DA_RECUSA = 'Motivo não pode ficar em branco';

const linhasDaLista = (page) => page.locator('#resources-tbody tr');
const linhasDeAlunos = (page) => page.locator('#students tr.student-tr');
const campoDeNota = (linha) => linha.locator("input[id^='daily_note_students_attributes'][id$='_note']");
// O container já pode trazer o aviso da integração com o i-Educar na abertura da página, por
// isso o alerta da recusa é localizado pelo texto, e não pela presença de um alerta vermelho
const alertaDeErro = (page) =>
  page.locator('#flash-messages .alert-danger').filter({ hasText: MOTIVO_DA_RECUSA });

// A lista traz um diário por linha, com o status na quinta célula e o "Editar" no link de sucesso.
async function abrirDiarioComNotas(page) {
  await page.goto(DIARIO);

  const linhas = linhasDaLista(page);
  await expect(linhas.first()).toBeVisible();

  const total = await linhas.count();

  for (let indice = 0; indice < total; indice += 1) {
    const linha = linhas.nth(indice);
    const status = (await linha.locator('td').nth(5).innerText()).trim();

    if (status === STATUS_COMPLETO) {
      await page.goto(await linha.locator('a.btn-success').getAttribute('href'));
      await expect(linhasDeAlunos(page).first()).toBeVisible();

      return true;
    }
  }

  return false;
}

// A linha dispensável tem nota lançada e o botão de dispensa, que só existe enquanto o aluno não
// está dispensado.
async function primeiraLinhaComNota(page) {
  const linhas = linhasDeAlunos(page);
  const total = await linhas.count();

  for (let indice = 0; indice < total; indice += 1) {
    const linha = linhas.nth(indice);
    const nota = (await campoDeNota(linha).inputValue()).trim();
    const temBotaoDeDispensa = (await linha.locator('a.do-exemption').count()) > 0;

    if (nota !== '' && temBotaoDeDispensa) {
      return linha;
    }
  }

  return null;
}

// O motivo libera o envio no keyup; o campo é esvaziado depois, por script, para o servidor
// receber a dispensa que ele mesmo recusa
async function enviarDispensaComMotivoEmBranco(page) {
  await page.locator('#reason').fill('Atestado médico');
  await page.evaluate(() => {
    document.querySelector('#reason').value = '';
    document.querySelector('#exemption-modal button[type=submit]').disabled = false;
  });

  const [resposta] = await Promise.all([
    page.waitForResponse((res) => res.url().includes('/exempt_students') && res.request().method() === 'POST'),
    page.locator('#exemption-modal button[type=submit]').click()
  ]);

  return resposta;
}

async function pedirDispensaComMotivoEmBranco(page, linha) {
  const alunoId = await linha.locator('input.exempt_student_check').getAttribute('value');

  await linha.locator('a.do-exemption').click();
  await expect(page.locator('#exemption-modal')).toBeVisible();

  return { alunoId, resposta: await enviarDispensaComMotivoEmBranco(page) };
}

// A dispensa em lote sai do botão do cabeçalho, que envia os alunos marcados nos checkboxes. O
// input é escondido pelo label estilizado do tema, então quem marca o aluno na tela é o label.
async function pedirDispensaEmLoteComMotivoEmBranco(page, alunoIds) {
  for (const alunoId of alunoIds) {
    await page.locator(`#tr_student_${alunoId} label.checkbox`).click();
  }

  await expect(page.locator('#exemption_students_ids')).toHaveValue(alunoIds.join(','));

  await page.locator('#exempt_students_button').click();
  await expect(page.locator('#exemption-modal')).toBeVisible();

  return enviarDispensaComMotivoEmBranco(page);
}

// As duas primeiras linhas dispensáveis do diário, com o nome que a recusa do lote leva na frente
// da mensagem
async function primeirasLinhasComNota(page) {
  const linhas = linhasDeAlunos(page);
  const total = await linhas.count();
  const escolhidas = [];

  for (let indice = 0; indice < total && escolhidas.length < 2; indice += 1) {
    const linha = linhas.nth(indice);
    const nota = (await campoDeNota(linha).inputValue()).trim();
    const temBotaoDeDispensa = (await linha.locator('a.do-exemption').count()) > 0;

    if (nota !== '' && temBotaoDeDispensa) {
      escolhidas.push({
        alunoId: await linha.locator('input.exempt_student_check').getAttribute('value'),
        nome: (await linha.locator('span.multiline').innerText()).trim(),
        nota
      });
    }
  }

  return escolhidas;
}

test.describe('CT-01: a dispensa recusada avisa o professor e não mexe na linha do aluno', () => {
  test('o motivo da recusa aparece no flash e a nota continua na linha', async ({ page }) => {
    test.skip(!(await abrirDiarioComNotas(page)), 'a base não tem diário completo na turma e disciplina do perfil');

    const linha = await primeiraLinhaComNota(page);
    test.skip(!linha, 'a base não tem aluno com nota lançada e dispensável no diário');

    const notaAntes = (await campoDeNota(linha).inputValue()).trim();
    const avisosAntes = await page.locator('#flash-messages .alert').count();
    const { alunoId, resposta } = await pedirDispensaComMotivoEmBranco(page, linha);

    // A recusa é regra de negócio: volta pela resposta normal da requisição remota, não por erro
    expect(resposta.status()).toBe(200);

    await expect(alertaDeErro(page)).toHaveText(new RegExp(MOTIVO_DA_RECUSA));
    // A página está rolada até o aluno dispensado: o aviso precisa entrar na área visível sozinho
    await expect(alertaDeErro(page)).toBeInViewport();
    // O aviso é acrescentado ao container, então o alerta que já estava lá continua na tela
    await expect(page.locator('#flash-messages .alert')).toHaveCount(avisosAntes + 1);

    const linhaDoAluno = page.locator(`#tr_student_${alunoId}`);
    await expect(campoDeNota(linhaDoAluno)).toHaveValue(notaAntes);
    await expect(linhaDoAluno.locator('.badge-status--exempted')).toHaveCount(0);
    await expect(linhaDoAluno.locator('input.exempt_student_check')).toBeEnabled();
  });
});

test.describe('CT-02: a nota do aluno recusado continua gravada depois de recarregar', () => {
  test('o campo de nota volta preenchido com o valor que estava lançado', async ({ page }) => {
    test.skip(!(await abrirDiarioComNotas(page)), 'a base não tem diário completo na turma e disciplina do perfil');

    const linha = await primeiraLinhaComNota(page);
    test.skip(!linha, 'a base não tem aluno com nota lançada e dispensável no diário');

    const notaAntes = (await campoDeNota(linha).inputValue()).trim();
    const { alunoId } = await pedirDispensaComMotivoEmBranco(page, linha);

    await expect(alertaDeErro(page)).toContainText(MOTIVO_DA_RECUSA);

    await page.reload();

    const linhaDoAluno = page.locator(`#tr_student_${alunoId}`);
    await expect(linhaDoAluno).toBeVisible();
    await expect(campoDeNota(linhaDoAluno)).toHaveValue(notaAntes);
  });
});

test.describe('CT-04: a recusa da dispensa em lote diz de quem é cada recusa', () => {
  test('cada aluno recusado ocupa a própria linha do aviso, sem acumular na tentativa seguinte', async ({
    page
  }) => {
    test.skip(!(await abrirDiarioComNotas(page)), 'a base não tem diário completo na turma e disciplina do perfil');

    const alunos = await primeirasLinhasComNota(page);
    test.skip(alunos.length < 2, 'a base não tem dois alunos com nota lançada e dispensáveis no diário');

    const alunoIds = alunos.map((aluno) => aluno.alunoId);
    const resposta = await pedirDispensaEmLoteComMotivoEmBranco(page, alunoIds);

    expect(resposta.status()).toBe(200);

    // O aviso do lote é um só, com uma linha por aluno recusado: emendadas, o nome de um aluno se
    // mistura com a mensagem do próximo
    const aviso = page.locator('#flash-messages .exemption-refusal-alert');
    const linhasDoAviso = aviso.locator('div');

    await expect(aviso).toHaveCount(1);
    await expect(linhasDoAviso).toHaveCount(alunos.length);
    for (const [indice, aluno] of alunos.entries()) {
      await expect(linhasDoAviso.nth(indice)).toHaveText(`${aluno.nome}: ${MOTIVO_DA_RECUSA}`);
    }

    // A recusa vale para o lote inteiro: nenhuma linha pode sair marcada nem perder o valor
    for (const aluno of alunos) {
      const linhaDoAluno = page.locator(`#tr_student_${aluno.alunoId}`);

      await expect(campoDeNota(linhaDoAluno)).toHaveValue(aluno.nota);
      await expect(linhaDoAluno.locator('.badge-status--exempted')).toHaveCount(0);
      await expect(linhaDoAluno.locator('input.exempt_student_check')).toBeEnabled();
    }

    // A tentativa seguinte substitui o aviso da anterior, em vez de empilhar os dois
    await pedirDispensaEmLoteComMotivoEmBranco(page, alunoIds);

    await expect(page.locator('#flash-messages .exemption-refusal-alert')).toHaveCount(1);
    await expect(page.locator('#flash-messages .exemption-refusal-alert div')).toHaveCount(alunos.length);
  });
});

// CT-03: a dispensa aceita continua limpando a nota e marcando o aluno não é automatizado: ele
// gravaria dispensa na base de demonstração e limparia a nota do aluno. O caminho aceito está
// coberto em spec/controllers/daily_notes_controller_spec.rb, no contexto em que a dispensa é
// gravada. A declaração está no roteiro de docs/e2e.
