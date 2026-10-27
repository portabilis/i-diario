const { test, expect } = require('@playwright/test');

// Oráculo: a resposta das duas rotas de cópia do plano de ensino (status e corpo JSON) e o texto
// que a tela mostra depois do clique. A cópia monta o resultado a partir da turma
// (`KnowledgeAreaTeachingPlanContentsFetcher#base_query` chama `@classroom.unity_id`), então sem
// turma o pedido estourava NoMethodError e a resposta era a página de exceção do Rails (500), com
// a tela sem nenhuma mensagem: o `$.getJSON` do formulário só tinha `.done`.
// Com o conserto o servidor recusa com 422 e a mensagem da turma, e o formulário recusa o clique
// antes de sair.
//
// A turma do perfil do `.env.e2e` é fixa e o campo Turma sai desabilitado quando ela existe
// (`Select2ClassroomInput`), então o estado "sem turma" do relato não é alcançável por clique: os
// cenários de tela esvaziam o campo escondido que o formulário envia, que é o valor que o pedido
// de cópia lê.

const FORMULARIO = '/planos-de-aula-por-areas-de-conhecimento/novo';
const CONTEUDOS = '/planos-de-aula-por-areas-de-conhecimento/teaching_plan_contents';
const OBJETIVOS = '/planos-de-aula-por-areas-de-conhecimento/teaching_plan_objectives';

const MENSAGEM_DA_TURMA = 'É necessário preenchimento da turma para realizar a cópia.';
const AVISO_SEM_REGISTROS =
  'Não foi possível copiar do(a) planos de ensino pois não existem registros para a data informada.';

const TURMA_INEXISTENTE = '2147483647';

const CAMPO_TURMA = '#knowledge_area_lesson_plan_lesson_plan_attributes_classroom_id';
const CAMPO_AREA = '#knowledge_area_lesson_plan_knowledge_area_ids';
const CAMPO_INICIO = '#knowledge_area_lesson_plan_lesson_plan_attributes_start_at';
const CAMPO_FIM = '#knowledge_area_lesson_plan_lesson_plan_attributes_end_at';
const LISTA_DE_CONTEUDOS = '#contents-list li';
const AVISO_CONTEUDOS = '#lesson_plan_copy_from_teaching_plan_alert';

const LINK_CONTEUDOS = '#copy-from-teaching-plan-link';
const LINK_OBJETIVOS = '#copy-from-objectives-teaching-plan-link';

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
  await expect(page.locator(LINK_CONTEUDOS)).toBeVisible();
}

// O estado do relato: o formulário é montado com a turma no campo escondido, e o clique usa o que
// está nele. Esvaziar o campo é o que a sessão sem turma corrente mandava no pedido.
async function esvaziarTurma(page) {
  await page.evaluate((seletor) => {
    document.querySelector(seletor).value = '';
  }, CAMPO_TURMA);

  await expect(page.locator(CAMPO_TURMA)).toHaveValue('');
}

async function escolherPrimeiraAreaDeConhecimento(page) {
  await page.locator(`#s2id_${CAMPO_AREA.replace('#', '')}`).click();

  const opcao = page.locator('#select2-drop .select2-results li').filter({ hasText: /\S/ }).first();

  await expect(opcao).toBeVisible();
  await opcao.click();

  await expect(page.locator(CAMPO_AREA)).toHaveValue(/\d+/);
}

test.describe('CT-01: pedido de conteúdos sem turma', () => {
  test('responde 422 com a mensagem da turma em vez da página de exceção', async ({ page }) => {
    const resposta = await page.goto(urlDaCopia(CONTEUDOS, { knowledge_area_ids: '1', ...datasDeHoje() }));

    expect(resposta.status()).toBe(422);
    expect(await resposta.json()).toEqual({ error: MENSAGEM_DA_TURMA });
  });
});

test.describe('CT-02: pedido de objetivos sem turma', () => {
  test('responde 422 com a mensagem da turma em vez da página de exceção', async ({ page }) => {
    const resposta = await page.goto(urlDaCopia(OBJETIVOS, { knowledge_area_ids: '1', ...datasDeHoje() }));

    expect(resposta.status()).toBe(422);
    expect(await resposta.json()).toEqual({ error: MENSAGEM_DA_TURMA });
  });
});

test.describe('CT-03: pedido com turma inexistente', () => {
  for (const [rota, nome] of [
    [CONTEUDOS, 'conteúdos'],
    [OBJETIVOS, 'objetivos']
  ]) {
    test(`a cópia de ${nome} responde 422 com a mensagem da turma`, async ({ page }) => {
      const resposta = await page.goto(
        urlDaCopia(rota, { classroom_id: TURMA_INEXISTENTE, knowledge_area_ids: '1', ...datasDeHoje() })
      );

      expect(resposta.status()).toBe(422);
      expect(await resposta.json()).toEqual({ error: MENSAGEM_DA_TURMA });
    });
  }
});

test.describe('CT-04: link de conteúdos com a turma vazia', () => {
  test('avisa na faixa de avisos e não chama a rota de cópia', async ({ page }) => {
    const pedidos = [];

    page.on('request', (pedido) => {
      if (pedido.url().includes('teaching_plan_contents')) pedidos.push(pedido.url());
    });

    await abrirFormulario(page);
    await esvaziarTurma(page);
    await page.locator(LINK_CONTEUDOS).click();

    await expect(faixaDeAvisos(page)).toHaveText(MENSAGEM_DA_TURMA);
    expect(pedidos).toEqual([]);
  });
});

test.describe('CT-05: link de objetivos com a turma vazia', () => {
  test('avisa na faixa de avisos e não chama a rota de cópia', async ({ page }) => {
    const pedidos = [];

    page.on('request', (pedido) => {
      if (pedido.url().includes('teaching_plan_objectives')) pedidos.push(pedido.url());
    });

    await abrirFormulario(page);
    await esvaziarTurma(page);
    await page.locator(LINK_OBJETIVOS).click();

    await expect(faixaDeAvisos(page)).toHaveText(MENSAGEM_DA_TURMA);
    expect(pedidos).toEqual([]);
  });
});

test.describe('CT-06: com turma, área e datas a cópia continua sendo pedida', () => {
  test('a requisição sai com a turma do formulário e o servidor responde 200', async ({ page }) => {
    await abrirFormulario(page);
    await escolherPrimeiraAreaDeConhecimento(page);

    const turma = await page.locator(CAMPO_TURMA).inputValue();
    const respostaPrometida = page.waitForResponse((resposta) => resposta.url().includes('teaching_plan_contents'));

    await page.locator(LINK_CONTEUDOS).click();

    const resposta = await respostaPrometida;

    expect(resposta.status()).toBe(200);
    expect(resposta.url()).toContain(`classroom_id=${turma}`);

    const listaPreenchida = page.locator(LISTA_DE_CONTEUDOS).first();
    const avisoDeListaVazia = page.locator(AVISO_CONTEUDOS);

    await expect(async () => {
      const preencheu = (await listaPreenchida.count()) > 0;
      const avisou = await avisoDeListaVazia.isVisible();

      expect(preencheu || avisou).toBe(true);
    }).toPass({ timeout: 15000 });

    if (await avisoDeListaVazia.isVisible()) {
      await expect(avisoDeListaVazia).toContainText(AVISO_SEM_REGISTROS);
    }
  });
});
