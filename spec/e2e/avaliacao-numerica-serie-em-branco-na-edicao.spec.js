const { test, expect } = require('@playwright/test');

// Oráculo: o texto renderizado depois do envio e o estado da avaliação relido na tela de edição.
// A recusa da Série em branco desenha o formulário de novo (mesma URL do envio), com a mensagem do
// campo e as séries gravadas no select; a página genérica de erro do `rescue_from Exception` do
// ApplicationController responde 200 e também tem texto, então o status sozinho não serve.
// O segundo cenário relê a avaliação pela listagem e prova o que a resposta não mostra: a recusa
// não apaga as linhas de `avaliations_grades`.
//
// O campo Séries só aparece com mais de uma entrada na lista do formulário
// (app/assets/javascripts/views/avaliations/form.js.erb:233), e na edição do administrador a lista
// são as séries da própria avaliação (app/controllers/avaliations_controller.rb:557): com as
// avaliações de uma série por turma da base de demonstração, o widget fica escondido para a sessão
// do run, que é de administrador. O envio abaixo é o mesmo do professor - o campo escondido que o
// select preenche vai vazio, que é o que o widget envia quando a pessoa remove todas as séries - e
// o caminho do widget fica no CT-01, em `test.fixme`.
//
// Roteiro: docs/e2e/avaliacao-numerica-serie-em-branco-na-edicao-roteiro.md

const LISTAGEM = '/avaliacoes';
const FORM = 'form.smart-form';
const SERIES = '#avaliation_grade_ids';
const ESCOLHAS_DA_SERIE = '#s2id_avaliation_grade_ids .select2-search-choice';
const DESCRICAO = '#avaliation_description';
const SALVAR = `${FORM} input[type=submit][value="Salvar"]`;
const ALERTA_DO_SERVIDOR = '.alert-danger';

const MENSAGEM_DA_SERIE = 'Série não pode ficar em branco';
const PAGINA_GENERICA = 'Ops! Ocorreu um erro';
const DESCRICAO_EDITADA = 'Avaliação com a série em branco';

const linksDeEdicao = (page) =>
  page.locator('tbody tr').getByRole('link', { name: 'Editar' });

const escolhasDaSerie = (page) => page.locator(ESCOLHAS_DA_SERIE);

// A primeira avaliação da listagem cuja edição desenha o formulário com série gravada. A edição de
// uma avaliação sem regra de avaliação para o ano redireciona para a listagem, e aí o campo não
// existe: o laço passa para a próxima.
async function abrirEdicaoDeUmaAvaliacao(page) {
  await page.goto(LISTAGEM);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

  const caminhos = await linksDeEdicao(page).evaluateAll((links) =>
    links.map((link) => link.getAttribute('href').replace(/\/editar$/, ''))
  );

  expect(caminhos.length, 'a listagem não tem nenhuma avaliação com link Editar').toBeGreaterThan(
    0
  );

  for (const caminho of caminhos) {
    await page.goto(`${caminho}/editar`);
    await page.waitForLoadState('load');

    if ((await page.locator(SERIES).count()) === 0) continue;

    const series = await page.locator(SERIES).inputValue();

    if (series === '') continue;

    await expect(page.locator(FORM)).toBeVisible();

    const nomes = (await escolhasDaSerie(page).allInnerTexts()).map((nome) => nome.trim());

    return {
      caminho,
      descricao: await page.locator(DESCRICAO).inputValue(),
      series,
      nomes
    };
  }

  throw new Error('nenhuma avaliação da listagem abre a edição com série gravada');
}

// O select2 de múltipla escolha escreve as séries escolhidas no input escondido; removê-las todas
// deixa o campo vazio. O JS da tela usa o mesmo caminho ao trocar a turma
// (app/assets/javascripts/views/avaliations/form.js.erb:95).
async function esvaziarSeries(page) {
  await page.evaluate(() => {
    document.getElementById('avaliation_grade_ids').value = '';
  });

  await expect(page.locator(SERIES)).toHaveValue('');
}

// O formulário é enviado por `POST` com `_method=put`, e o `render :edit` responde na URL da
// própria edição. Em desenvolvimento o `rescue_from Exception` não é instalado
// (app/controllers/application_controller.rb:11) e o formulário sem as listas responde 500, com a
// página de exceção do Rails no lugar da tela; em produção a resposta é o redirecionamento para a
// página genérica de erro. Por isso o status entra no oráculo.
async function salvar(page, caminho) {
  const resposta = page.waitForResponse(
    (response) =>
      response.request().method() === 'POST' && new URL(response.url()).pathname === caminho
  );

  await page.locator(SALVAR).click();

  return resposta;
}

test.describe('CT-01: o professor esvazia a Série e o formulário volta com a mensagem', () => {
  // O formulário do professor monta a lista de séries a partir da turma
  // (app/controllers/avaliations_controller.rb:568), e é a turma com mais de uma série que faz o
  // widget aparecer. A base de demonstração não tem login de professor com senha conhecida, e a
  // sessão do run é de administrador, para quem o widget fica escondido com os dados da base.
  test.fixme('a tela volta com o formulário, a mensagem da Série e as séries gravadas', async ({
    page
  }) => {
    const avaliacao = await abrirEdicaoDeUmaAvaliacao(page);

    for (let restantes = avaliacao.nomes.length; restantes > 0; restantes -= 1) {
      await escolhasDaSerie(page).first().locator('.select2-search-choice-close').click();
    }

    await expect(page.locator(SERIES)).toHaveValue('');
    await page.locator(SALVAR).click();

    await expect(page.locator(ALERTA_DO_SERVIDOR)).toContainText(MENSAGEM_DA_SERIE);
    await expect(page.locator(FORM)).toBeVisible();
    await expect(page.locator(SERIES)).toHaveValue(avaliacao.series);
    await expect(page.locator('body')).not.toContainText(PAGINA_GENERICA);
  });
});

test.describe('CT-02: o salvamento com a Série vazia devolve o formulário com a mensagem', () => {
  test('a tela volta com o formulário, a mensagem da Série e as séries gravadas', async ({
    page
  }) => {
    const avaliacao = await abrirEdicaoDeUmaAvaliacao(page);

    await page.locator(DESCRICAO).fill(DESCRICAO_EDITADA);
    await esvaziarSeries(page);

    const resposta = await salvar(page, avaliacao.caminho);

    expect(resposta.status()).toBe(200);
    await expect(page.locator(ALERTA_DO_SERVIDOR)).toContainText(MENSAGEM_DA_SERIE);

    // O formulário desenhado de novo é o da edição, com o que a pessoa digitou e o select de Série
    // montado: não é a página genérica de erro.
    await expect(page.locator(FORM)).toBeVisible();
    await expect(page.locator(SALVAR)).toBeVisible();
    await expect(page.locator(DESCRICAO)).toHaveValue(DESCRICAO_EDITADA);
    await expect(page.locator(SERIES)).toHaveValue(avaliacao.series);
    await expect(escolhasDaSerie(page)).toHaveCount(avaliacao.nomes.length);
    await expect(page.locator('body')).not.toContainText(PAGINA_GENERICA);

    // O erro é desenhado por `render :edit`, e não por redirecionamento.
    expect(new URL(page.url()).pathname).toBe(avaliacao.caminho);
  });
});

test.describe('CT-03: a recusa não apaga as séries gravadas', () => {
  test('a avaliação continua com as séries e a descrição que tinha antes do envio', async ({
    page
  }) => {
    const avaliacao = await abrirEdicaoDeUmaAvaliacao(page);

    await page.locator(DESCRICAO).fill(DESCRICAO_EDITADA);
    await esvaziarSeries(page);
    await salvar(page, avaliacao.caminho);
    await expect(page.locator(ALERTA_DO_SERVIDOR)).toContainText(MENSAGEM_DA_SERIE);

    // A avaliação é relida pela própria tela: a atribuição de `grade_ids` numa avaliação gravada
    // regrava `avaliations_grades` antes do `save`, e a recusa não desfaz a escrita.
    await page.goto(LISTAGEM);
    await page.goto(`${avaliacao.caminho}/editar`);
    await expect(page.locator(FORM)).toBeVisible();

    await expect(page.locator(SERIES)).toHaveValue(avaliacao.series);
    await expect(escolhasDaSerie(page)).toHaveCount(avaliacao.nomes.length);
    await expect(page.locator(DESCRICAO)).toHaveValue(avaliacao.descricao);
  });
});
