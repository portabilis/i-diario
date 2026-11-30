const { test, expect } = require('@playwright/test');

// Oráculo: a resposta e o documento renderizado das listagens e da visualização de planos por área de
// conhecimento e de planos de aula por disciplina para o perfil do seletor de contexto. Com o perfil
// completo a listagem responde 200, é a própria listagem, e a visualização abre o plano da linha da
// listagem com o formulário dele preenchido. Com o perfil com turma e sem unidade as requisições
// terminam no Início com o aviso pedindo a unidade, em vez de chegar à leitura da unidade do perfil
// (`TeacherClassroomAndDisciplineFetcher.fetch!` devolve nulo, a leitura estoura e o `rescue_from` do
// controller devolve a requisição ao Início com outro aviso).
//
// A listagem de planos de ensino por disciplina, que é a outra tela do mesmo estado, tem spec próprio:
// `planos-de-ensino-por-disciplina-sem-unidade.spec.js`.
//
// O perfil é coluna de `users` no banco, não de sessão. O seletor de perfil exige unidade para
// administrador, servidor e professor (`app/forms/current_role_form.rb`), então o estado "com turma e
// sem unidade" só aparece quando a unidade some do banco depois de escolhida, e o único caminho de
// tela até ele é a edição do vínculo de papel do próprio usuário, que zera o perfil inteiro em
// `User#clear_allocation` (`app/models/user.rb`) e não é restaurável com fidelidade na base que as
// fases seguintes do card usam. Por isso os cenários do perfil sem unidade ficam escritos com
// `test.fixme()`.
// A sessão do professor do E2E também não alcança estas telas: o papel semeado para ele só tem as
// permissões de avaliação conceitual, e a política das telas pede a de planos.
//
// Roteiro: docs/e2e/planos-de-ensino-e-de-aula-sem-unidade-roteiro.md

const LISTAGENS = [
  {
    caminho: '/planos-de-ensino-por-areas-de-conhecimento',
    titulo: 'Planos de ensino por áreas de conhecimento'
  },
  {
    caminho: '/planos-de-aulas-por-disciplina',
    titulo: 'Planos de aula por disciplina'
  },
  {
    caminho: '/planos-de-aula-por-areas-de-conhecimento',
    titulo: 'Planos de aula por áreas de conhecimento'
  }
];

// Das telas deste arquivo, a base de demonstração só oferece um plano na lista do perfil em planos de
// aula por disciplina: as duas de área de conhecimento não têm registro no ano do perfil, e o roteiro
// registra a lacuna da visualização delas.
const LISTA_DE_PLANOS_DE_AULA = '/planos-de-aulas-por-disciplina';
const VISUALIZACAO = /^\/planos-de-aulas-por-disciplina\/\d+$/;

const INICIO = '/';
const TITULO_DO_INICIO = 'Início';

const TABELA = '#resources';
const LINHA_DA_LISTAGEM = '#resources-tbody tr';
const CONTADOR = '#page_entries_info';
const FORMULARIO_DO_PLANO = 'form.smart-form';
const ROTULO_DA_UNIDADE_TEMATICA = 'Unidade temática';

const AVISOS_DO_LAYOUT = '#flash-messages .alert-danger';
const AVISO_DE_UNIDADE = 'É necessário vincular uma unidade ao perfil atual para acessar esse cadastro';

const numeroDoCaso = (indice) => String(indice + 1).padStart(2, '0');

// A base de demonstração tem avisos próprios na tela, e eles dividem o mesmo bloco do layout: o
// recorte deixa só o aviso de contexto, que é o que separa a tela normal da tela que o guard devolveu
// ao Início.
async function avisosDoContexto(page) {
  const avisos = await page
    .locator(AVISOS_DO_LAYOUT)
    .evaluateAll((nodes) => nodes.map((node) => node.textContent.replace('×', '').trim()));

  return avisos.filter((aviso) => aviso === AVISO_DE_UNIDADE);
}

async function abreAListagem(page, caminho, titulo) {
  const resposta = await page.goto(caminho);

  expect(resposta.status()).toBe(200);
  await expect(page).toHaveTitle(titulo);
  await expect(page.locator(TABELA)).toBeVisible();
  await expect(page.locator(CONTADOR)).toContainText('no total');
}

// O plano que o perfil enxerga sai da própria listagem: é o link da linha, o mesmo que a tela oferece
// para a visualização.
async function caminhoDoPlano(page) {
  await abreAListagem(page, LISTA_DE_PLANOS_DE_AULA, 'Planos de aula por disciplina');
  await expect(page.locator(LINHA_DA_LISTAGEM).first()).toBeVisible();

  const links = await page
    .locator(`${LINHA_DA_LISTAGEM} a[href]`)
    .evaluateAll((ancoras) => ancoras.map((ancora) => ancora.getAttribute('href')));

  const caminho = links.find((href) => VISUALIZACAO.test(href || ''));

  expect(caminho, 'a listagem oferece o link da visualização do plano').toBeTruthy();

  return caminho;
}

for (const [indice, listagem] of LISTAGENS.entries()) {
  test.describe(`CT-${numeroDoCaso(indice)}: ${listagem.titulo} com o perfil completo`, () => {
    test('abre a listagem sem aviso de contexto', async ({ page }) => {
      await abreAListagem(page, listagem.caminho, listagem.titulo);

      expect(await avisosDoContexto(page)).toEqual([]);
    });
  });
}

const indiceDaVisualizacao = LISTAGENS.length;

test.describe('CT-04: visualização de plano de aula por disciplina com o perfil completo', () => {
  test('abre o plano da listagem com a unidade temática dele e sem aviso de contexto', async ({ page }) => {
    const caminho = await caminhoDoPlano(page);

    const resposta = await page.goto(caminho);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle('Planos de aula por disciplina');
    expect(new URL(page.url()).pathname).toBe(caminho);

    const formulario = page.locator(FORMULARIO_DO_PLANO);

    await expect(formulario).toBeVisible();
    await expect(formulario).toContainText(ROTULO_DA_UNIDADE_TEMATICA);
    expect(await avisosDoContexto(page)).toEqual([]);
  });
});

// Sem unidade no perfil, as listagens devolvem a requisição ao Início com o aviso do contexto em vez
// de chegar à leitura da unidade. O caminho e o título do Início são os mesmos do estado quebrado,
// então quem separa os dois é o texto do aviso. O estado não é alcançável pela tela (ver o cabeçalho
// do arquivo) e as asserções ficam escritas para quando houver caminho até ele.
for (const [indice, listagem] of LISTAGENS.entries()) {
  test.describe(
    `CT-${numeroDoCaso(indiceDaVisualizacao + 1 + indice)}: ${listagem.titulo} com o perfil sem unidade`,
    () => {
      test.fixme('volta ao Início com o aviso da unidade em vez da página de erro', async ({ page }) => {
        const resposta = await page.goto(listagem.caminho);

        expect(resposta.status()).toBe(200);
        await expect(page).toHaveTitle(TITULO_DO_INICIO);
        expect(new URL(page.url()).pathname).toBe(INICIO);
        expect(await avisosDoContexto(page)).toEqual([AVISO_DE_UNIDADE]);
      });
    }
  );
}

test.describe('CT-08: visualização de plano de aula por disciplina com o perfil sem unidade', () => {
  test.fixme('volta ao Início com o aviso da unidade em vez da página de erro', async ({ page }) => {
    const caminho = await caminhoDoPlano(page);

    const resposta = await page.goto(caminho);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle(TITULO_DO_INICIO);
    expect(new URL(page.url()).pathname).toBe(INICIO);
    expect(await avisosDoContexto(page)).toEqual([AVISO_DE_UNIDADE]);
  });
});
