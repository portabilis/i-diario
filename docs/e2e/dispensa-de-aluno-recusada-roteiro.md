# Roteiro E2E: dispensa de aluno recusada pelo servidor

## Contexto

A dispensa de aluno pela tela de edição do diário de avaliações (`exempt_students`) faz duas
gravações: zera a nota do aluno no diário (`DailyNoteStudent#note`) e cria a `AvaliationExemption`.
A ordem não pode ser invertida, porque a própria dispensa recusa aluno com nota lançada
(`ensure_no_score_for_avaliation`).

Quando a dispensa é recusada (por exemplo fora da janela de lançamento da etapa), a nota do aluno
já tinha sido zerada e ficava assim: a dispensa não era criada, o aluno saía da lista de
dispensados e a tela não mostrava nada. O professor perdia a nota e não recebia aviso.

Com a correção, as duas gravações andam juntas: a recusa desfaz o zeramento da nota, o aluno não é
marcado como dispensado e a tela mostra o motivo da recusa no flash de erro.

Na dispensa de vários alunos de uma vez, o mesmo defeito deixava o segundo aluno marcado na tela
como dispensado sem que nada tivesse sido gravado, e a recusa de cada aluno não dizia de quem era: as
mensagens saíam emendadas numa linha só. O aviso do lote leva uma linha por aluno, com o nome na
frente do motivo.

Telas envolvidas:

- **Diário de avaliações** (`/diario-de-avaliacoes`): lista os diários da turma e da disciplina do
  perfil; o status "Completo" é o diário com notas lançadas.
- **Edição do diário de avaliações** (`/diario-de-avaliacoes/:id/editar`): a tabela de alunos tem,
  por linha, o botão **Dispensar** (`a.open-exemption-modal`, `data-student-id`) e o campo de nota.
  O botão abre o modal `#exemption-modal`, cujo formulário envia `POST
  /diario-de-avaliacoes/:id/exempt_students` por requisição remota e recebe
  `app/views/daily_notes/exempt_students.js.erb`.

**Como o roteiro reproduz a recusa sem tocar em dado.** A recusa do relato é a da janela de
lançamento da etapa, e ela não é alcançável na tela com a sessão deste ambiente: o usuário do
`spec/e2e/.auth/user.json` é administrador e `PostingDateChecker#check` devolve `true` para
administrador antes de olhar o calendário (`app/services/posting_date_checker.rb:10` e
`app/models/user.rb:248`), além de hoje estar dentro da janela das etapas de 2026 da base demo.
O roteiro percorre a mesma recusa por outro caminho: o modal exige o motivo preenchido para liberar
o envio, e o cenário envia o formulário com o motivo em branco, o que faz o `save!` da dispensa
levantar `ActiveRecord::RecordInvalid` exatamente como a validação de data faz. É o mesmo trecho de
controller, o mesmo `rescue` e a mesma view; o que muda é só qual validação do registro recusou.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` deste run, com a base de demonstração (`demo.localhost`)
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Perfil com turma e disciplina alocadas, e ao menos um diário de avaliações com status
  "Completo", com aluno de nota lançada e sem dispensa vigente. Na base demo é o diário "Prova I"
  do 6º Ano 1 - M em Ciências
- Nenhum cenário cria dado: a dispensa é recusada e nada é gravado, então a base fica como estava
- O CT-04 precisa de dois alunos com nota lançada e dispensáveis no mesmo diário (na base demo o
  mesmo "Prova I" tem quatro)

## Cenários

### Caso do defeito

#### CT-01: a dispensa recusada avisa o professor e não mexe na linha do aluno

- **Dado que** o professor abriu a edição de um diário de avaliações com notas lançadas
- **Quando** ele pede a dispensa de um aluno e o servidor recusa a gravação da dispensa
- **Então** o modal fecha, o flash de erro mostra o motivo da recusa e a linha do aluno continua com
  a nota que estava lançada, sem o selo de dispensado e com o botão **Dispensar** no lugar de
  **Desfazer**

Oráculo: o flash renderizado em `#flash-messages` (o alerta vermelho com o texto do servidor) e o
estado da linha do aluno no documento: o valor do campo de nota, o selo em
`.student-status-badges` e o `title` do botão da linha. Sem o conserto não aparece a mensagem da
recusa: a resposta trata o erro como inesperado, o aluno sai da lista de dispensados e o campo de
nota continua com o valor antigo **só na tela**, porque o zeramento já foi gravado no banco.

O alerta da recusa é acrescentado ao container, sem apagar o que já estava lá, e a tela rola até
ele: quem dispensa um aluno do meio da lista vê o motivo sem procurar por ele. As asserções são o
texto da recusa, o alerta dentro da área visível e a contagem de alertas do container (o de antes
mais o novo).

O container `#flash-messages` já pode trazer o aviso da integração com o i-Educar na abertura da
página, que também é um `alert-danger` quando a integração falha. Por isso o alerta da recusa é
localizado pelo texto, e não pela presença de um alerta vermelho.

**Detalhes Técnicos:**
- URL: `/diario-de-avaliacoes`, e depois o `href` do "Editar" da linha de status "Completo"
- Seletores: `#resources-tbody tr` (lista), `a.btn-success` (editar), `#students tr.student-tr`,
  `input[id^='daily_note_students_attributes'][id$='_note']`, `#do_undo_exemption_<student_id>`,
  `#exemption-modal`, `#reason`, `#exemption-modal button[type=submit]`, `#flash-messages .alert` e
  `#flash-messages .alert-danger` filtrado pelo texto da recusa
- O botão de envio nasce desabilitado e o `keyup` do motivo o desabilita de novo quando o campo
  esvazia: o cenário preenche o motivo para liberar o botão, esvazia o campo por script e reabilita
  o botão, que é o mesmo formulário que o servidor receberia com a validação já recusando
- A recusa chega pelo `#reason` em branco: a mensagem exibida é `Motivo não pode ficar em branco`
- Espera: `#students tr.student-tr` visível antes de agir; o alerta com o texto da recusa é esperado
  com `toHaveText` (aguarda o retorno da requisição remota), dentro da área visível
  (`toBeInViewport`), e o container fica com um alerta a mais que antes do envio
- A resposta da recusa é 200, e não erro HTTP: o `rescue` do controller renderiza o JS normalmente

#### CT-02: a nota do aluno recusado continua gravada depois de recarregar a página

- **Dado que** a dispensa de um aluno foi recusada na mesma tela do CT-01
- **Quando** o professor recarrega a edição do diário
- **Então** o campo de nota do aluno é renderizado de novo com o valor que estava lançado

Oráculo: o valor do campo de nota depois do recarregamento. Esse campo é renderizado pelo servidor a
partir do `DailyNoteStudent` gravado, então ele é a leitura do banco pela tela: sem a transação o
zeramento fica gravado e o campo volta vazio, ainda que o CT-01 passe (lá a comparação é com o
documento que já estava aberto).

**Detalhes Técnicos:**
- Mesma navegação, mesmos seletores e mesmo envio do CT-01, seguidos de `page.reload()`
- Espera: `#students tr.student-tr` visível depois do recarregamento, antes de ler o campo

### Controle

#### CT-03: a dispensa aceita continua limpando a nota e marcando o aluno

- **Dado que** o professor abriu a edição de um diário de avaliações com notas lançadas e a dispensa
  do aluno é aceita pelo servidor
- **Quando** ele confirma a dispensa com o motivo preenchido
- **Então** a linha do aluno fica marcada como dispensada e o campo de nota fica vazio

Oráculo: o selo `badge-status--exempted` na linha e o campo de nota vazio depois da resposta.

Este cenário **não é automatizado**: ele grava dispensa na base de demonstração e limpa a nota do
aluno, e o ambiente do run não cria nem altera dado para provar cenário. O caminho aceito está
coberto em `spec/controllers/daily_notes_controller_spec.rb`, no contexto em que a dispensa é
gravada.

### Caso do defeito na dispensa em lote

#### CT-04: a recusa da dispensa em lote diz de quem é cada recusa

- **Dado que** o professor abriu a edição de um diário de avaliações com notas lançadas e marcou
  dois alunos para dispensar juntos
- **Quando** ele confirma a dispensa e o servidor recusa a gravação dos dois
- **Então** o aviso traz uma linha por aluno, cada uma com o nome do aluno na frente do motivo, e
  nenhuma das duas linhas perde a nota nem sai marcada como dispensada

Oráculo: as linhas do aviso (`.exemption-refusal-alert div`) e o texto de cada uma, mais o valor do
campo de nota, o selo de dispensado e o botão de dispensa das duas linhas da tabela. Sem o conserto
não aparece aviso nenhum, a nota do primeiro aluno é zerada no banco e o segundo aluno fica marcado
na tela como dispensado sem que nada tenha sido gravado.

O aviso não se acumula entre tentativas: a recusa seguinte substitui a anterior, então a segunda
tentativa deixa o container com um aviso só e o mesmo número de linhas.

**Detalhes Técnicos:**
- Seletores: `#tr_student_<id> label.checkbox` (o input do checkbox é escondido pelo label
  estilizado do tema, então quem marca o aluno na tela é o label), `#exemption_students_ids` (os
  ids na ordem em que foram marcados), `#exempt_students_button` (Dispensar selecionados),
  `#flash-messages .exemption-refusal-alert` e `div` dentro dele
- O aviso do lote é localizado pela classe do próprio alerta, e não pelo texto: em lote a mensagem
  começa com o nome do aluno
- Espera: as duas linhas de aluno visíveis, `#exemption_students_ids` com os dois ids antes de
  abrir o modal, e depois do envio o alerta com a contagem de linhas e o texto de cada uma

## Autovalidação do roteiro

Cobertura: os dois critérios da issue têm `CT`.

| Critério | `CT` que exercita |
| --- | --- |
| A nota já lançada não se perde quando a dispensa é recusada | CT-01 (linha intacta) e CT-02 (valor gravado) |
| O professor é avisado do motivo da recusa | CT-01 (alerta com o texto do servidor) e CT-04 (uma linha por aluno recusado no lote) |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| A recusa do relato (data fora da janela de lançamento) não acontece na tela com a sessão do run | O roteiro percorre a recusa pelo motivo em branco, que estoura o mesmo `save!` e o mesmo `rescue ActiveRecord::RecordInvalid` da correção; a recusa por data fica coberta pelo spec de controller | `app/services/posting_date_checker.rb:10` e `app/models/user.rb:248`: administrador não passa pelo calendário |
| A tabela de etapas de 2026 da base demo está com a janela aberta na data do run | Confirma que nem baixando o perfil para uma etapa antiga a recusa apareceria na tela | `select id, start_date_for_posting, end_date_for_posting from school_calendar_steps where id in (65,66,67,68,69,70)` |
| O envio com motivo em branco não é o caminho que o usuário digita na tela | Aceito de propósito: o formulário é o mesmo e a validação que recusa é do mesmo registro; o que se mede é a resposta do servidor à recusa, não o preenchimento | `app/views/daily_notes/_exemption_modal.html.erb` e `app/assets/javascripts/resources/daily_notes.js` |
| A dispensa aceita não é exercitada na tela | Declarada no CT-03: gravaria dispensa e limparia nota na base demo, que o run não altera; o caminho aceito continua no spec de controller | `spec/controllers/daily_notes_controller_spec.rb`, contexto "when the exemption is saved" |
| A recusa em lote não dizia de quem era cada recusa, e as mensagens ficavam emendadas na mesma linha | O CT-04 exercita a dispensa de dois alunos de uma vez e assere uma linha de aviso por aluno, com o nome na frente do motivo | `app/views/daily_notes/exempt_students.js.erb` e `spec/e2e/dispensa-de-aluno-recusada.spec.js` |
| O aviso da recusa sobrevivia à tentativa seguinte | O CT-04 repete a dispensa recusada e assere que o container fica com um aviso só, com o mesmo número de linhas | `app/views/daily_notes/exempt_students.js.erb` |
| Nenhum `CT` sem critério, sem tela ou sem passo inicial | - | `config/routes.rb:330` (rota do diário de avaliações e do `exempt_students`) |
| O aviso da recusa fica fora da área visível de quem dispensou um aluno do meio da lista | O alerta é acrescentado ao container e a tela rola até ele; o CT-01 assere o alerta dentro da área visível | `app/views/daily_notes/exempt_students.js.erb` e `toBeInViewport` em `spec/e2e/dispensa-de-aluno-recusada.spec.js` |
| O aviso da recusa apagava o alerta que já estava no topo | O alerta é acrescentado ao container em vez de substituir o conteúdo; o CT-01 conta os alertas antes e depois do envio | `app/views/daily_notes/exempt_students.js.erb` e `toHaveCount` em `spec/e2e/dispensa-de-aluno-recusada.spec.js` |
| O spec precisa reprovar sem o conserto | Provado com o diff do card desfeito na árvore de trabalho: o CT-01 reprova no `toHaveText` da mensagem e a nota do aluno sai vazia do banco. A nota foi devolvida ao valor original depois da prova | Execução do spec com `app/controllers/daily_notes_controller.rb` e `app/views/daily_notes/exempt_students.js.erb` revertidos |
| O CT-04 também precisa reprovar sem o conserto | Provado na mesma janela de revert: o CT-04 reprova na contagem do aviso da recusa (0 em vez de 1), e o banco mostra a nota do primeiro aluno zerada depois da recusa | Execução do CT-04 com os mesmos arquivos revertidos |

## Divergências contra o critério de aceite

Nenhuma no que a tela mostra: a nota do aluno recusado continua gravada e o professor vê o motivo da
recusa.
A única diferença em relação ao relato é o caminho que produz a recusa nesta base (motivo em branco
em vez de data fora da janela), porque o administrador é dispensado da checagem de data de
lançamento antes de qualquer consulta ao calendário.
