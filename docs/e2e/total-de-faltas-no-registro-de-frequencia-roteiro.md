## Roteiro E2E: total de faltas do período no Registro de frequência

### Contexto

O Registro de frequência imprime a coluna **Faltas** com a soma das faltas do aluno dentro do bloco de 40 aulas impresso naquelas páginas, então o número muda a cada bloco e o professor precisa somar as colunas de todas as páginas para chegar ao período inteiro.
Com o parâmetro **Exibir o total de faltas do período na última página do Registro de frequência** ligado em Configurações gerais, as páginas do último bloco com alunos passam a imprimir também a coluna **Total de faltas**, com a soma das faltas do aluno em todos os blocos do período.
Um bloco final só com frequências que não se imprimem (fora de etapa ou em dia não letivo oculto) não tem linhas, e a coluna sai no bloco anterior, o último que soma falta.
O parâmetro nasce desligado, e com ele desligado o relatório sai igual ao de antes.

Telas envolvidas:

- **Configurações gerais** (`/configuracoes-gerais/editar`), view `app/views/general_configurations/edit.html.erb`.
- **Registro de frequência** (`/relatorios/registro-de-frequencia`), formulário em `app/views/attendance_record_report/form.html.erb` e saída em `app/views/attendance_record_report/report.html.erb`, montada por `AttendanceRecordReportData`.

### Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run.
- Sessão autenticada em `spec/e2e/.auth/user.json`, com perfil de administrador: a tela de Configurações gerais é de administração.
- A base demo precisa do calendário de 2025 da unidade 1 e do 6º Ano 1 - M (turma 93) com as 59 frequências de Ciências (disciplina 6) entre 07/01/2025 e 09/09/2025: 59 colunas caem em dois blocos de 40, e o segundo bloco é o que recebe a coluna do total.
- O serviço de renderização HTML → PDF (`report_html_url`, nos secrets) precisa estar configurado: o Registro de frequência é um PDF montado por ele desde a troca do Prawn pelo HTML.

### Cenários

#### CT-01: A tela de Configurações gerais mostra o parâmetro do total de faltas

- **Dado que** o usuário é administrador
- **Quando** abre Configurações gerais
- **Então** a tela mostra o checkbox "Exibir o total de faltas do período na última página do Registro de frequência", logo abaixo do parâmetro que oculta os dias não letivos do relatório

**Detalhes Técnicos:**

- Caminho: `/configuracoes-gerais/editar`
- Seletor: `#general_configuration_show_total_absences_on_attendance_record_report`, dentro de `label.checkbox` com o texto do parâmetro
- Oráculo: o documento renderizado da tela, com o campo e o rótulo traduzido (sem `translation missing`)
- Sem o parâmetro o campo não existe na tela, e é assim que a base se apresenta

#### CT-02: Trocar o parâmetro e salvar grava o valor escolhido

- **Dado que** o parâmetro está no estado X na tela
- **Quando** o administrador clica no checkbox e em Salvar
- **Então** o salvamento volta para a tela de edição com o parâmetro no estado contrário a X, e continua assim numa requisição nova

**Detalhes Técnicos:**

- O estado inicial é lido da tela, não presumido: o checkbox nasce desmarcado na base demo, mas um run interrompido pode tê-lo deixado marcado
- O input do checkbox é escondido por CSS; o clique vai no `<i>` do próprio `label.checkbox`
- Oráculo: o documento da tela depois do `PATCH` e de um `reload` (requisição nova ao servidor), com o checkbox no estado gravado

#### CT-03: Devolver o parâmetro ao estado original

- **Dado que** o parâmetro foi trocado pelo CT-02
- **Quando** o administrador devolve o checkbox ao estado lido no começo do arquivo e clica em Salvar
- **Então** a tela volta a apresentar o parâmetro naquele estado, que é como a base demo o entrega

**Detalhes Técnicos:**

- Fecha o ciclo do CT-02 e devolve o valor lido no começo do arquivo, também quando um cenário falha (`afterAll`)
- Oráculo: o mesmo do CT-02

#### CT-04: O Registro de frequência imprime o total de faltas só nas páginas do último bloco com alunos

- **Dado que** a turma tem 59 aulas no período, o que dá dois blocos de colunas
- **Quando** o professor emite o Registro de frequência com o parâmetro ligado e, depois, com ele desligado
- **Então** com o parâmetro ligado as páginas do último bloco com alunos trazem a coluna "Total de faltas" com a soma das faltas de todos os blocos, e as páginas dos blocos anteriores continuam sem ela; com o parâmetro desligado nenhuma página traz a coluna

**Detalhes Técnicos:**

- Caminho: `/relatorios/registro-de-frequencia`, com turma 93, disciplina 6, período 1, aulas 1 a 4, de 07/01/2025 a 09/09/2025
- Oráculo: o PDF devolvido pelo `POST` e as páginas rasterizadas
- **Não verificado na tela neste ambiente:** o `POST` do relatório responde 500 com `ArgumentError (must pass :url)` em `app/services/report_generator.rb:20`, porque este ambiente não tem o serviço de renderização configurado (`Rails.application.secrets.report_html_url` é nulo).
  O cenário fica em `test.fixme`, e a coluna está provada por `spec/services/attendance_record_report_data_spec.rb`, `spec/services/attendance_record_report_paginator_spec.rb` e `spec/views/attendance_record_report/report.html.erb_spec.rb`.

### Autovalidação do roteiro

| Critério | `CT` que exercita |
| --- | --- |
| O parâmetro novo aparece em Configurações gerais | CT-01 |
| O parâmetro grava e relê o valor escolhido | CT-02, CT-03 |
| O parâmetro nasce desligado | CT-01, estado lido na tela |
| A coluna Total de faltas sai nas páginas do último bloco com alunos | CT-04 (não verificado na tela) |
| Sem o parâmetro o relatório não muda | CT-04 (não verificado na tela) |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O relatório é um PDF produzido por um serviço externo, e o ambiente do run não o tem configurado | CT-04 entra como não verificado, com o erro observado, e o restante do arquivo cobre a superfície que responde no navegador | `app/services/report_generator.rb:20` e `config/secrets.yml` sem `report_html_url` |
| O estado inicial do parâmetro não é garantido entre runs | O CT-02 lê o estado na tela antes de gravar e o CT-03 devolve o valor lido no `beforeAll` | `spec/e2e/diario-de-frequencia-busca-ativa.spec.js` usa o mesmo cuidado com a configuração geral que liga |
| A tela servida não é a view deste repositório: um plugue de runtime sombreia o arquivo | O par abre nas duas cópias do mesmo arquivo de view, e a captura sai da tela que o app serve | `app/views/general_configurations/edit.html.erb` |

### Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Soma do total de faltas entre os blocos, com falta justificada, dispensa e Busca Ativa fora da conta | A saída do relatório não é gerada neste ambiente; o cálculo está coberto por `spec/services/attendance_record_report_data_spec.rb` |
| Paginação do último bloco com a célula do nome mais estreita | Mesmo motivo; coberto por `spec/services/attendance_record_report_paginator_spec.rb` |
