const { test, expect } = require('@playwright/test');

// Oráculo: o estado do aluno na edição do diário, renderizado pelo servidor a partir do registro
// gravado na avaliação (badge "Dispensado", input somente leitura com o placeholder e o botão
// "Desfazer"), o corpo JSON da busca de notas lançadas e a página do histórico do lote de
// frequência. A dispensa e o desfazer levam a avaliação no corpo da requisição: quando a ação
// obedece a esse parâmetro em vez da avaliação da nota aberta, a dispensa do roteiro cai em outra
// avaliação e o aluno aparece sem dispensa na nota que o professor está editando.

const DIARIO = '/diario-de-avaliacoes';
const NOVO_DIARIO = '/diario-de-avaliacoes/novo';
const BUSCA_NOTAS = '/daily_notes/search';
const ETAPAS = '/daily_notes/fetch_steps.json';
const NOVA_FREQUENCIA = '/diario-de-frequencia/novo';
const LOTE_DE_FREQUENCIA = '/diario-de-frequencia/edit_multiple';
const HISTORICO_DO_LOTE = '/daily_frequency/history_multiple';
const NOVA_FREQUENCIA_EM_LOTE = '/frequencia-em-lote/novo';
const LOTE_EM_LOTE = '/frequencia-em-lote/create_or_update_multiple';
const HISTORICO_DO_LOTE_EM_LOTE = '/frequencia-em-lote/history_multiple';
const HISTORICO_DA_FREQUENCIA = '/daily_frequencies';

// O lote da tela de frequência em lote só carrega em dia com aula alocada no quadro de aulas do
// professor do perfil, e o "Histórico" da tela só aparece quando toda aula do dia já tem
// frequência gravada. As datas abaixo são dias assim no ano letivo do perfil; a primeira que
// render o lote com o "Histórico" é a do cenário.
const DIAS_COM_FREQUENCIA_EM_LOTE = [
  [8, 18], [8, 17], [8, 7], [7, 6], [7, 3], [6, 23], [6, 22], [5, 12], [5, 11], [5, 8], [5, 5], [5, 4],
];
const MOTIVO_DISPENSA = 'Dispensa do roteiro de ponta a ponta';
const SELETOR_HISTORICO = 'a:has-text("Histórico")';

const formatarData = (data) => {
  const pad = (numero) => String(numero).padStart(2, '0');

  return `${pad(data.getDate())}/${pad(data.getMonth() + 1)}/${data.getFullYear()}`;
};

// O campo de data tem máscara (`data-mask="99/99/9999"`): `fill()` não fixa o valor, então a data
// entra por clique, seleção e digitação, como o inputmask espera.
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

// A lista de diários traz um "Editar" por linha; a avaliação e a situação ficam nas células da
// tabela. Os ids saem dos próprios links, então nada aqui depende de id fixo.
async function diariosDaLista(page) {
  await page.goto(DIARIO);

  const linhas = page.locator('#resources-tbody tr');

  await expect(linhas.first()).toBeVisible();

  const total = await linhas.count();
  const diarios = [];

  for (let indice = 0; indice < total; indice += 1) {
    const linha = linhas.nth(indice);
    const edicao = await linha.locator('a.btn-success').getAttribute('href');
    const celulas = linha.locator('td');

    diarios.push({
      edicao: new URL(edicao, 'http://localhost').pathname,
      avaliacao: (await celulas.nth(3).innerText()).trim(),
      situacao: (await celulas.nth(5).innerText()).trim(),
    });
  }

  return diarios;
}

async function abrirDiario(page, diario) {
  await page.goto(diario.edicao);
  await expect(page.locator('form.smart-form').first()).toBeVisible();
}

// A avaliação do diário sai do campo escondido do modal de dispensa, que é o único lugar da tela
// de edição com o id da avaliação.
async function avaliacaoDoDiario(page, diario) {
  await abrirDiario(page, diario);

  const avaliacao = await page.locator('#exemption_avaliation_id').inputValue();

  expect(avaliacao, 'a edição do diário precisa expor a avaliação dela').toMatch(/^\d+$/);

  return avaliacao;
}

async function alunosDoDiario(page) {
  return page.$$eval('tr.student-tr', (linhas) =>
    linhas
      .map((linha) => {
        const estudante = linha.querySelector('input[name$="[student_id]"]');
        const identificador = linha.querySelector('input[name$="[id]"]');
        const nota = linha.querySelector('input[id$="_note"]');
        const badge = linha.querySelector('.student-status-badges');
        const acao = linha.querySelector('a[id^="do_undo_exemption_"]');

        return {
          estudante: estudante ? estudante.value : null,
          gravado: Boolean(identificador && identificador.value !== ''),
          nota: nota ? nota.value : null,
          situacao: badge ? badge.textContent.trim() : '',
          placeholder: nota ? nota.getAttribute('placeholder') : null,
          somenteLeitura: nota ? nota.readOnly : null,
          acao: acao ? acao.getAttribute('title') : null,
          checkboxDesabilitado: Boolean(
            linha.querySelector('input.exempt_student_check')?.disabled
          ),
        };
      })
      .filter((aluno) => aluno.estudante)
  );
}

// O diário escolhido é o que tem aluno na tela e nenhum registro de nota gravado: a dispensa do
// roteiro cria e desfaz só a dispensa, sem zerar nem reescrever nota de aluno da base.
async function diarioSemNotaGravada(page, diarios) {
  for (const diario of diarios) {
    await abrirDiario(page, diario);

    const alunos = await alunosDoDiario(page);

    if (alunos.length > 0 && alunos.every((aluno) => !aluno.gravado)) {
      return { ...diario, alunos };
    }
  }

  return null;
}

// O modal da dispensa é o caminho da tela. A avaliação enviada é sobrescrita no campo escondido
// para reproduzir a requisição que traz a avaliação de outro diário.
async function dispensarAlunoCom(page, diario, aluno, avaliacaoEnviada) {
  await abrirDiario(page, diario);

  await page.locator(`#do_undo_exemption_${aluno.estudante}`).click();
  await expect(page.locator('#exemption-modal')).toBeVisible();

  await page
    .locator('#exemption_avaliation_id')
    .evaluate((campo, avaliacao) => {
      campo.value = avaliacao;
    }, avaliacaoEnviada);

  const motivo = page.locator('#reason');

  // O botão de enviar só sai de desabilitado no `keyup` do motivo, que o `fill` não dispara.
  await motivo.click();
  await motivo.pressSequentially(MOTIVO_DISPENSA);

  await Promise.all([
    page.waitForResponse((resposta) => resposta.url().includes('/exempt_students')),
    page.locator('#exemption-modal button[type="submit"]').click(),
  ]);

  await expect(page.locator('#exemption-modal')).toBeHidden();
}

// O desfazer da tela já carrega a avaliação da nota no link: o valor é trocado para reproduzir a
// requisição que traz a avaliação de outro diário.
async function desfazerDispensaCom(page, aluno, avaliacaoEnviada) {
  const link = page.locator(`#do_undo_exemption_${aluno.estudante}`);

  await link.evaluate((elemento, avaliacao) => {
    const url = new URL(elemento.getAttribute('href'), window.location.origin);

    url.searchParams.set('avaliation_id', avaliacao);
    elemento.setAttribute('href', `${url.pathname}${url.search}`);
  }, avaliacaoEnviada);

  await Promise.all([
    page.waitForResponse((resposta) => resposta.url().includes('/undo_exemption')),
    link.click(),
  ]);
}

// A recusa responde o redirecionamento para a raiz, e o redirecionamento atende tanto a dispensa
// quanto o desfazer: procurar o registro nas duas avaliações do cenário limpa o que a prova
// gravou, com o código corrigido ou com ele revertido.
async function limparDispensa(page, cenario) {
  const { edicao, aluno, avaliacoes } = cenario;

  await abrirDiario(page, { edicao });

  for (const avaliacao of avaliacoes) {
    await page.evaluate(
      async ({ url, estudante, avaliacaoId }) => {
        const token = document.querySelector('meta[name="csrf-token"]');
        const corpo = new URLSearchParams({ avaliation_id: avaliacaoId, student_id: estudante });

        await fetch(url, {
          method: 'POST',
          headers: {
            'X-CSRF-Token': token ? token.content : '',
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: corpo,
        });
      },
      { url: cenario.urlUndo, estudante: aluno, avaliacaoId: avaliacao }
    );
  }
}

// O diário escolhido para a dispensa e os ids do cenário ficam fora do exemplo para a limpeza
// rodar mesmo quando a asserção reprova.
let cenarioDaDispensa = null;

test.afterEach(async ({ page }) => {
  if (!cenarioDaDispensa) {
    return;
  }

  const cenario = cenarioDaDispensa;
  cenarioDaDispensa = null;

  await limparDispensa(page, cenario);
});

test.describe('CT-01: a dispensa grava a avaliação da nota, não a que vem na requisição', () => {
  test('o aluno dispensado aparece como dispensado na nota aberta', async ({ page }) => {
    const diarios = await diariosDaLista(page);
    const diario = await diarioSemNotaGravada(page, diarios);

    test.skip(!diario, 'a base não tem diário com aluno na tela e sem nota gravada na turma do perfil');
    test.skip(diarios.length < 2, 'a base não tem outro diário na turma para de onde tirar uma avaliação alheia');

    const outroDiario = diarios.find((item) => item.edicao !== diario.edicao);
    const avaliacaoAlheia = await avaliacaoDoDiario(page, outroDiario);
    const avaliacaoDaNota = await avaliacaoDoDiario(page, diario);

    expect(avaliacaoAlheia).not.toBe(avaliacaoDaNota);

    const aluno = diario.alunos[0];

    cenarioDaDispensa = {
      edicao: diario.edicao,
      urlUndo: `/diario-de-avaliacoes/${diario.edicao.split('/')[2]}/undo_exemption`,
      aluno: aluno.estudante,
      avaliacoes: [avaliacaoAlheia, avaliacaoDaNota],
    };

    await dispensarAlunoCom(page, diario, aluno, avaliacaoAlheia);

    await abrirDiario(page, diario);

    const depoisDaDispensa = (await alunosDoDiario(page)).find(
      (linha) => linha.estudante === aluno.estudante
    );

    expect(depoisDaDispensa.situacao).toBe('Dispensado');
    expect(depoisDaDispensa.placeholder).toBe('Dispensado');
    expect(depoisDaDispensa.somenteLeitura).toBe(true);
    expect(depoisDaDispensa.acao).toBe('Desfazer');
    expect(depoisDaDispensa.checkboxDesabilitado).toBe(true);
  });
});

test.describe('CT-02: o desfazer da dispensa usa a avaliação da nota, não a que vem na requisição', () => {
  test('o aluno volta a ficar disponível quando a requisição traz a avaliação de outro diário', async ({
    page,
  }) => {
    const diarios = await diariosDaLista(page);
    const diario = await diarioSemNotaGravada(page, diarios);

    test.skip(!diario, 'a base não tem diário com aluno na tela e sem nota gravada na turma do perfil');
    test.skip(diarios.length < 2, 'a base não tem outro diário na turma para de onde tirar uma avaliação alheia');

    const outroDiario = diarios.find((item) => item.edicao !== diario.edicao);
    const avaliacaoAlheia = await avaliacaoDoDiario(page, outroDiario);
    const avaliacaoDaNota = await avaliacaoDoDiario(page, diario);

    expect(avaliacaoAlheia).not.toBe(avaliacaoDaNota);

    const aluno = diario.alunos[0];

    cenarioDaDispensa = {
      edicao: diario.edicao,
      urlUndo: `/diario-de-avaliacoes/${diario.edicao.split('/')[2]}/undo_exemption`,
      aluno: aluno.estudante,
      avaliacoes: [avaliacaoAlheia, avaliacaoDaNota],
    };

    await dispensarAlunoCom(page, diario, aluno, avaliacaoDaNota);

    await abrirDiario(page, diario);

    const dispensado = (await alunosDoDiario(page)).find(
      (linha) => linha.estudante === aluno.estudante
    );

    expect(dispensado.situacao).toBe('Dispensado');

    await desfazerDispensaCom(page, aluno, avaliacaoAlheia);

    await abrirDiario(page, diario);

    const depoisDoDesfazer = (await alunosDoDiario(page)).find(
      (linha) => linha.estudante === aluno.estudante
    );

    expect(depoisDoDesfazer.situacao).toBe('');
    expect(depoisDoDesfazer.placeholder).not.toBe('Dispensado');
    expect(depoisDoDesfazer.somenteLeitura).toBe(false);
    expect(depoisDoDesfazer.acao).toBe('Dispensar');
    expect(depoisDoDesfazer.checkboxDesabilitado).toBe(false);
  });
});

async function anoLetivo(page) {
  const campo = page.locator('input[name="user[current_school_year]"]');

  await expect(campo).toHaveValue(/\d{4}/);

  return Number(await campo.inputValue());
}

// O diário de frequência abre pela tela de lançamento: a data e as aulas são escolhidas nela.
// O lote que interessa é o que tem frequência gravada, porque é ele que oferece o histórico.
async function abrirLoteDeFrequenciaComHistorico(page) {
  await page.goto(NOVA_FREQUENCIA);
  await expect(page.locator('#daily_frequency_frequency_date')).toBeVisible({ timeout: 15000 });

  const data = new Date(await anoLetivo(page), 4, 4);

  for (let tentativa = 0; tentativa < 12; tentativa += 1) {
    while (data.getDay() === 0 || data.getDay() === 6) {
      data.setDate(data.getDate() + 1);
    }

    if (tentativa > 0) {
      await page.goto(NOVA_FREQUENCIA);
      await expect(page.locator('#daily_frequency_frequency_date')).toBeVisible({ timeout: 15000 });
    }

    await definirData(page, '#daily_frequency_frequency_date', formatarData(data));

    const aulas = await page.locator('#class_numbers').evaluate((campo) => {
      const elementos = JSON.parse(campo.dataset.elements || '[]');

      return elementos.map((elemento) => String(elemento.id));
    });

    // A aula entra pelo select2, que é quem preenche o hidden enviado no formulário.
    await page.locator('#class_numbers').evaluate((campo, valores) => {
      window.jQuery(campo).select2('val', valores);
    }, aulas);

    await page.locator("input[value='Carregar']").click();
    await page.waitForLoadState('load');

    if (page.url().includes(LOTE_DE_FREQUENCIA) && (await page.locator(SELETOR_HISTORICO).count()) > 0) {
      return data;
    }

    data.setDate(data.getDate() + 1);
  }

  return null;
}

test.describe('CT-03: o histórico do lote de frequência continua abrindo para quem alcança a turma', () => {
  test('o histórico do lote traz as frequências pedidas', async ({ page }) => {
    test.setTimeout(120000);

    const data = await abrirLoteDeFrequenciaComHistorico(page);

    test.skip(!data, 'a base não tem frequência gravada na turma do perfil para montar o lote');

    const link = page.locator(SELETOR_HISTORICO).first();
    const endereco = await link.getAttribute('href');

    expect(endereco).toContain(HISTORICO_DO_LOTE);

    await link.click();

    // A tela pergunta se o lançamento deve ser salvo antes de sair: o roteiro segue sem salvar,
    // que é a saída que mantém a frequência da base como está.
    const continuarSemSalvar = page.locator('.bootbox .btn', { hasText: 'Continuar sem salvar' });

    try {
      await continuarSemSalvar.waitFor({ state: 'visible', timeout: 5000 });
      await continuarSemSalvar.click();
    } catch (erro) {
      // Sem alteração na tela o link navega direto.
    }

    await page.waitForURL(new RegExp(HISTORICO_DO_LOTE), { timeout: 20000 });

    expect(new URL(page.url()).pathname).toBe(HISTORICO_DO_LOTE);
    expect(page.url()).toContain('daily_frequencies_ids');

    // Cada frequência do lote rende um bloco: a tabela de alterações ou o aviso de que não houve
    // nenhuma. A recusa da autorização terminaria na raiz, sem nenhum dos dois.
    const avisos = page.locator('.alert-warning');
    const tabelas = page.locator('#history');
    const blocos = (await avisos.count()) + (await tabelas.count());

    expect(blocos).toBeGreaterThan(0);
  });
});

// A busca é consumida pelas telas de recuperação para saber se a turma tem nota lançada na etapa:
// o pedido sai de dentro da página para herdar a sessão do navegador.
async function buscarNotasDaEtapa(page, parametros, etapa) {
  const query = new URLSearchParams({
    'filter[by_classroom_id]': parametros.classroom_id,
    'filter[by_unity_id]': parametros.unity_id,
    'filter[by_discipline_id]': parametros.discipline_id,
    'filter[by_step_id]': etapa,
    'filter[with_daily_note_students]': 'true',
    format: 'json',
  });

  return page.evaluate(async (url) => {
    const resposta = await fetch(url);

    return {
      status: resposta.status,
      redirected: resposta.redirected,
      url: resposta.url,
      contentType: resposta.headers.get('content-type'),
      body: await resposta.text(),
    };
  }, `${BUSCA_NOTAS}?${query}`);
}

test.describe('CT-04: a busca de notas lançadas continua respondendo as notas da turma', () => {
  test('as etapas da turma devolvem as notas gravadas sem redirecionar', async ({ page }) => {
    const diarios = await diariosDaLista(page);

    await page.goto(NOVO_DIARIO);
    await expect(page.locator('#daily_note_classroom_id')).toBeAttached();

    const parametros = await page.evaluate(() => ({
      classroom_id: document.querySelector('#daily_note_classroom_id').value,
      unity_id: document.querySelector('#daily_note_unity_id').value,
      discipline_id: document.querySelector('#daily_note_discipline_id').value,
    }));

    const etapas = await page.evaluate(
      (url) => fetch(url).then((resposta) => resposta.json()),
      `${ETAPAS}?classroom_id=${parametros.classroom_id}`
    );

    const numerosDasEtapas = etapas
      .filter((etapa) => etapa.id !== 'empty')
      .map((etapa) => etapa.id.split(':')[0]);

    test.skip(numerosDasEtapas.length === 0, 'a turma do perfil não tem etapa no calendário');

    const respostas = [];

    for (const etapa of numerosDasEtapas) {
      respostas.push(await buscarNotasDaEtapa(page, parametros, etapa));
    }

    for (const resposta of respostas) {
      expect(resposta.status).toBe(200);
      expect(resposta.redirected).toBe(false);
      expect(resposta.contentType).toContain('application/json');
    }

    // O diário escolhido para medir a dispensa é o que a lista da tela oferece: sempre que ele
    // estiver na etapa consultada, a busca tem de devolvê-lo.
    const idsDevolvidos = respostas
      .flatMap((resposta) => JSON.parse(resposta.body).daily_notes || [])
      .map((nota) => nota.id);
    const idsDaLista = diarios.map((diario) => Number(diario.edicao.split('/')[2]));

    expect(idsDevolvidos.filter((id) => idsDaLista.includes(id)).length).toBeGreaterThan(0);
  });
});

// A tela de frequência em lote pede turma, disciplina e o dia: as aulas vêm do quadro de aulas
// do professor do perfil, e o lote só oferece o "Histórico" com as frequências já gravadas.
async function abrirLoteEmLoteComHistorico(page) {
  await page.goto(NOVA_FREQUENCIA_EM_LOTE);
  await expect(page.locator('#frequency_in_batch_form_start_date')).toBeVisible({ timeout: 15000 });

  const ano = await anoLetivo(page);

  for (const [mes, dia] of DIAS_COM_FREQUENCIA_EM_LOTE) {
    await page.goto(NOVA_FREQUENCIA_EM_LOTE);
    await expect(page.locator('#frequency_in_batch_form_start_date')).toBeVisible({ timeout: 15000 });

    const valor = formatarData(new Date(ano, mes - 1, dia));

    await definirData(page, '#frequency_in_batch_form_start_date', valor);
    await definirData(page, '#frequency_in_batch_form_end_date', valor);

    await page.locator("input[value='Carregar']").click();
    await page.waitForLoadState('load');

    const link = page.locator(SELETOR_HISTORICO);

    if (page.url().includes(LOTE_EM_LOTE) && (await link.count()) > 0) {
      return { data: valor, historico: await link.first().getAttribute('href') };
    }
  }

  return null;
}

// A tela monta o endereço do histórico com os ids daquelas frequências: é o que o cenário usa
// para chamar o histórico de uma frequência só, que não tem link próprio em tela.
function idsDoHistorico(endereco) {
  return new URL(endereco, 'http://localhost').searchParams.getAll('daily_frequencies_ids[]');
}

async function blocosDeHistorico(page) {
  return (await page.locator('.alert-warning').count()) + (await page.locator('#history').count());
}

test.describe('CT-07: o histórico da frequência em lote continua abrindo para quem alcança a turma', () => {
  test('o histórico do lote traz as frequências pedidas', async ({ page }) => {
    test.setTimeout(120000);

    const lote = await abrirLoteEmLoteComHistorico(page);

    test.skip(!lote, 'a base não tem frequência gravada em dia alocado no quadro de aulas da turma do perfil');

    const ids = idsDoHistorico(lote.historico);

    expect(ids.length).toBeGreaterThan(0);

    await page.locator(SELETOR_HISTORICO).first().click();

    await page.waitForURL(new RegExp(HISTORICO_DO_LOTE_EM_LOTE), { timeout: 20000 });

    expect(new URL(page.url()).pathname).toBe(HISTORICO_DO_LOTE_EM_LOTE);
    expect(page.url()).toContain('daily_frequencies_ids');

    // A recusa da autorização terminaria na raiz do app, sem bloco nenhum no lugar das frequências.
    expect(await blocosDeHistorico(page)).toBeGreaterThan(0);
  });
});

test.describe('CT-08: o histórico de uma frequência continua abrindo para quem alcança a turma', () => {
  test('o histórico da frequência traz o bloco de alterações dela', async ({ page }) => {
    test.setTimeout(120000);

    const lote = await abrirLoteEmLoteComHistorico(page);

    test.skip(!lote, 'a base não tem frequência gravada em dia alocado no quadro de aulas da turma do perfil');

    const ids = idsDoHistorico(lote.historico);
    const frequencia = ids[0];

    test.skip(!frequencia, 'o lote carregado não expôs o id das frequências');

    await page.goto(`${HISTORICO_DA_FREQUENCIA}/${frequencia}/history`);

    expect(new URL(page.url()).pathname).toBe(`${HISTORICO_DA_FREQUENCIA}/${frequencia}/history`);

    // A tabela de alterações ou o aviso de que não houve nenhuma: a recusa da autorização
    // terminaria na raiz do app, sem nenhum dos dois.
    expect(await blocosDeHistorico(page)).toBeGreaterThan(0);
  });
});

// A recusa depende de um perfil que não alcança a turma, e a sessão deste run é a do
// administrador, que a checagem de alcance libera antes de qualquer consulta. A dispensa também
// só tem tela alcançável pela lista, que filtra pela turma do perfil e não tem registro na base
// de demonstração: os dois cenários ficam cobertos pelos specs de controller.
test.describe('CT-09: o usuário sem vínculo com a turma é recusado nas ações desta correção', () => {
  test.fixme('a dispensa e a frequência da turma fora do alcance respondem recusa', async () => {});
});

test.describe('CT-10: a dispensa de avaliação continua abrindo para quem alcança a turma', () => {
  test.fixme('a edição e o histórico da dispensa abrem para o professor vinculado', async () => {});
});
