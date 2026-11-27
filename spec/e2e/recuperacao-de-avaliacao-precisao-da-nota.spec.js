const { test, expect } = require('@playwright/test');

// Oráculo: o documento renderizado. O `data-scale` da tabela de alunos e o `data-inputmask` de cada
// campo de nota dizem de qual configuração de avaliação o servidor tirou a precisão, e o valor que a
// nota já salva aparece no campo diz se a casa decimal sobreviveu à carga da página.
//
// A precisão da nota da recuperação de avaliação vem da configuração de avaliação da própria
// avaliação recuperada, que é a escala em que as notas do diário foram lançadas; a configuração da
// turma do perfil só serve de reserva para um diário que ainda não tem avaliação
// (app/controllers/avaliation_recovery_diary_records_controller.rb:246).
// A tela de "novo" da mesma controller lê a configuração do perfil, e é dela que sai o contraste:
// na base de demonstração o diário usado aqui é de outra turma e de outra configuração, com 1 casa
// decimal, e o perfil da sessão está numa turma de 2 casas.
//
// O CT-01 é o defeito do relato, uma edição que abre com a turma do perfil sem configuração de
// avaliação no ano. A base de demonstração não tem perfil assim: os anos das turmas são 2022 a 2026
// e todo ano dessa faixa tem configuração geral de avaliação, então
// TestSettingFetcher.current nunca devolve nil aqui. O cenário fica em test.fixme e a regressão do
// nulo é coberta por spec/controllers/avaliation_recovery_diary_records_controller_spec.rb, no
// describe `#number_of_decimal_places`.
//
// Roteiro: docs/e2e/recuperacao-de-avaliacao-precisao-da-nota-roteiro.md

const NOVO = '/diario-de-recuperacoes-de-avaliacoes/novo';
const EDICAO = '/diario-de-recuperacoes-de-avaliacoes/1/editar';

const ALUNOS = '#recovery-diary-record-students';
const NOTA = `${ALUNOS} input[name*="[score]"]`;
const PAGINA_GENERICA = 'Ops! Ocorreu um erro';

// A precisão com que o servidor desenhou o formulário.
const precisao = (page) =>
  page.locator(ALUNOS).getAttribute('data-scale').then((scale) => Number(scale));

// O `inputmask` que o campo de cada nota carrega, no formato `'digits': 2`.
const mascarasDasNotas = (page) =>
  page
    .locator(NOTA)
    .evaluateAll((inputs) => inputs.map((input) => input.dataset.inputmask));

async function abrirTela(page, path) {
  const response = await page.goto(path);
  expect(response.status()).toBe(200);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

  return response;
}

test.describe('precisão da nota no diário de recuperações de avaliações', () => {
  test.fixme('CT-01: a edição abre com a turma do perfil sem configuração de avaliação', async ({
    page,
  }) => {
    // Precisa de um perfil cuja turma corrente não tenha configuração de avaliação no ano: sem
    // ela, a edição devolvia a página genérica de erro no lugar do formulário.
    await abrirTela(page, EDICAO);

    await expect(page.locator('form.smart-form')).toBeVisible();
    await expect(page.locator('body')).not.toContainText(PAGINA_GENERICA);
  });

  test('CT-02: a edição usa a precisão da avaliação recuperada, e não a da turma do perfil', async ({
    page,
  }) => {
    await abrirTela(page, NOVO);

    // A precisão do perfil, lida na tela que ainda monta o formulário pela configuração da turma
    // corrente.
    const precisaoDoPerfil = await precisao(page);
    expect(precisaoDoPerfil).toBeGreaterThan(0);

    await abrirTela(page, EDICAO);

    const precisaoDoRegistro = await precisao(page);
    const mascaras = await mascarasDasNotas(page);

    // O diário é de outra configuração: a tela abre com a dela, e não com a do perfil.
    expect(precisaoDoRegistro).not.toBe(precisaoDoPerfil);
    expect(mascaras.length).toBeGreaterThan(0);
    expect(mascaras).toEqual(
      mascaras.map(() => `'digits': ${precisaoDoRegistro}`)
    );

    // A nota já salva aparece com a casa decimal da escala do diário: o formulário não trunca o
    // valor na carga da página.
    const notasPreenchidas = await page
      .locator(NOTA)
      .evaluateAll((inputs) => inputs.map((input) => input.value).filter(Boolean));

    expect(notasPreenchidas.length).toBeGreaterThan(0);

    for (const nota of notasPreenchidas) {
      const casas = nota.split(',')[1] || '';
      expect(casas.length).toBeLessThanOrEqual(precisaoDoRegistro);
      expect(nota).toContain(',');
    }
  });
});
