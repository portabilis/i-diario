# Roteiro E2E: emissão do registro de notas parciais

## Contexto

O "Registro de notas parciais" (`/relatorios/registro-de-notas-parciais`) monta uma tabela de
disciplinas com uma coluna "Nota" por avaliação e exame complementar da etapa.

O campo Aluno filtra a emissão por um aluno da turma escolhida. A tela abre com a turma do usuário
e a lista de alunos dessa turma; ao trocar a turma, a lista é recarregada com os alunos da turma
nova e o aluno escolhido sai do campo.

A orientação é decidida antes de montar o conteúdo: retrato enquanto as colunas couberem,
paisagem quando só couberem deitadas e, acima disso, paisagem com as notas divididas em blocos de
tabela do mesmo tamanho, com a coluna "Faltas" só no último bloco.
Quando um bloco continua na página seguinte, a linha de cabeçalho da tabela ("Disciplina", "Nota"
e "Faltas") é repetida no topo da continuação.
No caso comum - a turma com poucas avaliações na etapa - o PDF sai em retrato com o mesmo conteúdo.

> *Histórico:* com a turma acima da capacidade da folha, a soma das larguras mínimas das colunas
passava da largura A4 em retrato e o Prawn levantava `CannotFit`, derrubando a emissão com 500.

Oráculo: a resposta do POST (redirecionamento para o `.pdf`) e o PDF servido nessa URL.
Não basta a tela abrir: o corpo precisa começar com `%PDF-`, a `MediaBox` da página precisa estar
em retrato e o texto lido dos streams precisa trazer o título do relatório, o cabeçalho da tabela
("Informações gerais") e a coluna "Faltas".
A emissão que falha não devolve PDF nenhum, então o oráculo precisa do corpo do arquivo: o status
sozinho não distingue a página de erro do relatório.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` deste run, com a base de demonstração (`demo.localhost`)
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Usuário administrador com a turma "6º Ano 1 - M" e a etapa do 3º trimestre de 2026, que tem
  avaliações lançadas e aluno com nota na disciplina de Ciências
- O PDF gerado é gravado em `public/relatorios/`, que é ignorado pelo Git

## Cenários

### Caso feliz

#### CT-01: a emissão gera o PDF em retrato com a tabela de notas e a coluna Faltas

- **Dado que** a tela do relatório abre com a turma "6º Ano 1 - M" pré-selecionada
- **Quando** a turma é escolhida, a etapa do 3º trimestre é escolhida e "Imprimir" é acionado
- **Então** o POST responde com um redirecionamento para um arquivo `.pdf`, o arquivo responde 200
  e o conteúdo é um PDF válido em retrato com o título "Registro de notas parciais", o cabeçalho
  "Informações gerais" e a coluna "Faltas"

Oráculo: status 302 do POST, status 200 e `Content-Type` de PDF no arquivo do redirecionamento,
magic bytes `%PDF-`, `MediaBox` mais alta que larga e o texto do relatório lido dos streams Flate.
É o caminho completo da tela até o arquivo que o usuário recebe.

**Detalhes Técnicos:**
- URL: `/relatorios/registro-de-notas-parciais`
- Seletores: `#left-panel`, `#s2id_partial_score_record_report_form_classroom_id a.select2-choice`,
  `#s2id_partial_score_record_report_form_school_calendar_step_id a.select2-choice`,
  `#select2-drop .select2-results li`, `getByRole('button', { name: 'Imprimir' })`
- Espera: `#left-panel` visível (`toBeVisible`, `timeout: 15000`); a resposta do POST é capturada
  pela `context().waitForEvent('response')` na mesma ação do clique
- Asserção: `status()` do POST = 302; `status()` do PDF = 200; corpo começa com `%PDF-`;
  `MediaBox` em retrato; texto contém "Registro de notas parciais", "Informações gerais" e "Faltas"

### Bordas

#### CT-02 (não verificável): as notas acima do que cabe em paisagem saem divididas em blocos

- **Dado que** a base de demonstração
- **Quando** o relatório é emitido para uma turma com mais avaliações na etapa do que cabem na
  tabela em paisagem
- **Então** o PDF sai em paisagem, com o título "Informações gerais - notas 1 a N" por bloco, os
  blocos com a mesma quantidade de notas, a coluna "Faltas" só no último e a linha de cabeçalho
  repetida nas páginas em que um bloco continua

**Lacuna declarada:** nenhuma turma da base de demonstração no ano letivo corrente tem avaliações
suficientes numa disciplina e etapa para passar da capacidade do retrato (a maior turma, "6º Ano 1
- M", tem 4 avaliações na etapa do 3º trimestre; a capacidade em retrato com o test setting de duas
casas decimais é 10).
A prova de vermelho também não é possível por tela: o caso comum gera sempre o mesmo PDF em
retrato, e o caminho de paisagem só é alcançável acima da capacidade.
O caminho de paisagem e blocos fica coberto por `spec/reports/partial_score_record_report_spec.rb`
(45 notas, 3 blocos, leitura do PDF, e o cabeçalho repetido na continuação de um bloco), com o dado
controlado por stub da contagem de colunas.
O spec Playwright marca este cenário com `test.fixme`.

### Troca de turma

#### CT-03: a troca de turma recarrega a lista de Aluno

- **Dado que** a turma "6º Ano 1 - M" é escolhida na tela do relatório, depois de uma turma sem
  alunos, e o campo Aluno lista os alunos dessa turma
- **Quando** o primeiro aluno da lista é escolhido no campo Aluno e a turma é trocada para outra
- **Então** o aluno escolhido sai do campo, e a lista passa a ser a da turma nova: sem o aluno da
  turma anterior quando a turma nova não tem aluno com nota lançada na etapa, e com os alunos dela
  quando tem

Oráculo: o valor que o campo Aluno envia no POST (vazio significa "todos os alunos da turma") e
as opções que o drop do campo oferece depois da troca. A busca dos alunos da turma nova é AJAX:
a leitura do campo espera a lista convergir, em vez de ler o estado intermediário.

**Detalhes Técnicos:**
- URL: `/relatorios/registro-de-notas-parciais`
- Seletores: `#left-panel`, `#s2id_partial_score_record_report_form_students_ids a.select2-choice`,
  `#s2id_partial_score_record_report_form_classroom_id a.select2-choice`,
  `#select2-drop .select2-results li`, `#partial_score_record_report_form_students_ids`
- Espera: `#left-panel` visível (`timeout: 15000`); o drop aberto com `toBeVisible`; a lista do
  campo por `expect.poll` (`timeout: 20000`), porque cada troca dispara um GET
  `students_by_daily_note` e a resposta chega depois do clique
- Asserção: o valor do campo Aluno casa com `\d+` (o aluno escolhido) e depois é vazio; a lista
  não contém o aluno da turma anterior e volta a conter o aluno da turma com notas
- Dado: o aluno é lido da lista da turma em tempo de execução, sem nome fixo no spec, porque o
  nome depende da base

## Autovalidação do roteiro

Cobertura: o critério da issue ("ao trocar a Turma, o campo Aluno passa a oferecer os alunos da
turma escolhida") é exercitado por CT-03. O critério da emissão ("a emissão não pode devolver 500;
o relatório precisa sair") é exercitado por CT-01 no caso comum, que é o que a base permite. O
caminho de paisagem e blocos é lacuna declarada.

| Achado | Decisão | Evidência |
|---|---|---|
| Critério "a lista de Aluno passa a ser a da turma escolhida" sem CT | **CT-03 escrito**: a tela abre na turma do usuário, e a troca de turma dispara `students_by_daily_note`; a lista é lida no drop do próprio campo | `app/assets/javascripts/views/partial_score_record_report/form.js:14-47`; `app/controllers/partial_score_record_report_controller.rb:30-47` |
| "Com o perfil sem turma, o campo fica sempre vazio" | Mesmo defeito, mesma linha: a lista inicial vem do servidor e só a troca de turma a reescreve. O CT cobre o caminho pela troca, que é o alcançável com o usuário do E2E (o perfil sem turma exigiria trocar o vínculo do usuário, que é dado do app e não desta fase) | `app/assets/javascripts/views/partial_score_record_report/form.js:14-18,34-38`; `app/views/partial_score_record_report/form.html.erb:25` |
| Critério "turma com avaliações demais não devolve 500" sem CT navegável | **Lacuna declarada** - a base de demonstração não tem turma acima da capacidade do retrato no ano corrente, e criar dado de teste é vedado a esta fase; o caminho fica coberto pelo spec de relatório com a contagem de colunas stubada | Probe no banco do tenant: maior turma "6º Ano 1 - M", 3º trimestre com 4 avaliações em Ciências; `spec/reports/partial_score_record_report_spec.rb`, no `describe 'score columns layout'` (45 notas em 3 blocos, 18 notas em 2 blocos e 53 notas em 4 blocos) |
| Critério "paisagem quando não couber em retrato" | Mesma lacuna - `test.fixme` no spec Playwright, com o motivo escrito | `app/reports/partial_score_record_report.rb:15-23`; `spec/reports/partial_score_record_report_spec.rb`, exemplo `switches to the landscape layout when the scores do not fit the portrait table` |
| CT sem critério | Nenhum: CT-01 rastreia a emissão do relatório sem erro; CT-02 rastreia a divisão em blocos; CT-03 rastreia a troca de turma recarregando a lista de Aluno | - |
| CT sem tela ou passo inicial | Nenhum: todos começam em `/relatorios/registro-de-notas-parciais`, mapeado em `config/routes.rb:499-501` e renderizado por `app/views/partial_score_record_report/form.html.erb` | - |
| Divergência contra o pedido | Só uma turma da base tem aluno com nota lançada na etapa, e é a que a tela abre. O CT usa a turma sem alunos para a lista ter de esvaziar, e volta para a turma com alunos para a lista ter de se repopular: os dois sentidos da troca ficam exercitados com o dado que existe | GET `students_by_daily_note` para as 12 turmas do usuário: só o `6º Ano 1 - M` devolve aluno |
