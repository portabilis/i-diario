# Roteiro E2E: Registro de avaliações numéricas - coluna da recuperação

## Contexto

A tela "Registro de avaliações numéricas" (`/relatorios/registro-de-avaliacoes`) monta o formulário
de Escola, Turma, Disciplina e Etapa e, no "Imprimir", devolve o PDF montado pelo HTML de
`app/views/exam_record_report/report.html.erb`, com os dados de `ExamRecordReportData`
(`app/services/exam_record_report_data.rb`).

As colunas do relatório saem de `collect_exams`: cada diário de avaliação entra na lista e, quando a
avaliação dele tem recuperação, a recuperação entra na coluna seguinte.
O nome da coluna vem de `exam_header_content`, que lê o vínculo da recuperação com a avaliação para
escrever o cabeçalho `Rec. <avaliação>`, e a nota de cada aluno vem de `determine_score`, que lê o
índice de notas de recuperação montado em `build_recovery_diary_record_students_index`.

O contrato é: o relatório sai em PDF com uma coluna para cada avaliação e uma para cada
recuperação, e o cabeçalho da coluna da recuperação nomeia a avaliação recuperada.
Quando o vínculo da recuperação com a avaliação deixa de existir no meio da geração, o relatório
continua e a coluna sai com a data e sem o nome da avaliação, no lugar de derrubar a geração
inteira com a página de exceção.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário do perfil precisa ter professor, turma e disciplina correntes, senão o próprio
  `before_action` redireciona para a tela inicial
- A turma do formulário precisa ter nota lançada em alguma etapa, senão o relatório não sai e a
  tela devolve o formulário com "Nenhum resultado foi encontrado para os dados informados"
- A turma do formulário precisa ter uma recuperação numérica vinculada a uma avaliação da etapa.
  **Esse estado não existe na base de demonstração** (ver "Fora de escopo")

## Cenários

### Caminho do defeito

#### CT-01 (não verificado): a coluna da recuperação imprime o nome da avaliação

- **Dado que** o professor está na tela "Registro de avaliações numéricas", com a Turma e a
  Disciplina do perfil preenchidas
- **Quando** escolhe uma etapa que tem nota lançada e uma recuperação numérica vinculada a uma
  avaliação e clica em "Imprimir"
- **Então** o PDF do relatório traz, depois da coluna da avaliação, uma coluna de cabeçalho
  `Rec. <descrição da avaliação>` com a data da recuperação, e a geração termina em PDF

Oráculo: o próprio PDF que o relatório entrega, com os streams (`FlateDecode`) descomprimidos e o
texto impresso lido pelo teste, como no CT-08 do mesmo arquivo de spec.
É no texto do PDF que o cabeçalho da coluna aparece: com o vínculo presente o cabeçalho traz o
nome da avaliação, e a coluna que sair só com `Rec.` e a data é exatamente o desfecho do vínculo
apagado no meio da geração.
O relatório que estoura responde com a página de exceção, e aí não há PDF para ler.

**Detalhes Técnicos:**
- URL do formulário: `/relatorios/registro-de-avaliacoes`
- Select da etapa: `#s2id_exam_record_report_form_school_calendar_step_id a.select2-choice`, com a
  opção em `#select2-drop .select2-results li`
- Envio: clique em `#send-form`, que abre o relatório em outra aba (`target="_blank"`)
- Espera: `page.waitForEvent('download')` na página do formulário, em corrida com o
  `form.smart-form` visível na aba nova; a etapa sem nota lançada devolve o formulário com o aviso
  de validação, e o teste passa para a próxima etapa
- Asserção: o texto do PDF casa com `/Rec\. \S/`, o nome no cabeçalho da coluna da recuperação

### Não regressão

Os cenários abaixo já estavam automatizados em `spec/e2e/exam_record_report.spec.js` e continuam
valendo, porque a tela e o caminho de emissão do PDF são os mesmos:

| Cenário | Onde está |
|---|---|
| a etapa com nota lançada gera o PDF com as notas na precisão da configuração | `spec/e2e/exam_record_report.spec.js`, `describe 'CT-08: o registro de avaliações entrega o PDF da turma do formulário'` |
| a troca de turma mantém as disciplinas restritas ao professor do perfil | `spec/e2e/exam_record_report.spec.js`, `describe 'Registro de avaliações numéricas'` |
| a etapa fora do calendário da turma volta com erro no campo Etapa | `spec/e2e/exam_record_report.spec.js`, `describe 'etapa conforme o calendário da turma escolhida'` |

## Autovalidação do roteiro

- Critérios cobertos: 1 de 2.
  O critério "o relatório não estoura quando o vínculo da recuperação deixa de existir" tem o CT-01
  como caminho de emissão, mas o estado que o dispara não é alcançável pela tela.
- Cenários com rastreio: 1 de 1 (o CT-01 rastreia o cabeçalho da coluna da recuperação).
- Cenários não verificáveis: 1 (CT-01), declarado em "Fora de escopo".

| Achado | Decisão | Evidência |
|---|---|---|
| Nenhuma das 7 turmas do formulário tem recuperação numérica: os 15 pares (turma, disciplina) que o professor do perfil abre somam zero vínculos de recuperação com avaliação | O CT-01 não é escrito no arquivo de spec: ele nasceria pulando em toda execução, e a base de demonstração é a mesma que a suíte usa | `AvaliationRecoveryDiaryRecord` filtrado pelas avaliações das turmas `Classroom.by_unity_and_teacher(1, 7).by_year(2026)`: 15 pares, 0 vínculos; as 13 recuperações do tenant são de turmas de 2022 e 2024, fora do formulário, e 12 delas não têm vínculo nenhum |
| O arquivo de spec inteiro roda verde com o conserto revertido na árvore de trabalho | O spec existente não cobre o defeito, e a base não alcança o estado em que os dois caminhos divergem; a cobertura da linha alterada fica com os exemplos de `ExamRecordReportData#exam_header_content` e `#determine_score` no spec do serviço | `spec/e2e/exam_record_report.spec.js` com `exam_header_content` sem o `&.`: 10 de 10 passando |
| O PDF da turma do formulário sai igual com e sem o conserto | O antes não é publicado: a tela não distingue os dois lados, e o par seria a mesma imagem duas vezes | `pdftotext -layout` dos dois PDFs da mesma turma, etapa e disciplina: saída idêntica |
| A resposta do POST não serve de oráculo | O oráculo é o texto do PDF, como no CT-08 do mesmo arquivo | a aba nova carrega o visualizador de PDF do Chromium, e o conteúdo chega por download |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| A coluna da recuperação com o vínculo presente (CT-01) | Nenhuma turma do formulário tem recuperação numérica na base de demonstração: as recuperações do tenant são de 2022 e 2024, e o formulário só oferece as turmas de 2026 do professor do perfil. Cobrir exige escrever recuperação, vínculo e nota em dado de demonstração |
| A corrida em si: a recuperação excluída entre a montagem das colunas e a leitura do cabeçalho | É uma corrida entre a geração do relatório e a exclusão da recuperação pela tela ou pela limpeza de lançamentos da API. Provocá-la exige excluir dado da base de demonstração durante a geração, o que este roteiro não faz |
| O cabeçalho da coluna já montado com o vínculo apagado | Só existe dentro da janela da corrida: com o dado estável o vínculo está lá, e o cabeçalho sai completo nos dois lados |
