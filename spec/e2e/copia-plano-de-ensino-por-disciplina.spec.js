const { test, expect } = require('@playwright/test');

// Oráculo: a resposta das duas rotas de cópia do plano de ensino (status e corpo JSON) e, na tela,
// o texto da faixa de avisos e a lista de conteúdos preenchida. A cópia monta o resultado a partir da
// turma (`DisciplineTeachingPlanContentsFetcher#base_query` chama `@classroom.unity_id`), então o
// servidor recusa o pedido sem turma válida ou sem disciplina com 422 e uma mensagem, antes de chamar
// o fetcher, e o formulário recusa o clique antes de pedir a cópia.
//
// A tela abre com a turma e a disciplina do perfil, e os dois campos são os valores que o pedido de
// cópia lê (`$classroom.val()` e `$discipline.val()`): os cenários de tela esvaziam o campo escondido,
// que é o valor que o formulário enviaria.

const FORMULARIO = '/planos-de-aulas-por-disciplina/novo';
const CONTEUDOS = '/planos-de-aulas-por-disciplina/teaching_plan_contents';
const OBJETIVOS = '/planos-de-aulas-por-disciplina/teaching_plan_objectives';

const MENSAGEM_DA_TURMA_E_DA_DISCIPLINA =
  'É necessário preenchimento das disciplinas e turmas para realizar a cópia.';

const TURMA_INEXISTENTE = '2147483647';

// Primeira etapa do calendário de 2026 da unidade, onde a base demo tem o plano de ensino da série
// da turma do perfil para Ciências.
const PRIMEIRA_ETAPA = '15/01/2026';

const CAMPO_TURMA = '#discipline_lesson_plan_lesson_plan_attributes_classroom_id';
const CAMPO_DISCIPLINA = '#discipline_lesson_plan_discipline_id';
const CAMPO_INICIO = '#discipline_lesson_plan_lesson_plan_attributes_start_at';
const CAMPO_FIM = '#discipline_lesson_plan_lesson_plan_attributes_end_at';

const LINK_CONTEUDOS = '#copy-from-teaching-plan-link';
const LINK_OBJETIVOS = '#copy-from-objectives-teaching-plan-link';

const LISTA_DE_CONTEUDOS = '#contents-list li';

const faixaDeAvisos = (page) => page.locator('#flash-messages .alert-danger');

function urlDaCopia(rota, parametros) {
  const query = new URLSearchParams();

  Object.entries(parametros).forEach(([chave, valor]) => query.set(chave, valor));

  return `${rota}?${query.toString()}`;
}

// Datas do dia corrente no formato do formulário; só precisam existir, porque a recusa acontece
// antes de qualquer consulta ao plano de ensino.
function datasDeHoje() {
  const hoje = new Date();
  const dia = String(hoje.getDate()).padStart(2, '0');
  const mes = String(hoje.getMonth() + 1).padStart(2, '0');
  const data = `${dia}/${mes}/${hoje.getFullYear()}`;

  return { start_date: data, end_date: data };
}

async function abrirFormulario(page) {
  await page.goto(FORMULARIO);
  await expect(page.locator('form.smart-form')).toBeVisible({ timeout: 15000 });
  await expect(page.locator(CAMPO_TURMA)).toHaveValue(/\d+/);
  await expect(page.locator(CAMPO_DISCIPLINA)).toHaveValue(/\d+/);
  await expect(page.locator(LINK_CONTEUDOS)).toBeVisible();
}

// Os campos são escritos por JavaScript: o da disciplina é escondido pelo select2, e os de data têm
// máscara, que descarta o valor escrito no campo.
async function escreverNoCampo(page, seletor, valor) {
  await page.evaluate(
    ([campo, novoValor]) => {
      document.querySelector(campo).value = novoValor;
    },
    [seletor, valor]
  );

  await expect(page.locator(seletor)).toHaveValue(valor);
}

test.describe('CT-01: pedido de conteúdos sem turma', () => {
  test('responde 422 com a mensagem em vez da página de exceção', async ({ page }) => {
    await abrirFormulario(page);
    const disciplina = await page.locator(CAMPO_DISCIPLINA).inputValue();

    const resposta = await page.goto(urlDaCopia(CONTEUDOS, { discipline_id: disciplina, ...datasDeHoje() }));

    expect(resposta.status()).toBe(422);
    expect(await resposta.json()).toEqual({ error: MENSAGEM_DA_TURMA_E_DA_DISCIPLINA });
  });
});

test.describe('CT-02: pedido de objetivos sem turma', () => {
  test('responde 422 com a mensagem em vez da página de exceção', async ({ page }) => {
    await abrirFormulario(page);
    const disciplina = await page.locator(CAMPO_DISCIPLINA).inputValue();

    const resposta = await page.goto(urlDaCopia(OBJETIVOS, { discipline_id: disciplina, ...datasDeHoje() }));

    expect(resposta.status()).toBe(422);
    expect(await resposta.json()).toEqual({ error: MENSAGEM_DA_TURMA_E_DA_DISCIPLINA });
  });
});

test.describe('CT-03: pedido com turma inexistente', () => {
  for (const [rota, nome] of [
    [CONTEUDOS, 'conteúdos'],
    [OBJETIVOS, 'objetivos']
  ]) {
    test(`a cópia de ${nome} responde 422 com a mensagem`, async ({ page }) => {
      await abrirFormulario(page);
      const disciplina = await page.locator(CAMPO_DISCIPLINA).inputValue();

      const resposta = await page.goto(
        urlDaCopia(rota, { classroom_id: TURMA_INEXISTENTE, discipline_id: disciplina, ...datasDeHoje() })
      );

      expect(resposta.status()).toBe(422);
      expect(await resposta.json()).toEqual({ error: MENSAGEM_DA_TURMA_E_DA_DISCIPLINA });
    });
  }
});

test.describe('CT-04: pedido sem disciplina', () => {
  for (const [rota, nome] of [
    [CONTEUDOS, 'conteúdos'],
    [OBJETIVOS, 'objetivos']
  ]) {
    test(`a cópia de ${nome} responde 422 com a mensagem, com a disciplina ausente e vazia`, async ({ page }) => {
      await abrirFormulario(page);
      const turma = await page.locator(CAMPO_TURMA).inputValue();

      const semODisciplina = [
        urlDaCopia(rota, { classroom_id: turma, ...datasDeHoje() }),
        urlDaCopia(rota, { classroom_id: turma, discipline_id: '', ...datasDeHoje() })
      ];

      for (const url of semODisciplina) {
        const resposta = await page.goto(url);

        expect(resposta.status()).toBe(422);
        expect(await resposta.json()).toEqual({ error: MENSAGEM_DA_TURMA_E_DA_DISCIPLINA });
      }
    });
  }
});

test.describe('CT-05: link de objetivos com a disciplina vazia', () => {
  test('avisa na faixa de avisos e não chama a rota de cópia', async ({ page }) => {
    const pedidos = [];

    page.on('request', (pedido) => {
      if (pedido.url().includes('teaching_plan_objectives')) pedidos.push(pedido.url());
    });

    await abrirFormulario(page);
    await escreverNoCampo(page, CAMPO_DISCIPLINA, '');
    await page.locator(LINK_OBJETIVOS).click();

    await expect(faixaDeAvisos(page)).toHaveText(MENSAGEM_DA_TURMA_E_DA_DISCIPLINA);
    expect(pedidos).toEqual([]);
  });
});

test.describe('CT-06: com turma, disciplina e datas da primeira etapa', () => {
  test('a cópia é pedida com a turma e a disciplina e preenche a lista de conteúdos', async ({ page }) => {
    await abrirFormulario(page);

    const turma = await page.locator(CAMPO_TURMA).inputValue();
    const disciplina = await page.locator(CAMPO_DISCIPLINA).inputValue();

    await escreverNoCampo(page, CAMPO_INICIO, PRIMEIRA_ETAPA);
    await escreverNoCampo(page, CAMPO_FIM, PRIMEIRA_ETAPA);

    const respostaPrometida = page.waitForResponse((resposta) => resposta.url().includes('teaching_plan_contents'));

    await page.locator(LINK_CONTEUDOS).click();

    const resposta = await respostaPrometida;

    expect(resposta.status()).toBe(200);
    expect(resposta.url()).toContain(`classroom_id=${turma}`);
    expect(resposta.url()).toContain(`discipline_id=${disciplina}`);

    await expect(page.locator(LISTA_DE_CONTEUDOS).first()).toBeVisible({ timeout: 15000 });
  });
});
