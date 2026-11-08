# Roteiro E2E: avaliação numérica salva sem turma

## Contexto

A tela "Diário de avaliações > Nova avaliação numérica" (`/avaliacoes/novo`) monta um formulário com
Escola, Turma, Disciplina, Data, Descrição e Série, e o envia para `/avaliacoes`.
Quando a validação do model recusa o registro, `create` desenha a tela de novo, com a mensagem de
cada campo inválido (`app/controllers/avaliations_controller.rb:128`).

O perfil de professor tem um caminho só dele nesse re-render.
O campo Turma do formulário do professor é um select editável
(`app/views/avaliations/_form.html.erb:41`), então a Turma pode chegar vazia.
Com ela vazia, a validação de presença falha (`app/models/avaliation.rb:40`), e o caminho de erro
monta as listas de Disciplina e Série pela turma da avaliação.
Antes da correção esse caminho caía no formulário de lançamento em lote, que só existe nas telas de
lote, e o `NoMethodError` resultante era capturado pelo `rescue_from Exception` do
`ApplicationController` (`app/controllers/application_controller.rb:12`), que desenha "Ops! Ocorreu
um erro" no lugar do formulário.

O contrato é: o professor salva sem turma, a avaliação não é gravada, e o formulário volta com a
mensagem "Turma não pode ficar em branco".
O oráculo é a resposta do POST e o texto renderizado: a mensagem do campo presente, o texto da
página genérica de erro ausente e o formulário de volta na tela.
Só o formulário desenhado não serve de oráculo, porque a página genérica também responde 200 e
também tem texto.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Perfil do usuário com unidade, ano, turma e disciplina correntes, e regra de avaliação numérica
  na turma: sem a regra, `new` redireciona para a listagem antes de desenhar o formulário

## Cenários

### Caminho do defeito

#### CT-01 (não verificado): o professor salva sem turma e o formulário volta com a mensagem

- **Dado que** o professor está na tela "Nova avaliação numérica" (`/avaliacoes/novo`), com a
  Escola, a Turma e a Disciplina do perfil preenchidas
- **Quando** escolhe a opção em branco no campo Turma, preenche a Descrição e clica em "Salvar"
- **Então** a avaliação não é gravada, o formulário volta na tela com
  "Turma não pode ficar em branco" e a página "Ops! Ocorreu um erro" não aparece

Não verificado na tela, por dois motivos:

- a sessão do run é de administrador, e a base de demonstração não tem login de professor com senha
  conhecida (o mesmo motivo registrado em
  `docs/e2e/diario-de-observacoes-alcance-do-registro-roteiro.md`), e o campo Turma do perfil de
  administrador é travado com a turma do perfil (`app/inputs/select2_classroom_input.rb:7`), então
  a tela não oferece como enviá-la vazia;
- para o administrador o caminho corrigido nem é executado, porque `fetch_disciplines_by_classroom`
  devolve antes (`app/controllers/avaliations_controller.rb:555`) e o re-render é outro
  (`app/controllers/avaliations_controller.rb:120`).

A regressão é coberta pelo spec de controller que acompanha a correção,
`spec/controllers/avaliations_controller_spec.rb`, no describe
`#create without a classroom for a teacher`: com a correção revertida ele reprova, e com a correção
no lugar ele passa (a prova está em "Autovalidação do roteiro").

**Detalhes Técnicos:**
- URL do formulário: `/avaliacoes/novo`; envio: `POST /avaliacoes`
- Select da turma do professor: `#avaliation_classroom_id`, com a opção em branco
- Envio: `form.smart-form input[type=submit][value="Salvar"]`
- Asserções: o formulário presente depois do envio, a mensagem "Turma não pode ficar em branco" no
  bloco `.alert.alert-danger.fade.in`, e o texto "Ops! Ocorreu um erro" ausente do corpo
- No `spec`, o cenário fica em `test.fixme` até a base ter um login de professor

### O que a tela prova no perfil que a sessão alcança

#### CT-02: o salvamento recusado devolve o formulário com a mensagem do campo

- **Dado que** o usuário da sessão está na tela "Nova avaliação numérica" (`/avaliacoes/novo`), com
  o formulário preenchido e a Descrição em branco
- **Quando** clica em "Salvar"
- **Então** a tela desenha o formulário de novo, com "Descrição não pode ficar em branco" no bloco
  de mensagens e junto do campo, a Turma do perfil continua preenchida, e a página "Ops! Ocorreu um
  erro" não aparece

Este cenário não distingue o código corrigido do anterior no perfil da sessão: ele guarda o
re-render do erro de `create` nesta tela, que é o desfecho que a correção devolve ao professor.

**Detalhes Técnicos:**
- URL do formulário: `/avaliacoes/novo`; depois do envio a URL é `/avaliacoes`, porque o erro é
  desenhado por `render :new` e não por redirecionamento
- Envio: `form.smart-form input[type=submit][value="Salvar"]`
- Espera: o bloco `.alert.alert-danger.fade.in` visível, com o texto da mensagem
- Asserções: a mensagem "Descrição não pode ficar em branco" no bloco e no campo, o formulário e o
  botão "Salvar" presentes, `#avaliation_classroom_id` preenchido, e o texto
  "Ops! Ocorreu um erro" ausente do corpo
- Nada é gravado: o envio é recusado pela validação, e a tela volta na tela de cadastro

## Autovalidação do roteiro

- Critérios cobertos: 1 de 1.
  O critério "o formulário volta com a mensagem do campo em vez da página de erro" tem o CT-01 como
  caminho do defeito, declarado não verificável, e o CT-02 como o mesmo desfecho no perfil que a
  sessão alcança.
- Cenários com rastreio: 2 de 2.
- Cenários não verificáveis: 1 (CT-01).

| Achado | Decisão | Evidência |
|---|---|---|
| O caminho corrigido não roda para o perfil da sessão | O CT-01 fica em `test.fixme` e a regressão é provada pelo spec de controller, que reprova com a correção revertida | `app/controllers/avaliations_controller.rb:555` devolve antes; a prova está registrada abaixo |
| O campo Turma do formulário de administrador é um `input` escondido com `readonly`, e o do professor é um `select` | O CT-01 descreve o select e escolhe a opção em branco, que é o que o professor vê | `app/inputs/select2_classroom_input.rb:7` e `app/views/avaliations/_form.html.erb:41` |
| A mensagem exata do erro de turma não aparece em nenhuma tela alcançável pela sessão do run | O roteiro declara a lacuna e não inventa uma tela para ela | o perfil sem turma corrente é barrado antes do formulário, por `require_current_classroom` (`app/controllers/application_controller.rb:272`) |
| A data do formulário pode ou não ser dia letivo, e o bloco de mensagens muda de conteúdo com isso | O CT-02 assere só a mensagem da Descrição, que independe do calendário | bloco `.alert.alert-danger.fade.in` renderizado com as duas mensagens no dia da captura |
| A página genérica de erro também responde 200 | O oráculo dos dois cenários inclui o texto "Ops! Ocorreu um erro" ausente, e não só o status | `rescue_from Exception` em `app/controllers/application_controller.rb:12` |

### Prova de vermelho do spec de controller

Com a correção revertida na árvore de trabalho, o exemplo
`#create without a classroom for a teacher renders the form with the classroom error instead of
raising` reprova:

```
Failure/Error: expect(response).to render_template(:new)
  expecting <"new"> but rendering with <[]>
```

Com a correção restaurada, o arquivo inteiro passa: 20 examples, 0 failures.
As duas rodadas deixam a tabela `avaliations` do banco de teste com zero linhas: o envio é recusado
pela validação antes de gravar qualquer coisa.
