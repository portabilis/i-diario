## Roteiro E2E: aluno em busca ativa no diário de frequência

### Contexto

Com o parâmetro geral "Permitir lançamento de frequência para alunos em busca ativa" ligado, o servidor libera o aluno em busca ativa: a linha da tela sai com os campos de lançamento habilitados.
O script da tela, porém, decidia travar a linha pela presença do badge de situação, e o badge "Busca Ativa" aparece nos dois casos, com o parâmetro ligado ou desligado.
Com a configuração geral "Tipo de ensino" ativa a linha ganha o select de modalidade de ensino, e é nele que o script se apoiava para rodar e desabilitar o checkbox e o select do aluno em busca ativa: o aluno aparecia com o badge e sem poder lançar frequência.

Com o conserto o script segue a decisão do servidor, publicada na própria linha, e o aluno em busca ativa continua lançável quando o parâmetro está ligado.

Tela envolvida:

- **Diário de frequência** (`/diario-de-frequencia/edit_multiple`), view `app/views/daily_frequencies/edit_multiple.html.erb`, partial `app/views/daily_frequencies/_student_fields.html.erb` e script `app/assets/javascripts/views/daily_frequencies/edit_multiple.js`.

### Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run.
- Sessão autenticada em `spec/e2e/.auth/user.json`.
- Base demo com o parâmetro "Permitir lançamento de frequência para alunos em busca ativa" ligado (é o estado da base demo).
- Uma turma do perfil do usuário com um aluno em busca ativa em andamento numa data letiva: o roteiro usa a turma 6º Ano 1 - M de 2026, disciplina Ciências, aula 1, em 15/09/2026, com a aluna em busca ativa desde 01/09/2026 (a linha é a que exibe o badge "Busca Ativa").
- Para o sintoma completo do relato (checkbox e modalidade de ensino travados) a configuração geral "Tipo de ensino" precisa estar ativa.
  A base demo nasce com ela desligada: o par de capturas deste roteiro foi feito com ela ligada, e o spec confere o select de modalidade de ensino apenas quando ele é renderizado.

### Cenários

#### CT-01: o aluno em busca ativa continua lançável no diário de frequência

- **Dado que** o parâmetro de lançamento para alunos em busca ativa está ligado e a aluna está em busca ativa na data da chamada
- **Quando** o professor abre o diário de frequência da turma naquela data
- **Então** a linha da aluna aparece com o badge "Busca Ativa", o checkbox de presença está habilitado como o das demais linhas, e a linha informa ao script que o aluno não deve ser ignorado

**Detalhes Técnicos:**

- Caminho: `/diario-de-frequencia/novo` para ler unidade, turma, disciplina e período do perfil; em seguida `/diario-de-frequencia/edit_multiple?daily_frequency[unity_id]=<unidade>&daily_frequency[classroom_id]=<turma>&daily_frequency[frequency_date]=15/09/2026&daily_frequency[discipline_id]=<disciplina>&daily_frequency[period]=<período>&class_numbers[]=1`
- Oráculo: o documento renderizado.
  A linha `tr.nested-fields` que contém o badge `.badge-status--active-search` sai com `data-ignore-student="false"`, e o checkbox `[data-id="checkbox-id"]` dessa linha está habilitado.
  Quando a configuração "Tipo de ensino" está ativa e a linha renderiza `[data-id="type_of_teaching"]`, o select também está habilitado.
- Sem o conserto a linha não traz `data-ignore-student`, e com "Tipo de ensino" ativo o script desabilita o checkbox e a modalidade de ensino da linha, que é o defeito relatado.
- Não grava nada: o cenário confere o estado da linha antes do salvamento.

### Autovalidação do roteiro

Cobertura: 1 critério do pedido, 1 `CT`.
Aderência: o `CT-01` rastreia o critério de que o aluno em busca ativa não pode ter o lançamento travado com o parâmetro ligado.
Navegabilidade: a tela foi aberta na base demo durante a redação do roteiro, com a linha da aluna em busca ativa renderizada.

| Critério | `CT` que exercita |
| --- | --- |
| Com o parâmetro ligado, o aluno em busca ativa continua com o lançamento liberado no diário de frequência | CT-01 |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O sintoma relatado exige a configuração "Tipo de ensino" ativa, e a base demo nasce com ela desligada | O `CT-01` confere o select de modalidade de ensino só quando ele existe na linha, e a prova do defeito na tela foi feita com a configuração ligada e devolvida ao estado original depois | `app/views/daily_frequencies/_student_fields.html.erb:31` renderiza o select sob `@general_configuration.type_of_teaching == true` |
| O diário de frequência recusa turma diferente da do perfil quando o usuário é administrativo | O `CT-01` lê unidade, turma, disciplina e período do próprio perfil na tela de abertura, em vez de fixar ids | `DailyFrequenciesController#require_valid_daily_frequency_classroom` redireciona quando a turma do pedido difere da turma do perfil |
| A tela do diário de frequência já tem spec (`frequencia_justificativa_removida.spec.js`) | Arquivo próprio: aquele spec cobre a justificativa de falta no salvamento, com outro oráculo (as mensagens de retorno), e este cobre o estado da linha antes do salvamento | `spec/e2e/frequencia_justificativa_removida.spec.js` |

### Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Frequência em lote com o aluno em busca ativa | O lote grava `additional_class: nil` quando o parâmetro está ligado e o script dele não consulta badge: não há regressão de código ali, e o travamento relatado no lote só se explica pelo aluno inativo na data |
| Salvamento da frequência do aluno em busca ativa | O estado da linha antes do salvamento já distingue o defeito do conserto, e o salvamento grava registro na base demo |
