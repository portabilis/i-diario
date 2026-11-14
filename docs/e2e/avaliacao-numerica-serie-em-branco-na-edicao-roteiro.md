# Roteiro E2E: edição de avaliação numérica com a Série em branco

## Contexto

A tela "Diário de avaliações > Avaliações numéricas" (`/avaliacoes`) lista as avaliações da turma do
perfil, cada linha com o link "Editar".
A edição (`/avaliacoes/:id/editar`) desenha o mesmo formulário do cadastro
(`app/views/avaliations/_form.html.erb`), com Escola, Turma, Disciplina, Data, Descrição, Peso,
Séries e Observações, e o envia por `PUT` para `/avaliacoes/:id`
(`app/controllers/avaliations_controller.rb:139`).

O model exige ao menos uma série (`app/models/avaliation.rb:49`), e o `update` tem uma guarda para a
Série em branco: ela grava a mensagem do campo e desenha o formulário de novo.
Antes da correção essa guarda chegava depois da atribuição dos parâmetros, e duas coisas
aconteciam:

- o formulário era desenhado sem as listas que ele usa (`@grades`), e o select de Série estourava no
  `@grades.map`; o `rescue_from Exception` do `ApplicationController`
  (`app/controllers/application_controller.rb:12`) devolvia a página genérica "Ops! Ocorreu um erro";
- a atribuição de `grade_ids` numa avaliação já gravada regrava `avaliations_grades` na hora, antes
  do `save`, então as séries saíam do banco mesmo com o salvamento recusado.

O contrato é: salvar a edição com a Série vazia não grava nada, devolve o formulário com o que a
pessoa editou, mostra "Série não pode ficar em branco" e mantém as séries gravadas.

O oráculo é o status da resposta, o texto renderizado depois do envio e o estado da avaliação relido
na própria tela: a mensagem do campo no bloco de alerta, o formulário de volta com a Descrição
editada, o campo Série preenchido com as séries originais e, ao reabrir a edição, as mesmas séries
ainda lá.
O texto da página genérica de erro entra como guarda, e não como oráculo: em desenvolvimento o
`rescue_from Exception` não é instalado (`app/controllers/application_controller.rb:11`), então a
tela que a base devolve é a página de exceção do Rails, com status 500, no lugar da página genérica
que a pessoa vê em produção.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Usuário com unidade, ano, turma e disciplina correntes, e ao menos uma avaliação numérica na
  listagem, com série gravada

## Cenários

### O caminho do defeito no perfil que usa a tela

#### CT-01 (não verificado): o professor esvazia a Série e o formulário volta com a mensagem

- **Dado que** o professor está na edição de uma avaliação da turma dele, com o campo Séries
  preenchido por um ou mais valores
- **Quando** remove todas as séries escolhidas no select e clica em "Salvar"
- **Então** a avaliação não é gravada, o formulário volta na tela com "Série não pode ficar em
  branco" e as séries gravadas continuam no campo, e a página "Ops! Ocorreu um erro" não aparece

Não verificado na tela, por dois motivos:

- o perfil da sessão do run é de administrador, e o campo Séries só aparece quando há mais de uma
  série na lista que o formulário monta: o JS esconde o bloco quando a lista tem até duas entradas,
  contando a opção em branco (`app/assets/javascripts/views/avaliations/form.js.erb:233`);
- as séries que o formulário do administrador oferece na edição são as da própria avaliação
  (`app/controllers/avaliations_controller.rb:557`), e todas as avaliações da base de demonstração
  têm uma série só; para o professor, as opções vêm das séries da turma
  (`app/controllers/avaliations_controller.rb:568`), e a base não tem login de professor com senha
  conhecida.

A regressão desse caminho é coberta por `spec/controllers/avaliations_controller_spec.rb`, no
describe `#update with blank grades`, que reprova com a correção revertida.

**Detalhes Técnicos:**
- URL da listagem: `/avaliacoes`; link "Editar" da linha leva a `/avaliacoes/:id/editar`
- Campo: `#s2id_avaliation_grade_ids .select2-search-choice-close`, um por série escolhida
- Envio: `form.smart-form input[type=submit][value="Salvar"]`
- Asserções: o formulário presente depois do envio, "Série não pode ficar em branco" no bloco
  `.alert-danger`, e o texto "Ops! Ocorreu um erro" ausente do corpo
- O cenário fica em `test.fixme` até a base ter um login de professor numa turma com mais de uma
  série

### O mesmo envio no perfil que a sessão alcança

#### CT-02: o salvamento com a Série vazia devolve o formulário com a mensagem do campo

- **Dado que** o usuário da sessão está na edição de uma avaliação existente, com a Descrição
  alterada e a Série esvaziada
- **Quando** clica em "Salvar"
- **Então** a tela desenha o formulário de novo, com "Série não pode ficar em branco" no bloco de
  alertas, a Descrição editada ainda no campo, a Série preenchida com as séries originais e a página
  "Ops! Ocorreu um erro" ausente

O envio é o mesmo do professor: o campo escondido que o select de Série preenche vai vazio, que é o
que o widget envia quando a pessoa remove todas as séries.
O perfil da sessão não consegue clicar no widget (ver CT-01), então o cenário limpa o campo pelo
mesmo caminho que o JS da tela usa ao trocar a turma
(`app/assets/javascripts/views/avaliations/form.js.erb:95`).

**Detalhes Técnicos:**
- URL da edição: `/avaliacoes/:id/editar`; depois do envio a URL é `/avaliacoes/:id`, porque o erro é
  desenhado por `render :edit` e não por redirecionamento
- Envio observado: `POST` em `/avaliacoes/:id` com `_method=put`, resposta 200 com o código do card e
  500 na base
- Campo esvaziado: `#avaliation_grade_ids` (o `input` escondido do select2)
- Descrição preenchida: `#avaliation_description`
- Envio: `form.smart-form input[type=submit][value="Salvar"]`
- Espera: o bloco `.alert-danger` visível com o texto da mensagem
- Asserções: a mensagem "Série não pode ficar em branco" no bloco, o formulário e o botão "Salvar"
  presentes, a Descrição editada no campo, `#avaliation_grade_ids` com as séries originais, e o
  texto "Ops! Ocorreu um erro" ausente do corpo

#### CT-03: a recusa não apaga as séries gravadas

- **Dado que** o envio do CT-02 foi recusado pela Série em branco
- **Quando** a edição da mesma avaliação é aberta de novo pela listagem
- **Então** a avaliação continua com as séries que tinha antes do envio, e a Descrição gravada é a
  original, porque nada foi salvo

Este é o cenário que distingue a correção da guarda que só reabria o formulário: a atribuição de
`grade_ids` numa avaliação gravada apaga as linhas de `avaliations_grades` antes do `save`, e a
recusa não desfaz a escrita.
O oráculo é o estado da avaliação relido na tela, e não a resposta do envio.

**Detalhes Técnicos:**
- Reabertura: `/avaliacoes` e o mesmo link "Editar" do cenário anterior
- Asserções: `#avaliation_grade_ids` com as séries originais, o widget do select2 com o nome dessas
  séries, e `#avaliation_description` com a descrição gravada
- Nada é gravado em nenhum dos dois envios

## Autovalidação do roteiro

- Critérios cobertos: 2 de 2.
  "O formulário volta com a mensagem do campo em vez da página de erro" tem o CT-01 como caminho do
  defeito no perfil que usa a tela e o CT-02 como o mesmo envio no perfil que a sessão alcança.
  "A avaliação não fica sem série quando o salvamento é recusado" tem o CT-03.
- Cenários com rastreio: 3 de 3.
- Cenários não verificáveis: 1 (CT-01).

| Achado | Decisão | Evidência |
|---|---|---|
| O campo Séries não aparece para o perfil da sessão com os dados da base | O CT-01 fica em `test.fixme`, o CT-02 envia o mesmo estado pelo campo que o widget preenche, e a regressão do perfil de professor fica no spec de controller | `app/assets/javascripts/views/avaliations/form.js.erb:233` esconde o bloco com duas entradas ou menos; `psql` na base demo mostra uma série por avaliação |
| Nenhuma avaliação da base tem mais de uma série | Não se cria avaliação para o cenário: os CT-02 e CT-03 usam uma avaliação existente e só mudam a Descrição em memória | `select count(*) from avaliations a where (select count(*) from avaliations_grades g where g.avaliation_id = a.id) > 1` devolve zero |
| A página genérica de erro também responde 200 | O oráculo dos dois cenários inclui o texto "Ops! Ocorreu um erro" ausente, e não só o status | `rescue_from Exception` em `app/controllers/application_controller.rb:12` |
| O bloco de alertas da tela pode trazer mensagens de outras requisições | As asserções procuram o texto da mensagem dentro de `.alert-danger`, e não a ausência de qualquer alerta | a tela da base mostra "Integração com i-Educar realizada com sucesso!" em `.alert-success` |

### Prova de vermelho

Com a correção revertida na árvore de trabalho, os dois cenários verificados reprovam:

```
CT-02: Expected: 200 / Received: 500
CT-03: expect(locator('.alert-danger')).toContainText("Série não pode ficar em branco")
       Error: element(s) not found
```

Com a correção restaurada, os dois passam (2 passed, 1 skipped).

A rodada vermelha grava o que a rodada verde não grava: com a guarda antiga, a atribuição de
`grade_ids` apaga as linhas de `avaliations_grades` da avaliação usada antes do `render`.
O estado da tabela foi levantado antes (210 linhas, exportadas para conferência) e devolvido depois,
e a comparação com o estado anterior saiu idêntica antes da rodada verde.
Nenhuma avaliação foi criada, alterada ou removida em nenhuma das rodadas: o envio é recusado, e a
Descrição digitada só existe na memória até a recusa.

### As capturas antes e depois

O par é a mesma tela e os mesmos passos, com a correção desfeita e com ela no lugar.
A captura do antes é o recorte do título da página de exceção que a base devolve, porque a página
inteira mostra o caminho do checkout do run no texto do Rails; o depois é a tela inteira do
formulário reaberto, com a mensagem e a Descrição editada.
O campo Série do depois não aparece porque o bloco continua escondido para o perfil da sessão com os
dados da base (ver CT-01): que as séries continuam gravadas é o que o CT-03 assere pela tela.
