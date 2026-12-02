const { test, expect } = require('@playwright/test');

// A busca de alunos da avaliação complementar recebe a data do lançamento no formato da tela. O
// campo de data é mascarado, então o valor sem data escolhida é `__/__/____`: não é vazio e não
// vira data. O oráculo é a resposta da própria busca: o status HTTP e o corpo JSON. A base
// responde a página de exceção do Rails (`Date::Error`, 500), que não tem corpo JSON nenhum; com o
// conserto a resposta é tratada (422 com `{"students":[]}`) e a data válida segue devolvendo a
// lista de alunos.
//
// A busca é disparada pela tela, mas o caminho dela até este endpoint depende de uma avaliação
// complementar configurada para a turma do perfil: sem configuração, o select de avaliação fica
// vazio e a tela nunca chama a busca. A base de demonstração só tem configuração para o ano de
// 2023, e o perfil do E2E é de 2026, então a tela não é o caminho da prova aqui e o pedido vai
// pelo mesmo endpoint, com a mesma sessão e a mesma entidade. O guarda da tela
// (`isValidDate`) é coberto por spec/javascript/complementary_exams_form.test.js.
//
// Roteiro: docs/e2e/avaliacoes-complementares-busca-de-alunos-sem-data-roteiro.md

const BUSCA = '/diario-de-avaliacoes-complementares/fetch_students';

// O perfil corrente vem dos campos escondidos do seletor de perfil, que o layout renderiza em
// qualquer tela. O campo de um item do perfil só existe quando ele está preenchido, e por isso a
// ausência do campo é lida como valor vazio.
async function valorDoPerfil(page, seletor) {
  const campo = page.locator(seletor);

  return (await campo.count()) === 0 ? '' : campo.first().inputValue();
}

async function perfilDoUsuario(page) {
  await page.goto('/');
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

  return {
    turma: await valorDoPerfil(page, 'input[name="user[current_classroom_id]"]'),
    disciplina: await valorDoPerfil(page, 'input[name="user[current_discipline_id]"]'),
    ano: await valorDoPerfil(page, 'input[name="user[current_school_year]"]')
  };
}

// A busca é um GET com os mesmos parâmetros que a tela manda, feito de dentro da página: mesma
// sessão, mesma origem e o mesmo caminho que o AJAX do formulário usa. O formato JSON é o que faz
// o controller responder o dado em vez da página de exceção em HTML. A data sai do perfil, que é
// quem diz o ano letivo da turma.
async function buscarAlunos(page, dataDoPerfil) {
  const perfil = await perfilDoUsuario(page);

  test.skip(
    !perfil.turma || !perfil.disciplina,
    'o perfil do E2E está sem turma ou sem disciplina: a busca de alunos não tem o que consultar'
  );

  const parametros = new URLSearchParams({
    classroom_id: perfil.turma,
    discipline_id: perfil.disciplina,
    date: dataDoPerfil(perfil),
    with_recovery_note_in_step: 'false',
    format: 'json'
  });

  const resposta = await page.evaluate(async (url) => {
    const retorno = await fetch(url, { headers: { Accept: 'application/json' } });

    return { status: retorno.status, body: await retorno.text() };
  }, `${BUSCA}?${parametros}`);

  return resposta;
}

test.describe('CT-01: a data ainda na máscara é recusada sem estourar o servidor', () => {
  test('a busca responde 422 com a lista vazia, e não o erro de data inválida', async ({ page }) => {
    const resposta = await buscarAlunos(page, () => '__/__/____');

    expect(resposta.status).toBe(422);
    expect(JSON.parse(resposta.body)).toEqual({ students: [] });
  });
});

test.describe('CT-02: data que não existe no calendário é recusada do mesmo jeito', () => {
  test('a busca responde 422 com a lista vazia', async ({ page }) => {
    const resposta = await buscarAlunos(page, (perfil) => `31/06/${perfil.ano}`);

    expect(resposta.status).toBe(422);
    expect(JSON.parse(resposta.body)).toEqual({ students: [] });
  });
});

test.describe('CT-03: data válida continua devolvendo a lista de alunos', () => {
  test('a busca responde 200 com os alunos da turma na data', async ({ page }) => {
    const resposta = await buscarAlunos(page, (perfil) => `01/08/${perfil.ano}`);

    expect(resposta.status).toBe(200);

    const corpo = JSON.parse(resposta.body);

    expect(Array.isArray(corpo.students)).toBe(true);
    expect(corpo.students.length).toBeGreaterThan(0);
    expect(corpo.students[0]).toHaveProperty('student.name');
  });
});
