# Roteiro E2E: envio duplicado no Diário de observações

## Contexto

O Diário de observações grava um registro por dia, turma, professor e componente curricular: a
validação de unicidade do model confere a combinação antes do `INSERT`, e o índice único do banco
garante a mesma regra na gravação.
Quando dois envios do formulário chegam juntos para o mesmo dia (clique duplo, reenvio, duas abas),
os dois passam pela validação - nenhum deles enxerga o registro do outro, que ainda não foi gravado -
e o banco recusa o segundo com violação de índice único.
O `create` trata a violação no ponto da gravação, então o envio que chega depois volta ao formulário
com a mensagem na data, e não com a página de erro.

O contrato: o envio que chega depois volta ao formulário com a mensagem "Data já está em uso" na
data, com a observação digitada preservada, e a gravação acontece uma vez só.
Qualquer outra violação de unicidade continua subindo para o rastreador de erros.

Oráculo: o par de respostas do envio duplicado (uma traz a listagem, que é a gravação aceita, e a
outra traz o formulário com a mensagem na data) e o total da listagem filtrada pela data, que tem de
ser 1. A página de erro tem status 500 e não tem nem a listagem nem o formulário, então os dois lados
do par distinguem o defeito do conserto.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` deste run, com a base de demonstração (`demo.localhost`)
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Perfil com professor, turma e disciplina correntes; sem eles o formulário de novo registro
  redireciona para a tela inicial
- Uma data livre para a turma e a disciplina do perfil, dentro da janela de lançamento da etapa: a
  própria automação escolhe a primeira data útil sem lançamento, pela listagem filtrada pela data,
  em vez de fixar uma no spec
- Uma observação digitada no formulário: é ela que precisa voltar preenchida no envio recusado

## Cenários

### Caso feliz e defeito

#### CT-01: dois envios simultâneos do mesmo registro, um grava e o outro volta ao formulário com "Data já está em uso"

- **Dado que** o usuário abre o novo registro do Diário de observações para uma data livre, com uma
  observação digitada
- **Quando** os dois envios do formulário saem juntos, com os mesmos parâmetros
- **Então** um deles é aceito (redireciona para a listagem) e o outro volta ao formulário com a
  mensagem "Data já está em uso" na data, nenhum deles com erro de servidor

Oráculo: o status e o corpo das duas respostas do POST. O aceito responde com a listagem
(`#resources-tbody`); o recusado responde com o formulário (`#observation_diary_records_form`) e o
texto "já está em uso" embaixo do campo de data.
A recusa tem dois caminhos, e os dois devolvem a mesma resposta observável: quando o primeiro pedido
já gravou antes de o segundo ser validado, a validação de unicidade do model barra o segundo e o
formulário volta pelo caminho comum do `create`; quando os dois se sobrepõem entre a validação e a
gravação, o segundo morre no índice único, e sem o tratamento no ponto da gravação ele responde 500
com a página de erro do Rails, sem listagem e sem formulário.
O cenário de ponta a ponta prova o desfecho na tela; o caso do índice tem prova determinística no spec
de controller, que força a violação por um registro descartado no mesmo dia.

**Detalhes Técnicos:**
- URL: `POST /diario-de-observacoes`, com o corpo serializado do formulário aberto em
  `/diario-de-observacoes/novo`
- Seletores: `#observation_diary_records_form`, `#observation_diary_record_date`,
  `#observation-diary-record-notes textarea`, `a` de texto "Adicionar observação"
- Espera: o formulário visível (`toBeVisible`, `timeout: 15000`) e o valor da data aplicado
  (`toHaveValue`)
- Asserção: os dois status, ordenados, iguais a `[200, 200]` (o redirecionamento do pedido aceito é
  seguido até a listagem); uma resposta contém a listagem e a outra o formulário com a mensagem;
  nenhum 5xx

#### CT-02: o envio recusado não grava segundo registro e devolve a observação digitada

- **Dado que** os dois envios do mesmo registro saíram juntos para uma data livre
- **Quando** a listagem é aberta filtrada por essa data
- **Então** a listagem mostra um registro só, e o formulário que voltou no envio recusado traz a
  observação que o professor digitou

Oráculo: o total de `#page_entries_info` da listagem filtrada pela data (1) e o texto da observação
no corpo da resposta recusada. Duas gravações apareceriam como 2 no total, e um formulário que
perdesse o texto digitado não traria a observação de volta.

**Detalhes Técnicos:**
- URL: `/diario-de-observacoes?filter%5Bby_date%5D=<data do envio>`
- Seletores: `#page_entries_info`, `#resources`, corpo da resposta recusada
- Espera: `#resources` visível (`toBeVisible`, `timeout: 15000`)
- Asserção: total da listagem igual a 1 e corpo do formulário recusado contendo a observação
  digitada
- Os dois cenários são seriais e cada um faz o próprio par numa data livre, então um não depende do
  registro do outro; a serialização é o que pula o CT-02 quando o CT-01 falha

## Autovalidação do roteiro

- Critérios cobertos: 3 de 3 (o segundo envio não devolve página de erro, devolve a mensagem de data
  em uso no formulário, e a gravação acontece uma vez só).
- Cenários com automação: 2 de 2 (`spec/e2e/diario-de-observacoes-envio-duplicado.spec.js`).
- Cenários não verificáveis na base do run: 0.

| Achado | Decisão | Evidência |
|---|---|---|
| O defeito depende de dois pedidos simultâneos, e o navegador não produz isso por um clique só (o botão tem `disable_with`) | A automação envia o mesmo corpo do formulário duas vezes em paralelo, que é o que duas abas fazem; a corrida é o próprio cenário, não um efeito colateral dele | `app/views/observation_diary_records/_form.html.erb` (botão com `data-disable-with`) e `app/controllers/observation_diary_records_controller.rb` (validação antes do `INSERT`) |
| Uma data fixa no spec deixa o cenário dependente do estado deixado por execuções anteriores: com registro no dia, o primeiro envio já é recusado pela validação e o par nunca chega ao índice | A automação escolhe a data livre pela listagem filtrada pela data, e as duas verificações rodam em série, cada uma na sua data | `#page_entries_info` com `0 no total` nas datas candidatas da base do run |
| Data em fim de semana ou fora da janela de lançamento da etapa é recusada por validação antes de chegar ao índice | A escolha da data livre parte dos dias úteis anteriores, e a data vem do próprio formulário da tela, dentro da janela do perfil | `app/services/posting_date_checker.rb` e `app/validators/school_calendar_day_validator.rb` |
| O par de envios precisa do mesmo corpo que a tela manda, e não de parâmetros montados à mão | O spec serializa o `FormData` do formulário real, depois de digitar a data e a observação na tela | `app/controllers/observation_diary_records_controller.rb` (`parse_params` lê `notes_attributes`) |
| Os dois pedidos saem do próprio navegador, e não do cliente HTTP do Playwright: o `demo.localhost` do run resolve para outro endereço fora do Chromium e a requisição do cliente HTTP estoura por timeout | Os envios e a procura pela data livre rodam dentro da página, pelo mesmo resolvedor e pela mesma sessão do navegador | `apiRequestContext.get: connect ETIMEDOUT` na primeira versão do spec, com o mesmo request respondendo pelo navegador |
| A mensagem `:taken` é renderizada embaixo do campo (`já está em uso`), sem o rótulo "Data" dentro do texto | A asserção procura o texto que a tela mostra, no formulário recusado | `config/locales/active_record.yml` (`taken`) e `app/views/observation_diary_records/_form.html.erb` |
