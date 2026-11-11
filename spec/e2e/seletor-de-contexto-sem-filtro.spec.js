const { test, expect } = require('@playwright/test');

// As seis rotas JSON que montam as opções do seletor de contexto do cabeçalho
// (Unidade, Ano Letivo, Turma, Professor, Disciplina e Perfil do professor). A tela não
// tem página para elas: o multiselect as consome e monta as opções, então o oráculo é o
// corpo da resposta, como na busca de notas do filtro escalar.
const ROTAS = [
  { acao: 'available_unities', chave: 'unities', listaComOpcoes: true },
  { acao: 'available_classrooms', chave: 'classrooms', listaComOpcoes: true },
  { acao: 'available_disciplines', chave: 'disciplines', listaComOpcoes: true },
  { acao: 'available_school_years', chave: 'school_years', listaComOpcoes: true },
  { acao: 'available_teachers', chave: 'teachers', listaComOpcoes: false },
  { acao: 'available_teacher_profiles', chave: 'teacher_profiles', listaComOpcoes: false }
];

const caminhoDaRota = (acao) => `/current_role/${acao}.json`;

// O contexto que a página usa ao abrir é o mesmo que a rota monta sem filtro. Lido do
// estado que o próprio app renderiza, e não de um id fixo do banco de demonstração.
async function contextoAtual(page) {
  await page.goto('/');
  await expect(page).toHaveTitle('Início');

  return page.evaluate(() => ({
    roleId: window.state.current_role.id,
    currentUnityId: window.state.current_unity.id,
    unities: window.state.available_unities
  }));
}

// A rota responde só JSON: o status, o tipo do conteúdo e o corpo são o que distingue o
// conserto do defeito (sem ele, o `nil.slice` levantava e a resposta era a página de
// exceção do Rails, em HTML e com status 500).
async function corpoDaRota(page, url) {
  const resposta = await page.goto(url, { timeout: 30000 });

  expect(resposta.status(), `status da resposta de ${url}`).toBe(200);
  expect(resposta.headers()['content-type'], `content-type da resposta de ${url}`).toContain('application/json');

  return resposta.json();
}

test.describe('CT-01: as seis rotas do seletor de contexto respondem sem o parâmetro de filtro', () => {
  for (const rota of ROTAS) {
    test(`${rota.acao} devolve ${rota.chave}`, async ({ page }) => {
      const corpo = await corpoDaRota(page, caminhoDaRota(rota.acao));

      expect(Object.keys(corpo)).toEqual([rota.chave]);
      expect(Array.isArray(corpo[rota.chave])).toBe(true);

      if (rota.listaComOpcoes) {
        expect(corpo[rota.chave].length).toBeGreaterThan(0);
      }
    });
  }

  test('available_teachers devolve a lista vazia, porque sem filtro não há turma', async ({ page }) => {
    const corpo = await corpoDaRota(page, caminhoDaRota('available_teachers'));

    expect(corpo).toEqual({ teachers: [] });
  });

  test('available_unities devolve as escolas do contexto atual do usuário', async ({ page }) => {
    const contexto = await contextoAtual(page);
    const corpo = await corpoDaRota(page, caminhoDaRota('available_unities'));

    expect(corpo.unities.map((unidade) => unidade.id)).toEqual(contexto.unities.map((unidade) => unidade.id));
  });
});

test.describe('CT-02: filtro escalar é tratado como ausência de filtro', () => {
  test('available_unities com ?filter=abc devolve a mesma lista de sem filtro', async ({ page }) => {
    const semFiltro = await corpoDaRota(page, caminhoDaRota('available_unities'));
    const comEscalar = await corpoDaRota(page, `${caminhoDaRota('available_unities')}?filter=abc`);

    expect(comEscalar).toEqual(semFiltro);
  });
});

test.describe('CT-03: a requisição que leva o filtro legítimo continua devolvendo o mesmo conteúdo', () => {
  test('available_unities com o perfil do usuário devolve a mesma lista de sem filtro', async ({ page }) => {
    const contexto = await contextoAtual(page);
    const semFiltro = await corpoDaRota(page, caminhoDaRota('available_unities'));
    const comFiltro = await corpoDaRota(
      page,
      `${caminhoDaRota('available_unities')}?filter[by_user_role_id]=${contexto.roleId}`
    );

    expect(comFiltro).toEqual(semFiltro);
  });

  test('available_school_years com unidade e perfil devolve os anos letivos da unidade', async ({ page }) => {
    const contexto = await contextoAtual(page);
    const unidade = contexto.unities[0];
    const corpo = await corpoDaRota(
      page,
      `${caminhoDaRota('available_school_years')}?filter[by_unity_id]=${unidade.id}` +
        `&filter[by_user_role_id]=${contexto.roleId}`
    );

    expect(corpo.school_years.length).toBeGreaterThan(0);
  });
});

test.describe('CT-04: o seletor do cabeçalho continua buscando as listas ao trocar a unidade', () => {
  test('a troca de unidade busca o ano letivo pela rota e mostra a unidade escolhida', async ({ page }) => {
    const contexto = await contextoAtual(page);
    // A troca precisa ser de outra unidade. A lista de um administrador vem em ordem
    // alfabética, com a unidade corrente em qualquer posição, então o que separa uma da
    // outra é o id da corrente, não a posição na lista.
    const alvo = contexto.unities.find((unidade) => unidade.id !== contexto.currentUnityId);

    expect(alvo, 'a base precisa de mais de uma escola para o cenário de troca').toBeTruthy();

    await page.locator('#user-info-selector').click();
    await page.locator('#current-unity-container .multiselect').click();

    const respostaPendente = page.waitForResponse(
      (resposta) => resposta.url().includes('available_school_years') && resposta.request().method() === 'GET'
    );

    await page.locator('#current-unity-container .multiselect__option').filter({ hasText: alvo.name }).first().click();

    const resposta = await respostaPendente;

    expect(resposta.status()).toBe(200);
    expect(resposta.url()).toContain(`filter%5Bby_unity_id%5D=${alvo.id}`);
    expect((await resposta.json()).school_years.length).toBeGreaterThan(0);
    await expect(page.locator('#current-unity-container .multiselect__single')).toHaveText(alvo.name);
  });
});
