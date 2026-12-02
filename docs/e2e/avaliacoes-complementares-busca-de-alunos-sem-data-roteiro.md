# Roteiro E2E: busca de alunos da avaliação complementar sem data válida

## Contexto

A busca de alunos da avaliação complementar (`/diario-de-avaliacoes-complementares/fetch_students`, `ComplementaryExamsController#fetch_students`) recebe a data do lançamento no formato da tela (`dd/mm/aaaa`).
O campo de data do formulário (`/diario-de-avaliacoes-complementares/novo`, `app/views/complementary_exams/_form.html.erb`) é mascarado com `99/99/9999` (`app/assets/javascripts/masks.js`), e o valor sem data escolhida é `__/__/____`.
Esse valor não é vazio e não se converte em data: o `params[:date].to_date` do controller levantava `Date::Error` e a busca respondia 500.

O conserto tem dois lados:

- o servidor converte a data com o `parse_date` da concern `DateValidation` e responde `422` com `{ "students": [] }` quando ela não se converte, o mesmo padrão de `ConceptualExamsController#fetch_students`;
- a tela só chama a busca quando a data passa no `isValidDate` de `app/assets/javascripts/date.js`, então a requisição deixa de sair com a máscara.

**Oráculo:** a resposta da própria busca, pelo status HTTP e pelo corpo JSON.
Com o defeito, a resposta é a página de exceção do Rails (`Date::Error in ComplementaryExamsController#fetch_students`, 500), que não tem corpo JSON.
Com o conserto, a resposta é `422` com `{"students":[]}` para data que não se converte e `200` com a lista de alunos para data válida, que é o que separa o comportamento consertado do defeituoso.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run, com a base de demonstração (`demo.localhost`).
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Perfil com turma e disciplina correntes, lidos dos campos escondidos do seletor de perfil (`input[name="user[current_classroom_id]"]`, `input[name="user[current_discipline_id]"]` e `input[name="user[current_school_year]"]`); sem eles a busca não tem o que consultar e o cenário é pulado.
- A turma do perfil (6º Ano 1 - M, 2026) tem alunos matriculados no ano do perfil, que é o que o CT-03 usa como prova da data válida.

## Cenários

### Defeito

#### CT-01: a data ainda na máscara é recusada sem estourar o servidor

- **Dado que** o formulário de avaliação complementar ainda está sem data escolhida, e o campo de data vale `__/__/____`
- **Quando** a busca de alunos é pedida com esse valor
- **Então** o servidor responde `422` com a lista de alunos vazia, em vez da página de exceção de data inválida

**Detalhes Técnicos:**
- URL: `/diario-de-avaliacoes-complementares/fetch_students?classroom_id=<turma do perfil>&discipline_id=<disciplina do perfil>&date=__/__/____&with_recovery_note_in_step=false&format=json`
- O pedido sai de dentro da página (`fetch` no contexto do navegador), com a mesma sessão, a mesma origem e os mesmos parâmetros que o AJAX de `app/assets/javascripts/views/complementary_exams/form.js` monta
- Asserções: `status === 422` e corpo `{"students":[]}`
- Com o código da base a resposta é `500` e o corpo é a página de exceção do Rails, que reprova a igualdade do corpo e o status

#### CT-02: data que não existe no calendário é recusada do mesmo jeito

- **Dado que** a data informada é `31/06/<ano do perfil>`, que não existe
- **Quando** a busca de alunos é pedida com esse valor
- **Então** o servidor responde `422` com a lista de alunos vazia

**Detalhes Técnicos:**
- URL: a mesma do CT-01, com `date=31/06/<ano do perfil>`
- Asserções: `status === 422` e corpo `{"students":[]}`
- É o caminho que o `isValidDate` da tela também recusa, e o `parse_date` do servidor devolve nulo para ele

### Caminho que continua funcionando

#### CT-03: data válida continua devolvendo a lista de alunos

- **Dado que** a data informada é `01/08/<ano do perfil>`, dentro do ano letivo da turma
- **Quando** a busca de alunos é pedida com esse valor
- **Então** o servidor responde `200` com a lista de alunos da turma na data

**Detalhes Técnicos:**
- URL: a mesma do CT-01, com `date=01/08/<ano do perfil>`
- Asserções: `status === 200`, `students` é uma lista, a lista tem pelo menos um aluno e o item traz `student.name`
- A lista não vazia é o que prova que a data chegou à consulta: com a data descartada, o controller devolve corpo vazio, sem a chave `students`

## Autovalidação do roteiro

Critérios do defeito e cobertura:

| Critério | Cenários |
| --- | --- |
| A busca não responde erro de servidor com a data ainda na máscara | CT-01 |
| Data que não se converte em data também é tratada, e não estoura | CT-02 |
| Data válida continua devolvendo a lista de alunos | CT-03 |
| A lista só carrega quando a data é válida, pela tela | O guarda da tela é `isValidDate`, coberto por `spec/javascript/complementary_exams_form.test.js`; a busca pela tela é a lacuna declarada abaixo |

Contadores: 4 critérios, 3 cenários, 0 cenários sem critério, 1 critério coberto só por teste de unidade (Jest), 0 cenários não verificados, 1 lacuna de tela declarada.

| Achado | Decisão | Evidência |
| --- | --- | --- |
| A tela só chama a busca com uma avaliação complementar escolhida (`fetchStudents` exige `$setting.select2('val')` preenchido), e o select é montado por `ComplementaryExamSettingsFetcher`, que filtra por `classroom.year` | O caminho pela tela não é verificável nesta base: a única configuração de avaliação complementar do tenant demo é do ano de 2023, e o perfil do E2E é de 2026, então o select fica vazio e nenhuma das duas versões do código chama a busca. O CT-01 vai pelo mesmo endpoint, com a mesma sessão e a mesma entidade, e o guarda da tela fica coberto pelo Jest | `app/assets/javascripts/views/complementary_exams/form.js:80-96` e `:320`; `app/services/complementary_exam_settings_fetcher.rb:11-12`; consulta ao tenant demo do run: uma linha em `complementary_exam_settings`, `year = 2023`. Conferido na tela: em `/diario-de-avaliacoes-complementares/novo` o select de avaliação complementar fica vazio e nenhuma requisição de `fetch_students` sai |
| A tela não muda de aparência entre a base e o conserto quando não há configuração de avaliação complementar | O par antes x depois do card é o da resposta da busca com a data na máscara, que é a superfície onde a mudança aparece, e não o formulário | capturas publicadas no card com o rótulo "Busca de alunos da avaliação complementar com a data na máscara (__/__/____)" |
| O `format=json` é o que mantém a resposta em JSON, e a tela sempre o envia | O spec manda o mesmo parâmetro que o AJAX do formulário manda | `app/assets/javascripts/views/complementary_exams/form.js:88-94` |

## Divergências contra o pedido

Nenhuma. A busca deixa de estourar com a data na máscara e a data válida segue o mesmo caminho de antes.
