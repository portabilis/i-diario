const { test, expect } = require('@playwright/test');

// Oráculo: o status e o corpo da busca de disciplinas do ramo conceitual, a mesma requisição que o
// formulário do diário de avaliações conceituais faz ao trocar o aluno
// (app/assets/javascripts/views/conceptual_exams/form.js, `fetchDisciplines`). Com o defeito a ação
// estoura ao ler a série do aluno em `classrooms_grades` e a tela mostra "Ocorreu um erro ao buscar
// as disciplinas da turma selecionada."; com o conserto responde 200 com a lista vazia, e a tabela
// fica com o aviso de nenhuma disciplina.
//
// O caminho de escolher na tela o aluno que dispara o defeito não existe na base de demonstração:
// `fetch_students` só devolve aluno entrelaçado a uma série da turma
// (app/services/student_enrollments_list.rb) e nenhuma turma da base tem aluno da lista sem
// `classrooms_grades`. O caso é exercitado pelo endpoint, com os alunos da rede que não estão na
// lista da turma, e os alunos da turma entram como controle.
//
// A diferença entre "está na lista do formulário" e "tem série na turma" não é exata: a lista
// também filtra por data e disciplina, então um aluno enturmado pode ficar fora dela. Por isso o
// oráculo aqui é a ação responder uma lista, e não o conteúdo dela - o contrato de lista vazia
// para aluno sem série é do spec de controller, que monta o cenário exato.
//
// Roteiro: docs/e2e/avaliacao-conceitual-disciplinas-aluno-sem-serie-roteiro.md

const LISTAGEM = '/diario-de-avaliacoes-conceituais';
const PASSOS_DA_TURMA = '/diario-de-avaliacoes-conceituais/find_step_number_by_classroom';
const ALUNOS_DA_TURMA = '/diario-de-avaliacoes-conceituais/fetch_students';
const ALUNOS_DA_REDE = '/alunos/search_autocomplete';
const DISCIPLINAS = '/disciplinas';

// O campo Data do formulário é texto no formato do locale, e é ele que vai ao `fetch_students`.
function hojeNaTela() {
  const hoje = new Date();

  return [
    String(hoje.getDate()).padStart(2, '0'),
    String(hoje.getMonth() + 1).padStart(2, '0'),
    hoje.getFullYear()
  ].join('/');
}

// A requisição sai da própria página, com a sessão do navegador: é o mesmo caminho da tela, que
// busca as disciplinas por `$.ajax`.
async function jsonDaRota(page, rota, params) {
  const consulta = new URLSearchParams({ ...params, format: 'json' }).toString();
  const resposta = await page.evaluate(async (url) => {
    const retorno = await fetch(url, { headers: { Accept: 'application/json' } });

    return { status: retorno.status, corpo: await retorno.text() };
  }, `${rota}?${consulta}`);

  expect(resposta.status, `GET ${rota} respondeu ${resposta.status}: ${resposta.corpo}`).toBe(200);

  return JSON.parse(resposta.corpo);
}

// A turma, a disciplina e o professor correntes da sessão saem do estado que o layout publica para
// a tela. Sem professor a ação devolve antes do ramo conceitual, e o cenário não seria exercitado.
async function perfilDaSessao(page) {
  await page.goto(LISTAGEM);
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

  return page.evaluate(() => ({
    classroomId: window.state.current_classroom && window.state.current_classroom.id,
    disciplineId: window.state.current_discipline && window.state.current_discipline.id,
    teacherId: window.state.current_teacher && window.state.current_teacher.id
  }));
}

test.describe('CT-01: a busca de disciplinas responde uma lista para aluno fora da lista da turma', () => {
  test('o aluno fora da lista da turma recebe uma lista, e nenhum aluno faz a ação estourar', async ({
    page
  }) => {
    const perfil = await perfilDaSessao(page);

    expect(perfil.teacherId, 'a sessão do E2E precisa de professor corrente').not.toBeNull();
    expect(perfil.classroomId, 'a sessão do E2E precisa de turma corrente').not.toBeNull();

    const passos = await jsonDaRota(page, PASSOS_DA_TURMA, { classroom_id: perfil.classroomId });

    expect(passos.length, 'a turma do perfil precisa de etapa no calendário').toBeGreaterThan(0);

    const alunosDaTurma = (
      await jsonDaRota(page, ALUNOS_DA_TURMA, {
        classroom_id: perfil.classroomId,
        discipline_id: perfil.disciplineId,
        date: hojeNaTela()
      })
    ).students.map((aluno) => aluno.student_id);

    const alunosDaRede = (await jsonDaRota(page, ALUNOS_DA_REDE, { q: 'a' })).map((aluno) => aluno.id);
    const alunosForaDaLista = alunosDaRede.filter((id) => !alunosDaTurma.includes(id)).slice(0, 5);

    expect(
      alunosForaDaLista.length,
      'a base não tem aluno da rede fora da lista da turma do perfil'
    ).toBeGreaterThan(0);

    const disciplinasDoAluno = (studentId) =>
      jsonDaRota(page, DISCIPLINAS, {
        classroom_id: perfil.classroomId,
        step_id: passos[0].id,
        conceptual: true,
        student_id: studentId
      });

    // Controle: os alunos da própria lista continuam recebendo lista, sem estouro.
    for (const studentId of alunosDaTurma.slice(0, 2)) {
      expect(await disciplinasDoAluno(studentId), `aluno ${studentId} da turma`).toBeInstanceOf(Array);
    }

    // Aluno escolhido fora da lista da turma: a ação responde uma lista, e não o erro que a tela
    // mostrava. Sem a série dele não há matriz para filtrar as disciplinas, então a lista pode vir
    // vazia - o que não pode é a busca estourar.
    for (const studentId of alunosForaDaLista) {
      expect(
        await disciplinasDoAluno(studentId),
        `o aluno ${studentId} está fora da lista da turma e a busca precisa responder uma lista`
      ).toBeInstanceOf(Array);
    }
  });
});
