# Roteiro E2E: Registro de avaliações numéricas

## Contexto

A tela "Registro de avaliações numéricas" (`/relatorios/registro-de-avaliacoes`) monta um
formulário de Escola, Turma, Disciplina e Etapa.
Ao clicar em "Imprimir", o `report` de `ExamRecordReportController` monta o relatório e devolve o
PDF, e o formulário abre o resultado em outra aba (`target="_blank"`).

O número de casas decimais de cada nota vem da configuração de avaliação (`TestSetting`) que o
controller entrega ao relatório.
A busca é feita pela turma escolhida no formulário, e não pela turma do perfil do usuário: as duas
podem divergir, e a configuração depende da turma (a geral por escola filtra pela escola e pelas
séries da turma, e a por etapa olha as avaliações da turma no período).
Quando não existe configuração para a etapa filtrada, `localize_score`
(`app/reports/exam_record_report.rb`) formata a nota com uma casa decimal.

O contrato é: o relatório sai em PDF, com as notas formatadas na precisão da configuração de
avaliação da turma escolhida no formulário e com a turma, a disciplina e a etapa enviadas.
O CT-01 guarda esse contrato, e falha quando o relatório responde com a página de exceção no lugar
do PDF ou quando as notas saem com uma precisão que não é a da configuração.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário do perfil precisa ter professor, turma e disciplina correntes, senão o próprio
  `before_action` redireciona para a tela inicial e o roteiro mede a coisa errada
- A turma do formulário precisa ter nota lançada em alguma etapa.
  Sem isso o relatório não sai: a tela devolve o formulário com "Nenhum resultado foi encontrado
  para os dados informados"

## Cenários

### Caminho do defeito

#### CT-01: a etapa com nota lançada gera o PDF com as notas na precisão da configuração

- **Dado que** o professor está na tela "Registro de avaliações numéricas"
  (`/relatorios/registro-de-avaliacoes`), com a Turma e a Disciplina do perfil preenchidas
- **Quando** escolhe uma etapa com nota lançada e clica em "Imprimir"
- **Então** o navegador baixa o PDF do relatório, com a turma, a disciplina e a etapa enviadas no
  formulário e cada nota impressa com as casas decimais da configuração de avaliação da turma
  escolhida (duas na base de demonstração: "10,00" e "9,00", no lugar de "10,0")

Oráculo: o próprio PDF que o relatório entrega.
O teste descomprime os streams (`FlateDecode`) do arquivo e lê o texto impresso, então a
comparação é com o conteúdo do relatório, e não com o status da resposta: é no texto que aparecem
a turma, a disciplina, a etapa e as casas decimais de cada nota.
O relatório que estoura responde com a página de exceção, e aí não há PDF para ler.

**Detalhes Técnicos:**
- URL do formulário: `/relatorios/registro-de-avaliacoes`
- Select da etapa: `#s2id_exam_record_report_form_school_calendar_step_id a.select2-choice`, com a
  opção em `#select2-drop .select2-results li`
- Envio: clique em `#send-form`, que abre o relatório em outra aba
- Espera: `page.waitForEvent('download')` na página do formulário, em corrida com o
  `form.smart-form` visível na aba nova.
  A etapa sem nota lançada não gera download: devolve o formulário com o aviso de validação, e o
  teste passa para a próxima etapa
- Asserções:
  - o arquivo baixado começa com `%PDF-`
  - o texto do PDF contém a turma (`6º Ano 1 - M`), a disciplina (`Ciências`) e a etapa escolhida
  - o texto do PDF casa com `/\d,\d{2}/`, que é a nota com as duas casas decimais da configuração
    de avaliação da base

### Bordas

#### CT-02 (não verificado): as casas decimais seguem a turma escolhida, não a do perfil

- **Dado que** o professor está na tela e troca a Turma para uma diferente da turma do perfil
- **Quando** escolhe uma etapa com nota lançada e clica em "Imprimir"
- **Então** as notas saem com as casas decimais da configuração de avaliação da turma escolhida

Não verificado na base de demonstração, por dois motivos:

- a única turma com nota lançada é a turma do perfil; as demais turmas do professor não têm
  diário de avaliação na etapa, e o formulário recusa o envio sem nota lançada
- existe uma única configuração de avaliação por ano na base (`test_settings` do tipo geral), sem
  nenhuma por escola ou por etapa, então a turma do perfil e qualquer turma escolhida resolvem a
  mesma configuração e o mesmo número de casas decimais

O `spec` do CT-01 roda verde com o conserto revertido, o que confirma que esta base não alcança o
estado em que os dois caminhos divergem.
Cobrir o cenário exige uma turma com nota lançada e configuração de avaliação próprias, o que este
roteiro não cria.

### Não regressão

Os cenários abaixo já estavam automatizados no mesmo arquivo de spec e continuam valendo, porque
o formulário desta tela é o mesmo (eles não têm número de CT no código, então entram aqui pelo
nome):

| Cenário | Onde está |
|---|---|
| a troca de turma mantém as disciplinas restritas ao professor do perfil | `spec/e2e/exam_record_report.spec.js`, `describe 'Registro de avaliações numéricas'` |
| a troca de turma só pré-seleciona a disciplina quando há uma única opção | `spec/e2e/exam_record_report.spec.js`, `describe 'Registro de avaliações numéricas'` |
| a troca de turma deixa a etapa em branco | `spec/e2e/exam_record_report.spec.js`, `describe 'Registro de avaliações numéricas'` |

## Autovalidação do roteiro

- Critérios cobertos: 1 de 2.
  O critério "o relatório não estoura quando a configuração de avaliação está ausente" tem o CT-01
  como caminho de emissão do relatório, mas o estado que dispara o defeito (etapa sem configuração
  de avaliação) não existe na base de demonstração.
- Cenários com rastreio: 2 de 2 (o CT-01 rastreia a emissão do relatório com as notas na precisão
  da configuração; o CT-02 rastreia a precisão da turma escolhida, e está declarado).
- Cenários não verificáveis: 1 (CT-02).

| Achado | Decisão | Evidência |
|---|---|---|
| A resposta do POST não serve de oráculo: ela chega antes de o Playwright entregar a aba nova, e a navegação que termina em PDF vira download | O oráculo é o arquivo baixado, descomprimido e lido pelo teste | `page.waitForEvent('download')` na página do formulário; `page.waitForResponse` do POST estoura o teto sem receber o evento |
| O PDF é gerado pelo Prawn com os streams comprimidos e os carimbos do cabeçalho e do rodapé como XObjects sem compressão | O helper `reportText` descomprime o que inflar e cai no trecho cru quando não for `FlateDecode`, senão o cabeçalho com a turma e a etapa ficaria de fora | `app/reports/base_report.rb` (Prawn com `compress: true`); o texto extraído traz "6º Ano 1 - M" e "3º Trimestre (01/07/2026 a 30/12/2026)" |
| A turma do perfil e as demais turmas do professor resolvem a mesma configuração de avaliação na base | O CT-02 não roda; a busca pela turma do formulário não é distinguível da busca pela turma do perfil nesta base | consulta a `test_settings`: cinco registros, todos do tipo geral, um por ano de 2022 a 2026 |
| A turma sem nota lançada devolve o formulário com o aviso, e não o PDF | O CT-01 percorre as etapas até uma gerar o download | aviso "Nenhum resultado foi encontrado para os dados informados" na aba nova |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Etapa da turma do relatório sem nenhuma configuração de avaliação | O estado não existe na base de demonstração; é o `NoMethodError` que o conserto em `localize_score` cobre |
| Turma escolhida com configuração de avaliação diferente da turma do perfil | Exige criar turma com nota lançada e configuração própria, que é escrita em dado de demonstração |
| Erro no cálculo da média quando a configuração de avaliação realmente falta | É outro ponto (`StudentAverageCalculator`) e continua fora do alcance deste relatório |
