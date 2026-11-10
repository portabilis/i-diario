const { test, expect } = require('@playwright/test');

// O id do vínculo com a justificativa de falta chega ao salvamento vindo de um campo oculto
// calculado na abertura da tela. A justificativa pode ser excluída antes do salvamento (outra
// aba, outra sessão ou a rotina que recria as justificativas da frequência), e gravar o id antigo
// viola a chave estrangeira de daily_frequency_students e derruba a transação inteira.
//
// O roteiro reproduz a condição ("a justificativa não existe mais") trocando o valor do campo
// oculto por um id inexistente: o servidor recebe o mesmo que receberia com a justificativa já
// excluída, e nenhum registro da base é removido.
//
// Oráculo: as mensagens de flash que a tela renderiza depois do salvamento. Com o conserto, o
// lançamento da turma é salvo (mensagem de sucesso) e o aviso nomeia só o aluno afetado. Sem o
// conserto, a transação volta e a requisição termina em erro: nenhuma das duas mensagens aparece.
const ID_JUSTIFICATIVA_INEXISTENTE = '999999999';
const MENSAGEM_SUCESSO_LOTE = 'Seu lançamento de frequência em lote foi salvo com sucesso!';
const MENSAGEM_SUCESSO_DIARIA = 'Seu lançamento de frequência foi salvo com sucesso!';
const MENSAGEM_AVISO =
  'A justificativa de falta dos alunos a seguir foi excluída antes do salvamento, ' +
  'e a falta foi registrada como não justificada:';

const formatarData = (data) => {
  const pad = (numero) => String(numero).padStart(2, '0');

  return `${pad(data.getDate())}/${pad(data.getMonth() + 1)}/${data.getFullYear()}`;
};

// O campo de data tem máscara (`data-mask="99/99/9999"`): `fill()` não fixa o valor, então a data
// entra por clique, seleção e digitação, como o inputmask espera. O valor digitado é conferido
// porque o datepicker e a máscara podem reescrever o campo.
async function definirData(page, seletor, valor) {
  const campo = page.locator(seletor);

  for (let tentativa = 0; tentativa < 3; tentativa += 1) {
    await campo.click();
    await campo.press('ControlOrMeta+a');
    await campo.pressSequentially(valor);

    if ((await campo.inputValue()) === valor) {
      return;
    }

    await campo.fill('');
  }

  throw new Error(`não foi possível preencher ${seletor} com ${valor}`);
}

async function anoLetivo(page) {
  const campo = page.locator('input[name="user[current_school_year]"]');

  await expect(campo).toHaveValue(/\d{4}/);

  return Number(await campo.inputValue());
}

async function linhasDaTabela(page, seletorDaLinha) {
  return page.$$eval(seletorDaLinha, (linhas) =>
    linhas
      .map((linha) => {
        const estudante = linha.querySelector('input[name$="[student_id]"]');
        const justificativa = linha.querySelector('.hidden-justified');
        const identificador = linha.querySelector('input[name$="[id]"]');
        const nome = linha.querySelector('td:nth-child(2) span, td:nth-child(2)');

        return {
          estudante: estudante ? estudante.value : null,
          nome: nome ? nome.textContent.trim() : '',
          justificativa: justificativa ? justificativa.value : null,
          justificativaEditavel: Boolean(justificativa) && !justificativa.disabled,
          persistido: Boolean(identificador) && identificador.value !== ''
        };
      })
      .filter((linha) => linha.estudante)
  );
}

// Grava o id inexistente no campo oculto do aluno e devolve o nome que a tela mostra para ele.
async function definirJustificativaInexistente(page, seletorDaLinha, estudante) {
  return page.evaluate(
    ({ seletor, estudante, valor }) => {
      const linhas = Array.from(document.querySelectorAll(seletor));

      for (const linha of linhas) {
        const campo = linha.querySelector('input[name$="[student_id]"]');

        if (!campo || campo.value !== estudante) {
          continue;
        }

        linha.querySelector('.hidden-justified').value = valor;

        const nome = linha.querySelector('td:nth-child(2) span, td:nth-child(2)');

        return nome ? nome.textContent.trim() : '';
      }

      return null;
    },
    { seletor: seletorDaLinha, estudante, valor: ID_JUSTIFICATIVA_INEXISTENTE }
  );
}

// Prefere uma linha já gravada e sem justificativa: é a que o servidor não tem justificativa viva
// para reaplicar, e é a que evita criar registro novo.
async function escolherAlunoSemJustificativa(page, seletorDaLinha) {
  const linhas = await linhasDaTabela(page, seletorDaLinha);
  const semJustificativa = linhas.filter(
    (linha) => linha.justificativaEditavel && linha.justificativa === ''
  );

  expect(
    semJustificativa.length,
    'a tela precisa de ao menos um aluno sem justificativa vigente'
  ).toBeGreaterThan(0);

  return semJustificativa.find((linha) => linha.persistido) || semJustificativa[0];
}

// A célula da tabela mostra o nome social e, na linha de baixo, o nome de registro; o aviso junta
// os dois numa linha só. O oráculo é que todo nome que o professor vê na linha apareça no aviso.
function nomesDaLinha(nome) {
  return nome
    .split('Nome de registro:')
    .map((parte) => parte.trim())
    .filter(Boolean);
}

async function abrirFormularioLote(page) {
  await page.goto('/frequencia-em-lote/novo');
  await expect(page.locator('#frequency_in_batch_form_start_date')).toBeVisible({ timeout: 15000 });

  return anoLetivo(page);
}

async function carregarLote(page, data) {
  const valor = formatarData(data);

  await definirData(page, '#frequency_in_batch_form_start_date', valor);
  await definirData(page, '#frequency_in_batch_form_end_date', valor);
  await page.locator("input[value='Carregar']").click();
  await page.waitForLoadState('load');
}

// O calendário recusa dia não letivo com um flash de erro e volta para o formulário: o cenário
// tenta os dias úteis seguintes até a tabela de alunos ser montada.
async function abrirLoteComAlunos(page) {
  const ano = await abrirFormularioLote(page);
  const data = new Date(ano, 4, 4);

  for (let tentativa = 0; tentativa < 15; tentativa += 1) {
    while (data.getDay() === 0 || data.getDay() === 6) {
      data.setDate(data.getDate() + 1);
    }

    await carregarLote(page, data);

    if (new URL(page.url()).pathname.endsWith('/create_or_update_multiple')) {
      const linhas = await linhasDaTabela(page, '#frequency-batch-form tbody tr');

      if (linhas.length > 1) {
        return data;
      }
    }

    await abrirFormularioLote(page);
    data.setDate(data.getDate() + 1);
  }

  throw new Error('nenhum dia letivo com alunos foi aceito para a frequência em lote');
}

async function salvarLote(page) {
  await page.locator('#save-frequencies-btn').click();
  await expect(page).toHaveURL(/\/frequencia-em-lote\/novo$/, { timeout: 15000 });
}

async function abrirDiaria(page) {
  const abrirFormulario = async () => {
    await page.goto('/diario-de-frequencia/novo');
    await expect(page.locator('#daily_frequency_frequency_date')).toBeVisible({ timeout: 15000 });
  };

  await abrirFormulario();

  const ano = await anoLetivo(page);
  const data = new Date(ano, 4, 4);

  // O calendário pode recusar o dia: o POST volta para o formulário com erro e o cenário tenta o
  // dia útil seguinte, recarregando o formulário para não somar aula no select2 a cada tentativa.
  for (let tentativa = 0; tentativa < 15; tentativa += 1) {
    while (data.getDay() === 0 || data.getDay() === 6) {
      data.setDate(data.getDate() + 1);
    }

    if (tentativa > 0) {
      await abrirFormulario();
    }

    await definirData(page, '#daily_frequency_frequency_date', formatarData(data));

    // A aula é obrigatória: sem ela o POST volta para o formulário com erro de campo obrigatório.
    // A escolha é feita no próprio select2, que é quem preenche o hidden `class_numbers`.
    await page.locator('#s2id_class_numbers').click();
    await page.locator('.select2-drop-multi .select2-results li').first().click();
    await page.locator("input[value='Carregar']").click();
    await page.waitForLoadState('load');

    if (/\/diario-de-frequencia\/edit_multiple\?/.test(page.url())) {
      return data;
    }

    data.setDate(data.getDate() + 1);
  }

  throw new Error('nenhum dia letivo foi aceito para o diário de frequência');
}

test.describe('CT-01: frequência em lote salva a turma e avisa quem ficou sem a justificativa', () => {
  test('com um id de justificativa inexistente o lançamento é gravado e a tela nomeia o aluno', async ({
    page,
  }) => {
    await abrirLoteComAlunos(page);

    const aluno = await escolherAlunoSemJustificativa(page, '#frequency-batch-form tbody tr');

    await definirJustificativaInexistente(page, '#frequency-batch-form tbody tr', aluno.estudante);
    await salvarLote(page);

    const flash = page.locator('#flash-messages');

    await expect(flash).toContainText(MENSAGEM_SUCESSO_LOTE);

    const aviso = flash.locator('.alert-warning');

    await expect(aviso).toContainText(MENSAGEM_AVISO);

    const nomesDoAluno = nomesDaLinha(aluno.nome);

    // Sem nome vindo da linha o laço abaixo não confere nada e o aviso sem nome passaria.
    expect(nomesDoAluno.length, 'a linha do aluno precisa devolver o nome').toBeGreaterThan(0);

    for (const nome of nomesDoAluno) {
      await expect(aviso).toContainText(nome);
    }

    await expect(flash.locator('.alert-danger')).toHaveCount(0);
  });
});

test.describe('CT-02: frequência em lote sem justificativa ausente não avisa', () => {
  test('o lançamento é salvo com sucesso e sem o aviso de justificativa removida', async ({
    page,
  }) => {
    await abrirLoteComAlunos(page);
    await salvarLote(page);

    const flash = page.locator('#flash-messages');

    await expect(flash).toContainText(MENSAGEM_SUCESSO_LOTE);
    await expect(flash.locator('.alert-warning')).toHaveCount(0);
    await expect(flash.locator('.alert-danger')).toHaveCount(0);
  });
});

test.describe('CT-03: diário de frequência salva a turma e avisa quem ficou sem a justificativa', () => {
  test('com um id de justificativa inexistente o lançamento é gravado e a tela nomeia o aluno', async ({
    page,
  }) => {
    await abrirDiaria(page);

    const aluno = await escolherAlunoSemJustificativa(page, 'form.daily_frequency tbody tr');

    await definirJustificativaInexistente(
      page,
      'form.daily_frequency tbody tr',
      aluno.estudante
    );
    await page.locator("form.daily_frequency input[type=submit][value='Salvar']").click();

    const flash = page.locator('#flash-messages');

    await expect(flash).toContainText(MENSAGEM_SUCESSO_DIARIA, { timeout: 15000 });

    const aviso = flash.locator('.alert-warning');

    await expect(aviso).toContainText(MENSAGEM_AVISO);

    const nomesDoAluno = nomesDaLinha(aluno.nome);

    // Sem nome vindo da linha o laço abaixo não confere nada e o aviso sem nome passaria.
    expect(nomesDoAluno.length, 'a linha do aluno precisa devolver o nome').toBeGreaterThan(0);

    for (const nome of nomesDoAluno) {
      await expect(aviso).toContainText(nome);
    }

    await expect(flash.locator('.alert-danger')).toHaveCount(0);
  });
});
