const { test, expect } = require('@playwright/test');

// Oráculo: o documento renderizado do diário de frequência. A linha do aluno em busca ativa chega
// ao navegador com a decisão do servidor (`data-ignore-student="false"`) e com o checkbox de
// presença habilitado, igual ao das demais linhas. Com o defeito o script da tela travava a linha
// pelo badge de situação, e o aluno em busca ativa aparecia com o badge e sem poder lançar
// frequência: a linha não trazia a decisão do servidor e, com a configuração geral "Tipo de
// ensino" ativa, o checkbox e a modalidade de ensino saíam desabilitados.
//
// O cenário não grava nada: confere o estado da linha antes do salvamento.
//
// A turma, a disciplina e o período saem do próprio perfil do usuário da sessão, na tela de
// abertura do diário: o diário recusa turma diferente da do perfil, e id fixo amarraria o spec a
// um perfil específico da base demo.

const TELA_DE_ABERTURA = '/diario-de-frequencia/novo';
const TELA_DA_CHAMADA = '/diario-de-frequencia/edit_multiple';

// Dia letivo de 2026 dentro da terceira etapa do calendário da turma do perfil, com a aluna em
// busca ativa em andamento desde 01/09/2026.
const DIA_LETIVO = '15/09/2026';
const AULA = '1';

const LINHA_DO_ALUNO = 'tr.nested-fields';
const BADGE_DE_BUSCA_ATIVA = '.badge-status--active-search';

async function perfilDaChamada(page) {
  await page.goto(TELA_DE_ABERTURA);
  await expect(page.locator('#daily_frequency_frequency_date')).toBeVisible({ timeout: 15000 });

  const valorDe = async (campo) => page.locator(`input[name="${campo}"]`).inputValue();

  return {
    unidade: await valorDe('user[current_unity_id]'),
    turma: await valorDe('user[current_classroom_id]'),
    disciplina: await valorDe('user[current_discipline_id]'),
    periodo: await valorDe('daily_frequency[period]')
  };
}

function urlDaChamada(perfil) {
  const query = new URLSearchParams();

  query.set('daily_frequency[unity_id]', perfil.unidade);
  query.set('daily_frequency[classroom_id]', perfil.turma);
  query.set('daily_frequency[frequency_date]', DIA_LETIVO);
  query.set('daily_frequency[discipline_id]', perfil.disciplina);
  query.set('daily_frequency[period]', perfil.periodo);
  query.append('class_numbers[]', AULA);

  return `${TELA_DA_CHAMADA}?${query.toString()}`;
}

test.describe('CT-01: aluno em busca ativa no diário de frequência', () => {
  test('a aluna em busca ativa continua com o lançamento liberado', async ({ page }) => {
    const perfil = await perfilDaChamada(page);
    const resposta = await page.goto(urlDaChamada(perfil));

    expect(resposta.status()).toBe(200);
    await expect(page).toHaveTitle('Diário de frequência');

    const linhaEmBuscaAtiva = page
      .locator(LINHA_DO_ALUNO)
      .filter({ has: page.locator(BADGE_DE_BUSCA_ATIVA) });

    await expect(
      linhaEmBuscaAtiva,
      'a base precisa de um aluno em busca ativa na turma e na data do cenário'
    ).toHaveCount(1);

    await expect(linhaEmBuscaAtiva).toHaveAttribute('data-ignore-student', 'false');
    await expect(linhaEmBuscaAtiva.locator('[data-id="checkbox-id"]')).toBeEnabled();

    // O select de modalidade de ensino só é renderizado com a configuração geral "Tipo de ensino"
    // ativa, e é nele que o script da tela se apoiava para rodar: quando ele existe, também não
    // pode sair travado.
    const modalidadeDeEnsino = linhaEmBuscaAtiva.locator('[data-id="type_of_teaching"]');

    if (await modalidadeDeEnsino.count()) {
      await expect(modalidadeDeEnsino).toBeEnabled();
    }
  });
});
