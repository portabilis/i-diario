const { test, expect } = require('@playwright/test');

// Oráculo: a resposta HTTP da listagem e o HTML que o navegador recebe. Sem turma e sem disciplina
// no perfil, o filtro padrão da tela chamava `.id` em nil e a resposta era a página de exceção do
// Rails (500); com o conserto a resposta é 200, com os dois filtros em branco e a listagem vazia.
//
// O perfil é coluna de users no banco, não de sessão: enquanto o estado "sem turma" está no ar,
// toda requisição do usuário atende sem turma, e por isso o arquivo se declara serial e pede
// rodada isolada (`npx playwright test spec/e2e/dispensa-de-avaliacao-sem-turma.spec.js`). Ele lê o
// perfil que encontrou no começo e o devolve no fim, inclusive quando a asserção falha.
//
// A turma do perfil do `.env.e2e` é fixa, então o estado "sem turma" só é alcançável pela tela de
// perfil: o campo Turma do perfil oferece a opção em branco para papel que não é de professor, e
// escolher essa opção envia o formulário sem turma e sem disciplina.

const TELA_DA_LISTAGEM = '/dispensa-de-avaliacoes';
const TELA_DA_NOVA_DISPENSA = '/dispensa-de-avaliacoes/novo';
const FORMULARIO_DA_NOVA_DISPENSA = 'form#new_avaliation_exemption';
const ALERTA_DE_TURMA_OBRIGATORIA =
  'É necessário vincular uma turma ao perfil atual para acessar esse cadastro';

const CAMPO_TURMA_DA_LISTAGEM = '[name="filter[by_classroom]"]';
const CAMPO_DISCIPLINA_DA_LISTAGEM = '[name="filter[by_discipline]"]';
const TURMA_ESCOLHIDA = '#s2id_filter_by_classroom .select2-chosen';
const DISCIPLINA_ESCOLHIDA = '#s2id_filter_by_discipline .select2-chosen';
const TEXTO_DA_TURMA_VAZIA = 'Filtrar turma';
const TEXTO_DA_DISCIPLINA_VAZIA = 'Filtrar disciplina';
const LISTA_VAZIA = '#resources-tbody .no_record_found';

const PERFIL = '/conta/editar';
const BOTAO_DO_PERFIL = '#user-role-form .role-selector button';
const CAMPO_TURMA_DO_PERFIL = 'current-classroom-container';

const CAMPOS_DO_PERFIL = [
  ['unity', 'current-unity-container'],
  ['year', 'current-school-year-container'],
  ['classroom', 'current-classroom-container'],
  ['teacher', 'current-teacher-container'],
  ['discipline', 'current-discipline-container']
];

async function abrirSeletorDePerfil(page) {
  const painel = page.locator('#current-role-selector');

  if (!(await painel.isVisible())) {
    await page.locator('#user-info-selector').dispatchEvent('click');
  }

  await expect(painel).toBeVisible();
}

async function rotuloEscolhido(page, container) {
  const rotulo = page.locator(`#${container} .multiselect__single`);

  if (!(await rotulo.count())) return '';

  return (await rotulo.innerText()).trim();
}

async function lerPerfilAtual(page) {
  await page.goto(PERFIL);
  await abrirSeletorDePerfil(page);

  const perfil = {};

  for (const [campo, container] of CAMPOS_DO_PERFIL) {
    perfil[campo] = await rotuloEscolhido(page, container);
  }

  return perfil;
}

// Cada seleção recarrega as opções do campo seguinte, então a escolha só termina quando o campo
// mostra o rótulo escolhido. Enquanto as opções recarregam o campo fica desabilitado e o clique
// não abre a lista, por isso a abertura é tentada de novo.
async function escolher(page, container, rotulo) {
  const campo = page.locator(`#${container} .multiselect`);
  const opcao = page.locator(`#${container} .multiselect__option`, { hasText: rotulo }).first();

  await expect(campo).not.toHaveClass(/multiselect--disabled/, { timeout: 30000 });

  for (let tentativa = 0; tentativa < 5; tentativa += 1) {
    if (await opcao.isVisible()) break;

    await campo.click();
    await page.waitForTimeout(300);
  }

  await expect(opcao).toBeVisible();
  await opcao.click();
  await expect(page.locator(`#${container} .multiselect__single`)).toHaveText(rotulo);
}

async function trocarPerfil(page, perfil) {
  await page.goto(PERFIL);
  await abrirSeletorDePerfil(page);

  // Mudar a unidade zera ano, turma e professor; mudar o ano zera turma e professor.
  for (const [campo, container] of CAMPOS_DO_PERFIL) {
    if (perfil[campo]) await escolher(page, container, perfil[campo]);
  }

  await Promise.all([page.waitForNavigation(), page.locator(BOTAO_DO_PERFIL).click()]);
  await abrirSeletorDePerfil(page);

  for (const [campo, container] of CAMPOS_DO_PERFIL) {
    if (perfil[campo]) await expect(page.locator(`#${container} .multiselect__single`)).toHaveText(perfil[campo]);
  }
}

// A opção em branco é a primeira da lista de turmas para papel que não é de professor, e escolhê-la
// deixa o campo do formulário vazio: o envio grava o perfil sem turma e, junto com ela, sem
// disciplina e sem professor.
// A opção em branco não tem texto e por isso não tem caixa: o clique vai como evento, porque a
// checagem de visibilidade do Playwright nunca a daria como clicável.
async function limparTurmaDoPerfil(page) {
  await page.goto(PERFIL);
  await abrirSeletorDePerfil(page);

  const campo = page.locator(`#${CAMPO_TURMA_DO_PERFIL} .multiselect`);

  await expect(campo).toHaveCount(1);
  await expect(campo).not.toHaveClass(/multiselect--disabled/, { timeout: 30000 });
  await campo.click();

  const opcaoEmBranco = page.locator(`#${CAMPO_TURMA_DO_PERFIL} .multiselect__option`).first();

  await expect(opcaoEmBranco).toHaveCount(1);
  expect((await opcaoEmBranco.textContent()).trim()).toBe('');
  await opcaoEmBranco.dispatchEvent('click');

  await expect(page.locator('#user-role-form input[name="user[current_classroom_id]"]')).toHaveValue('');

  await Promise.all([page.waitForNavigation(), page.locator(BOTAO_DO_PERFIL).click()]);

  await page.goto(PERFIL);
  await abrirSeletorDePerfil(page);
  expect(await rotuloEscolhido(page, CAMPO_TURMA_DO_PERFIL)).toBe('');
}

// A troca de perfil passa por cinco seleções encadeadas e dois envios de formulário, e o teto
// padrão do arquivo de configuração não cabe. Serial porque o caso do segundo bloco depende do
// perfil esvaziado e devolvido.
test.describe.configure({ mode: 'serial', timeout: 240000 });

test.describe('CT-01: listagem com a turma e a disciplina do perfil', () => {
  test('o filtro nasce preenchido com a turma e a disciplina do perfil', async ({ page }) => {
    const resposta = await page.goto(TELA_DA_LISTAGEM);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle('Dispensa de avaliações');

    await expect(page.locator(CAMPO_TURMA_DA_LISTAGEM)).toHaveValue(/^\d+$/);
    await expect(page.locator(CAMPO_DISCIPLINA_DA_LISTAGEM)).toHaveValue(/^\d+$/);
    await expect(page.locator(TURMA_ESCOLHIDA)).not.toHaveText(TEXTO_DA_TURMA_VAZIA);
    await expect(page.locator(DISCIPLINA_ESCOLHIDA)).not.toHaveText(TEXTO_DA_DISCIPLINA_VAZIA);
  });
});

test.describe('CT-02: listagem sem turma e sem disciplina no perfil', () => {
  let perfilDoUsuario;

  test.beforeAll(async ({ browser }) => {
    const page = await browser.newPage();

    perfilDoUsuario = await lerPerfilAtual(page);
    await page.close();
  });

  test.afterAll(async ({ browser }) => {
    const page = await browser.newPage();

    await trocarPerfil(page, perfilDoUsuario);
    await page.close();
  });

  test.beforeEach(async ({ page }) => {
    await limparTurmaDoPerfil(page);
  });

  test('a tela abre com os filtros em branco e a listagem vazia em vez da página de exceção', async ({ page }) => {
    const resposta = await page.goto(TELA_DA_LISTAGEM);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle('Dispensa de avaliações');

    await expect(page.locator(CAMPO_TURMA_DA_LISTAGEM)).toHaveValue('');
    await expect(page.locator(CAMPO_DISCIPLINA_DA_LISTAGEM)).toHaveValue('');
    await expect(page.locator(TURMA_ESCOLHIDA)).toHaveText(TEXTO_DA_TURMA_VAZIA);
    await expect(page.locator(DISCIPLINA_ESCOLHIDA)).toHaveText(TEXTO_DA_DISCIPLINA_VAZIA);
    await expect(page.locator(LISTA_VAZIA)).toBeVisible();
  });
});

// O formulário de nova dispensa é a outra ponta da mesma tela: para quem não é administrador nem
// servidor, as turmas e disciplinas dele saem da série da turma do perfil, e sem turma o usuário é
// levado à página inicial com o alerta. O administrador monta o formulário por busca, sem depender
// da turma do perfil, e é ele que este bloco confere.
// O caso do professor sem turma, que é o defeito relatado, não é alcançável pelo navegador com a
// sessão deste ambiente: o seletor de perfil só oferece os papéis do usuário, e nenhum deles é de
// professor. Ele fica coberto pelo spec de controller e como cenário não verificado abaixo.
test.describe('CT-03: formulário de nova dispensa com o perfil sem turma', () => {
  let perfilDoUsuario;

  test.beforeAll(async ({ browser }) => {
    const page = await browser.newPage();

    perfilDoUsuario = await lerPerfilAtual(page);
    await page.close();
  });

  test.afterAll(async ({ browser }) => {
    const page = await browser.newPage();

    await trocarPerfil(page, perfilDoUsuario);
    await page.close();
  });

  test.beforeEach(async ({ page }) => {
    await limparTurmaDoPerfil(page);
  });

  test('o administrador sem turma no perfil abre o formulário', async ({ page }) => {
    const resposta = await page.goto(TELA_DA_NOVA_DISPENSA);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveURL(new RegExp(`${TELA_DA_NOVA_DISPENSA}$`));
    await expect(page.locator(FORMULARIO_DA_NOVA_DISPENSA)).toBeVisible();
  });

  // A sessão do ambiente autentica um usuário cujo único papel é de administrador, e o seletor de
  // perfil exige turma para o papel de professor: o estado do relato não é alcançável pela tela.
  // O repositório não cria usuário de teste no banco para fechar essa lacuna.
  test.fixme('o professor sem turma no perfil é levado à página inicial com o alerta', async ({ page }) => {
    await page.goto(TELA_DA_NOVA_DISPENSA);

    await expect(page).not.toHaveURL(new RegExp(`${TELA_DA_NOVA_DISPENSA}$`));
    await expect(page.locator('.alert')).toContainText(ALERTA_DE_TURMA_OBRIGATORIA);
  });
});
