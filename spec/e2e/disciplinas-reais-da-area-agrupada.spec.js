const { test, expect } = require('@playwright/test');

// Oráculo: o `data-elements` que o servidor manda para o select2 de disciplina (é dele que o
// select2 monta as opções), o rótulo que o select2 renderiza dessa opção e a coluna Disciplina das
// linhas da listagem.
//
// Numa área do conhecimento que agrupa descritores, o formulário das telas de nota numérica, de
// parecer por disciplina e da cadeia de notas oferece as disciplinas reais da área no lugar da
// agrupadora, e a agrupadora vale como a área inteira nas listagens. O comportamento depende de
// uma área com `group_descriptors` e de um perfil na agrupadora, e a base de demonstração não tem
// nenhum dos dois: zero linhas em `knowledge_areas.group_descriptors` e em `disciplines.grouper`, e
// a sessão do run é de administrador numa disciplina comum. Com esse dado as telas renderizam
// sempre o mesmo, e os cenários da área agrupada ficam em `test.fixme`.
//
// O que este arquivo prende: as nove listagens e as nove telas de cadastro abrem com a disciplina do
// perfil, a lista de opções chega do servidor com o rótulo da disciplina, a coluna Disciplina das
// listagens mostra o nome da disciplina e a edição de um lançamento monta o campo pelo registro. A
// prova do caso da área agrupada é o spec de controller de cada tela, com registro real de agrupadora
// e de descritora.
//
// Roteiro: docs/e2e/disciplinas-reais-da-area-agrupada-roteiro.md

// O id de cada campo é o do input escondido que o `Select2Input` desenha: o filtro da listagem
// (`filter[by_discipline_id]`, `filter[by_discipline]` na dispensa) e o campo do formulário.
const LISTAGENS = [
  { nome: 'Avaliações numéricas', url: '/avaliacoes', filtro: '#filter_by_discipline_id' },
  { nome: 'Diário de avaliações', url: '/diario-de-avaliacoes', filtro: '#filter_by_discipline_id' },
  {
    nome: 'Recuperação de avaliações',
    url: '/diario-de-recuperacoes-de-avaliacoes',
    filtro: '#filter_by_discipline_id'
  },
  {
    nome: 'Recuperação de menor nota',
    url: '/diario-de-recuperacoes-de-avaliacoes-da-menor-nota',
    filtro: '#filter_by_discipline_id'
  },
  { nome: 'Recuperação de etapa', url: '/diario-de-recuperacoes-de-etapas', filtro: '#filter_by_discipline_id' },
  { nome: 'Recuperação final', url: '/diario-de-recuperacoes-finais', filtro: '#filter_by_discipline_id' },
  {
    nome: 'Avaliações complementares',
    url: '/diario-de-avaliacoes-complementares',
    filtro: '#filter_by_discipline_id'
  },
  { nome: 'Dispensa de avaliações', url: '/dispensa-de-avaliacoes', filtro: '#filter_by_discipline' },
  { nome: 'Notas de transferência', url: '/notas-de-transferencia', filtro: '#filter_by_discipline_id' }
];

const FORMULARIOS = [
  { nome: 'Avaliações numéricas', url: '/avaliacoes/novo', campo: '#avaliation_discipline_id' },
  { nome: 'Diário de avaliações', url: '/diario-de-avaliacoes/novo', campo: '#daily_note_discipline_id' },
  {
    nome: 'Recuperação de avaliações',
    url: '/diario-de-recuperacoes-de-avaliacoes/novo',
    campo: '#avaliation_recovery_diary_record_recovery_diary_record_attributes_discipline_id'
  },
  {
    nome: 'Recuperação de menor nota',
    url: '/diario-de-recuperacoes-de-avaliacoes-da-menor-nota/novo',
    campo: '#avaliation_recovery_lowest_note_recovery_diary_record_attributes_discipline_id'
  },
  {
    nome: 'Recuperação de etapa',
    url: '/diario-de-recuperacoes-de-etapas/novo',
    campo: '#school_term_recovery_diary_record_recovery_diary_record_attributes_discipline_id'
  },
  {
    nome: 'Recuperação final',
    url: '/diario-de-recuperacoes-finais/novo',
    campo: '#final_recovery_diary_record_recovery_diary_record_attributes_discipline_id'
  },
  {
    nome: 'Avaliações complementares',
    url: '/diario-de-avaliacoes-complementares/novo',
    campo: '#complementary_exam_discipline_id'
  },
  { nome: 'Dispensa de avaliações', url: '/dispensa-de-avaliacoes/novo', campo: '#avaliation_exemption_discipline_id' },
  { nome: 'Notas de transferência', url: '/notas-de-transferencia/novo', campo: '#transfer_note_discipline_id' }
];

// As duas listagens que têm lançamento na turma do perfil da base demo: são as únicas em que a
// coluna Disciplina tem o que comparar.
const LISTAGENS_COM_LANCAMENTO = LISTAGENS.slice(0, 2);

// Lançamento da base demo na 5º Ano 1 - M, disciplina Ciências (a mesma do perfil da sessão), usado
// para a consulta e a edição do parecer, que não têm listagem de onde partir.
const PARECER_DESCRITIVO = '/avaliacoes-descritivas/44';

const SENTINELA = 'empty';

async function abrirListagem(page, url) {
  await page.goto(url);
  await expect(page.locator('#page_entries_info')).toBeVisible({ timeout: 30000 });
}

async function abrirFormulario(page, url) {
  await page.goto(url);

  return page.locator('form.smart-form');
}

async function opcoesDoCampo(page, seletor) {
  const elementos = await page.locator(seletor).getAttribute('data-elements');

  return elementos ? JSON.parse(elementos) : null;
}

async function valorDoCampo(page, seletor) {
  return page.locator(seletor).inputValue();
}

// O rótulo que o select2 monta para a opção escolhida: é a leitura da mesma opção que o
// `data-elements` traz do servidor.
async function rotuloDoSelect2(page, seletor) {
  const id = await page.locator(seletor).getAttribute('id');
  const rotulo = page.locator(`#s2id_${id} .select2-chosen`).first();

  await expect(rotulo).toBeVisible({ timeout: 15000 });

  return (await rotulo.innerText()).trim();
}

function disciplinaEscolhida(opcoes) {
  return opcoes.filter((opcao) => opcao.id !== SENTINELA);
}

function indiceDaColuna(page, seletorDaTabela, titulo) {
  return page.locator(seletorDaTabela).evaluate((tabela, texto) => {
    const linhas = [...tabela.querySelectorAll('thead tr')];
    const cabecalho = linhas[linhas.length - 1];

    return [...cabecalho.children].findIndex((celula) => celula.innerText.trim() === texto);
  }, titulo);
}

async function celulasDaColuna(page, indice) {
  return page
    .locator('#resources-tbody tr')
    .evaluateAll(
      (linhas, coluna) =>
        linhas.filter((linha) => linha.cells.length > coluna).map((linha) => linha.cells[coluna].innerText.trim()),
      indice
    );
}

async function celulaDoParecerDescritivo(page, titulo) {
  const indice = await page.locator('table').first().evaluate((tabela, texto) => {
    const cabecalho = tabela.querySelector('tr');

    return [...cabecalho.children].findIndex((celula) => celula.innerText.trim() === texto);
  }, titulo);

  expect(indice, 'o cabeçalho do parecer descritivo precisa ter a coluna de disciplina').toBeGreaterThan(-1);

  return page.locator('table').first().evaluate((tabela, coluna) => {
    const linha = tabela.querySelectorAll('tr')[1];

    return linha.children[coluna].innerText.trim();
  }, indice);
}

test.describe('CT-01: as listagens abrem com a disciplina do perfil no filtro', () => {
  test('cada listagem das notas oferece a disciplina do perfil e a mantém escolhida no filtro', async ({ page }) => {
    // Nove navegações numa só prova: o teto do projeto (60 s) é para um fluxo de tela, não para a
    // varredura das nove telas.
    test.setTimeout(240000);

    for (const tela of LISTAGENS) {
      await abrirListagem(page, tela.url);

      const opcoes = await opcoesDoCampo(page, tela.filtro);

      expect(opcoes, `${tela.nome}: o filtro de disciplina precisa ter opções`).not.toBeNull();

      const disciplinas = disciplinaEscolhida(opcoes);

      expect(disciplinas, `${tela.nome}: o filtro precisa oferecer a disciplina do perfil`).toHaveLength(1);
      expect(disciplinas[0].text, `${tela.nome}: a opção precisa ter o nome da disciplina`).not.toBe('');

      // O filtro abre pela disciplina do perfil: o valor escondido é o id dela e o rótulo que o
      // select2 desenha é o nome da mesma opção.
      expect(await valorDoCampo(page, tela.filtro), `${tela.nome}: o filtro abre na disciplina do perfil`).toBe(
        String(disciplinas[0].id)
      );
      expect(await rotuloDoSelect2(page, tela.filtro), `${tela.nome}: o rótulo do filtro`).toBe(disciplinas[0].text);
    }
  });
});

test.describe('CT-02: as telas de cadastro abrem com a disciplina do perfil', () => {
  test('cada formulário carrega o campo Disciplina com a mesma disciplina das listagens', async ({ page }) => {
    test.setTimeout(240000);

    await abrirListagem(page, LISTAGENS[0].url);

    const [disciplinaDoPerfil] = disciplinaEscolhida(await opcoesDoCampo(page, LISTAGENS[0].filtro));

    for (const tela of FORMULARIOS) {
      const formulario = await abrirFormulario(page, tela.url);

      await expect(formulario, `${tela.nome}: o formulário precisa abrir`).toBeVisible({ timeout: 30000 });

      const opcoes = await opcoesDoCampo(page, tela.campo);

      expect(opcoes, `${tela.nome}: o campo de disciplina precisa ter opções`).not.toBeNull();

      const selecionada = disciplinaEscolhida(opcoes).find(
        (opcao) => String(opcao.id) === String(disciplinaDoPerfil.id)
      );

      expect(
        selecionada,
        `${tela.nome}: o campo precisa oferecer a disciplina do perfil (id ${disciplinaDoPerfil.id})`
      ).toBeTruthy();
      expect(selecionada.text, `${tela.nome}: o campo usa o nome da disciplina`).toBe(disciplinaDoPerfil.text);
      expect(await valorDoCampo(page, tela.campo), `${tela.nome}: o campo abre na disciplina do perfil`).toBe(
        String(disciplinaDoPerfil.id)
      );
      expect(await rotuloDoSelect2(page, tela.campo), `${tela.nome}: o rótulo do campo`).toBe(disciplinaDoPerfil.text);
    }
  });
});

test.describe('CT-03: a coluna Disciplina das listagens mostra o nome da disciplina', () => {
  test('as linhas das listagens com lançamento trazem o mesmo nome do filtro, e não em branco', async ({ page }) => {
    for (const tela of LISTAGENS_COM_LANCAMENTO) {
      await abrirListagem(page, tela.url);

      const [disciplinaDoPerfil] = disciplinaEscolhida(await opcoesDoCampo(page, tela.filtro));
      const indice = await indiceDaColuna(page, 'table#resources', 'Disciplina');

      expect(indice, `${tela.nome}: a tabela precisa ter a coluna Disciplina`).toBeGreaterThan(-1);

      const disciplinas = await celulasDaColuna(page, indice);

      expect(disciplinas.length, `${tela.nome}: a listagem da turma do perfil precisa ter lançamento`).toBeGreaterThan(
        0
      );
      expect(
        [...new Set(disciplinas)],
        `${tela.nome}: toda linha mostra o nome da disciplina do filtro`
      ).toEqual([disciplinaDoPerfil.text]);
    }
  });
});

test.describe('CT-04: a consulta e a edição do parecer descritivo mostram o nome da disciplina', () => {
  test('a consulta imprime a disciplina do lançamento', async ({ page }) => {
    await page.goto(PARECER_DESCRITIVO);

    const disciplina = await celulaDoParecerDescritivo(page, 'Disciplina');

    expect(disciplina, 'a consulta do parecer precisa mostrar o nome da disciplina').not.toBe('');
    expect(disciplina, 'a consulta do parecer precisa mostrar o nome da disciplina, não o da área').not.toBe(
      'Área do conhecimento'
    );
  });

  test('a edição imprime a disciplina do lançamento', async ({ page }) => {
    await page.goto(`${PARECER_DESCRITIVO}/editar`);

    const disciplina = await celulaDoParecerDescritivo(page, 'Disciplina');

    expect(disciplina, 'a edição do parecer precisa mostrar o nome da disciplina').not.toBe('');
  });
});

test.describe('CT-09: a edição de um lançamento abre o campo com a disciplina do registro', () => {
  test('o campo fica travado na disciplina do lançamento, com o nome dela', async ({ page }) => {
    await abrirListagem(page, LISTAGENS[0].url);

    const indice = await indiceDaColuna(page, 'table#resources', 'Disciplina');
    const [disciplinaDaLinha] = await celulasDaColuna(page, indice);

    await page.locator('#resources-tbody tr').first().locator('a.btn-success').click();

    const campo = page.locator('#avaliation_discipline_id');

    await expect(page.locator('form.smart-form')).toBeVisible({ timeout: 30000 });

    // A lista do campo na edição vem da disciplina do próprio lançamento, e não das disciplinas da
    // turma: é por ela que o rótulo do select2 sai do nome da disciplina, e não do nome da área.
    const opcoes = disciplinaEscolhida(await opcoesDoCampo(page, '#avaliation_discipline_id'));

    expect(opcoes, 'a edição precisa oferecer a disciplina do lançamento').toHaveLength(1);
    expect(opcoes[0].text, 'a opção precisa ter o nome da disciplina do lançamento').toBe(disciplinaDaLinha);
    expect(await valorDoCampo(page, '#avaliation_discipline_id'), 'o campo abre na disciplina do lançamento').toBe(
      String(opcoes[0].id)
    );
    expect(await rotuloDoSelect2(page, '#avaliation_discipline_id'), 'o rótulo do campo').toBe(disciplinaDaLinha);
    expect(await campo.getAttribute('readonly'), 'o administrador lança na disciplina do perfil').not.toBeNull();
  });
});

test.describe('CT-05: o formulário lista as disciplinas reais da área agrupada', () => {
  // A base de demonstração não tem nenhuma área do conhecimento com `group_descriptors` nem
  // disciplina agrupadora, e o perfil da sessão não está numa agrupadora: sem esse dado o
  // formulário lista a disciplina comum do perfil, com ou sem a mudança. A prova do caso é o spec
  // de controller de cada tela, com registro real de agrupadora e de descritora.
  test.fixme('o professor na agrupadora abre a tela sem disciplina escolhida e com as reais da área', async ({
    page
  }) => {
    await abrirFormulario(page, '/avaliacoes/novo');

    const opcoes = await opcoesDoCampo(page, '#avaliation_discipline_id');

    expect(await valorDoCampo(page, '#avaliation_discipline_id')).toBe('');
    expect(disciplinaEscolhida(opcoes).length).toBeGreaterThan(1);
  });
});

test.describe('CT-06: o filtro pela agrupadora lista a área inteira', () => {
  test.fixme('a listagem da área traz o lançamento da agrupadora e o da disciplina real', async ({ page }) => {
    await abrirListagem(page, '/avaliacoes');

    const disciplinas = await celulasDaColuna(page, await indiceDaColuna(page, 'table#resources', 'Disciplina'));

    expect(new Set(disciplinas).size).toBeGreaterThan(1);
  });
});

test.describe('CT-07: o administrador na agrupadora escolhe a disciplina real no formulário', () => {
  // O perfil da sessão está numa disciplina comum, então o campo continua travado nela: o ramo novo
  // do `Select2DisciplineInput` (o perfil na agrupadora com `without_grouper`) não é alcançado.
  test.fixme('o campo deixa de ser travado e oferece as disciplinas reais do professor na turma', async ({ page }) => {
    await abrirFormulario(page, '/avaliacoes/novo');

    const campo = page.locator('#avaliation_discipline_id');

    expect(await campo.getAttribute('readonly')).toBeNull();
    expect(disciplinaEscolhida(await opcoesDoCampo(page, '#avaliation_discipline_id')).length).toBeGreaterThan(1);
  });
});

test.describe('CT-08: o formulário do parecer descritivo abre com o campo de disciplina', () => {
  // A turma do perfil da sessão não tem regra de avaliação que permita lançamento descritivo: a tela
  // devolve para o início com o aviso da regra antes de desenhar o formulário.
  test.fixme('a tela de cadastro do parecer abre com o campo Disciplina', async ({ page }) => {
    const formulario = await abrirFormulario(page, '/avaliacoes-descritivas/novo');

    await expect(formulario).toBeVisible();
    await expect(page.locator('#descriptive_exam_discipline_id')).toBeVisible();
  });
});
