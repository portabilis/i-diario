const { test, expect } = require('@playwright/test');

// Oráculo: a resposta HTTP e o HTML que o navegador recebe na tela do relatório. O formulário monta
// a lista de alunos com a turma do perfil e, sem turma, o `classroom_id` nulo chegava à consulta de
// matrículas, que estourava: a resposta era a página de exceção do Rails (500). Com a guarda, a
// resposta é 200 com o formulário, a Turma em branco e a lista de alunos vazia; no envio sem turma,
// a validação do formulário responde na própria tela em vez de estourar no mesmo ponto.
//
// O perfil é coluna de users no banco, não de sessão: enquanto o estado "sem turma" está no ar,
// toda requisição do usuário atende sem turma, e por isso o arquivo se declara serial e pede
// rodada isolada (`npx playwright test spec/e2e/registro-de-notas-parciais-perfil-sem-turma.spec.js`).
// Ele lê o perfil que encontrou no começo e o devolve no fim, inclusive quando a asserção falha.
//
// Roteiro: docs/e2e/registro-de-notas-parciais-perfil-sem-turma-roteiro.md

const TELA_DO_RELATORIO = '/relatorios/registro-de-notas-parciais';
const TITULO_DO_RELATORIO = 'Registro de notas parciais';

const PERFIL = '/conta/editar';
const BOTAO_DO_PERFIL = '#user-role-form .role-selector button';
const CAMPO_TURMA_DO_PERFIL = 'current-classroom-container';

const CAMPO_TURMA_DO_FORMULARIO = '#partial_score_record_report_form_classroom_id';
const CAMPO_ALUNO_DO_FORMULARIO = '#partial_score_record_report_form_students_ids';
const ERRO_DO_CAMPO_TURMA = '.control-group.partial_score_record_report_form_classroom_id .help-inline';
const BOTAO_IMPRIMIR = 'form.smart-form input[type=submit]';
const MENSAGEM_DA_TURMA = 'não pode ficar em branco';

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

test.describe('CT-01: relatório com a turma do perfil', () => {
  test('o formulário abre com a turma e a lista de alunos do perfil', async ({ page }) => {
    const resposta = await page.goto(TELA_DO_RELATORIO);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle(TITULO_DO_RELATORIO);

    await expect(page.locator(CAMPO_TURMA_DO_FORMULARIO)).toHaveValue(/^\d+$/);

    // O primeiro elemento da lista é a própria opção em branco do select2: com turma, os alunos da
    // turma vêm depois dela.
    const alunos = JSON.parse(await page.locator(CAMPO_ALUNO_DO_FORMULARIO).getAttribute('data-elements'));

    expect(alunos.length).toBeGreaterThan(1);
  });
});

test.describe('CT-02: relatório com o perfil sem turma', () => {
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

  test('o formulário abre com a turma em branco e a lista de alunos vazia em vez da página de exceção', async ({
    page
  }) => {
    const resposta = await page.goto(TELA_DO_RELATORIO);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle(TITULO_DO_RELATORIO);
    await expect(page.locator('form.smart-form')).toBeVisible();

    await expect(page.locator(CAMPO_TURMA_DO_FORMULARIO)).toHaveValue('');
    expect(await page.locator(CAMPO_ALUNO_DO_FORMULARIO).getAttribute('data-elements')).toBe('[]');
  });

  test('o envio sem turma devolve o formulário com a mensagem do campo em vez da página de exceção', async ({
    page
  }) => {
    await page.goto(TELA_DO_RELATORIO);

    // O formulário abre em outra aba: a resposta do envio é a página que ela carrega.
    const [abaDoEnvio] = await Promise.all([
      page.context().waitForEvent('page'),
      page.locator(BOTAO_IMPRIMIR).click()
    ]);

    await abaDoEnvio.waitForLoadState();

    await expect(abaDoEnvio).toHaveTitle(TITULO_DO_RELATORIO);
    await expect(abaDoEnvio.locator(ERRO_DO_CAMPO_TURMA)).toHaveText(MENSAGEM_DA_TURMA);
    await expect(abaDoEnvio.locator(CAMPO_TURMA_DO_FORMULARIO)).toHaveValue('');

    await abaDoEnvio.close();
  });
});
