const { test, expect } = require('@playwright/test');

// Oráculo: a resposta HTTP e o documento renderizado das cinco telas que leem a unidade do perfil no
// começo da requisição (e, no diário de frequência, o calendário letivo do contexto). Com o perfil
// completo a tela responde 200, é a própria tela (título e formulário principal), o cabeçalho traz a
// unidade, o ano letivo e a turma do perfil e nenhum aviso de contexto aparece. Com o perfil sem
// unidade, e sem calendário letivo no diário de frequência, a requisição termina no Início com o
// aviso do contexto, em vez da página de exceção do Rails.
//
// O perfil é coluna de `users` no banco, não de sessão. As duas listas do seletor de perfil saem da
// própria unidade (`YearsFromUnityFetcher`, `CurrentProfile#classrooms`), e o `CurrentRoleForm` exige
// unidade para administrador, servidor e professor: o perfil sem unidade e o perfil com unidade e sem
// calendário letivo não existem por caminho de tela. Os cenários dos dois estados ficam como
// `test.fixme`, com as asserções escritas, e a lacuna está declarada no roteiro.
//
// Roteiro: docs/e2e/unidade-e-calendario-do-perfil-roteiro.md

const TELAS = [
  {
    caminho: '/diario-de-frequencia/novo',
    titulo: 'Diário de frequência',
    formulario: 'form#new_daily_frequency'
  },
  {
    caminho: '/relatorios/registro-de-frequencia',
    titulo: 'Registro de frequência',
    formulario: 'form#new_attendance_record_report_form'
  },
  {
    caminho: '/relatorios/registro-de-avaliacoes',
    titulo: 'Registro de avaliações numéricas',
    formulario: 'form#new_exam_record_report_form'
  },
  {
    caminho: '/diario-de-avaliacoes',
    titulo: 'Diário de avaliações',
    formulario: 'form#new_filter'
  },
  {
    caminho: '/avaliacoes',
    titulo: 'Avaliações numéricas',
    formulario: 'form#new_filter'
  }
];

const INICIO = '/';
const TITULO_DO_INICIO = 'Início';

const AVISO_DE_UNIDADE = 'É necessário vincular uma unidade ao perfil atual para acessar esse cadastro';
const AVISO_DE_CALENDARIO =
  'É necessário um calendário letivo para a unidade e o ano do perfil atual para acessar esse cadastro';

const AVISOS_DO_LAYOUT = '#flash-messages .alert-danger';

const numeroDoCaso = (indice) => String(indice + 1).padStart(2, '0');

// O aviso do layout chega com o botão de fechar junto do texto; o que interessa é o texto.
async function avisosDoLayout(page) {
  return page.locator(AVISOS_DO_LAYOUT).evaluateAll((nodes) =>
    nodes.map((node) => node.textContent.replace('×', '').trim())
  );
}

// A base de demonstração tem avisos próprios nas telas (a integração com o i-Educar e a falta de
// regra de avaliação da turma), e eles dividem o mesmo bloco do layout: o recorte deixa só os dois
// avisos de contexto, que é o que separa a tela normal da tela que o guard devolveu ao Início.
async function avisosDoContexto(page) {
  const avisos = await avisosDoLayout(page);

  return avisos.filter((aviso) => aviso === AVISO_DE_UNIDADE || aviso === AVISO_DE_CALENDARIO);
}

async function perfilDoCabecalho(page) {
  return page.evaluate(() => ({
    unidade: window.state.current_unity,
    anoLetivo: window.state.current_school_year,
    turma: window.state.current_classroom
  }));
}

for (const [indice, tela] of TELAS.entries()) {
  test.describe(`CT-${numeroDoCaso(indice)}: ${tela.titulo} com o perfil completo`, () => {
    test('abre a tela com a unidade e o calendário letivo do perfil', async ({ page }) => {
      const resposta = await page.goto(tela.caminho);

      expect(resposta.status()).toBe(200);
      await expect(page).toHaveTitle(tela.titulo);
      await expect(page.locator(tela.formulario)).toBeVisible();

      const perfil = await perfilDoCabecalho(page);

      expect(perfil.unidade, 'unidade do perfil no cabeçalho').not.toBeNull();
      expect(perfil.anoLetivo, 'ano letivo do perfil no cabeçalho').not.toBeNull();
      expect(perfil.turma, 'turma do perfil no cabeçalho').not.toBeNull();

      expect(await avisosDoContexto(page)).toEqual([]);
    });
  });
}

// Sem unidade no perfil, as cinco telas devolvem a requisição ao Início com o aviso do contexto em vez
// de chegar à leitura da unidade. O estado não é alcançável pela tela (ver o cabeçalho do arquivo) e
// as asserções ficam escritas para quando houver caminho até ele.
for (const [indice, tela] of TELAS.entries()) {
  test.describe(`CT-${numeroDoCaso(indice + TELAS.length)}: ${tela.titulo} com o perfil sem unidade`, () => {
    test.fixme('volta ao Início com o aviso da unidade em vez da página de exceção', async ({ page }) => {
      const resposta = await page.goto(tela.caminho);

      expect(resposta.status()).toBe(200);
      await expect(page).toHaveTitle(TITULO_DO_INICIO);
      expect(new URL(page.url()).pathname).toBe(INICIO);
      expect(await avisosDoContexto(page)).toEqual([AVISO_DE_UNIDADE]);
    });
  });
}

// O calendário letivo é lido só pelo diário de frequência: sem calendário para a unidade e o ano do
// perfil, é ele que pede o calendário depois de a unidade estar preenchida.
test.describe('CT-11: diário de frequência com a unidade e sem calendário letivo', () => {
  test.fixme('volta ao Início com o aviso do calendário em vez da página de exceção', async ({ page }) => {
    const resposta = await page.goto(TELAS[0].caminho);

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle(TITULO_DO_INICIO);
    expect(new URL(page.url()).pathname).toBe(INICIO);
    expect(await avisosDoContexto(page)).toEqual([AVISO_DE_CALENDARIO]);
  });
});
