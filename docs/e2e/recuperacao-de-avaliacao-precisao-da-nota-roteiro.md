# Roteiro E2E: precisão da nota no diário de recuperações de avaliações

## Contexto

A tela "Recuperações > Diário de recuperações de avaliações" edita um diário de recuperação
(`/diario-de-recuperacoes-de-avaliacoes/:id/editar`).
O formulário lista os alunos do diário e, para cada um, a Nota da avaliação e a Nota da recuperação
(`app/views/avaliation_recovery_diary_records/_student_fields.html.erb`).
O campo da nota é um `input` com a máscara de casas decimais calculada no servidor
(`decimal_input_mask`, `app/helpers/application_helper.rb:136`) e aplicada na carga da página por
`loadDecimalMasks` (`app/assets/javascripts/views/avaliation_recovery_diary_records/form.js`).
O número de casas decimais sai de `@number_of_decimal_places`, que a ação `edit` monta.

O diário pertence a uma avaliação, e a avaliação pertence a uma configuração de avaliação
(`app/models/avaliation.rb`), que é a escala em que as notas daquele diário foram lançadas.
A configuração do perfil do usuário não é a mesma coisa: ela é a da turma corrente, e o diário pode
ser de outra turma, de outro ano e de outra configuração.
Enquanto a tela lia a precisão da configuração do perfil, ela abria a nota de um diário de outra
escala em casas decimais erradas e, quando a turma do perfil não tinha configuração no ano,
derrubava a edição com `NoMethodError`.

O contrato é: a precisão da nota do formulário vem da configuração da avaliação recuperada, e a
configuração do perfil só entra como reserva quando o diário ainda não tem avaliação (a falha do
`create`, antes de qualquer avaliação escolhida).

O oráculo é o documento renderizado: o `data-scale` da tabela de alunos, o `data-inputmask` do campo
da nota e o valor com que a nota já salva aparece no campo.
Na base de demonstração os dois números divergem de propósito, e é isso que distingue a tela
corrigida da anterior: o diário usado aqui é de 2022, com configuração de 1 casa decimal, e o perfil
da sessão é de 2026, com configuração de 2 casas.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Perfil do usuário com turma, unidade e ano correntes: sem turma corrente a tela é barrada por
  `require_current_classroom` antes do formulário
- Um diário de recuperação de avaliação cuja configuração difira da do perfil da sessão, com pelo
  menos uma nota decimal já lançada

## Cenários

### Caminho do defeito

#### CT-01 (não verificado): a edição do diário abre com a turma do perfil sem configuração de avaliação

- **Dado que** o usuário tem como turma corrente uma turma sem configuração de avaliação no ano
- **Quando** abre a edição de um diário de recuperação de avaliação de uma turma que tem
  configuração
- **Então** o formulário abre, com as notas na precisão da avaliação recuperada, em vez da página
  genérica de erro

Não verificado na tela: a base de demonstração não tem perfil assim.
`TestSettingFetcher.current` devolve `nil` quando nenhuma configuração casa com a turma e o ano
(`app/services/test_setting_fetcher.rb:11-19`), e as turmas da base cobrem exatamente os anos que
têm configuração geral de avaliação: os anos das turmas são 2022 a 2026 e todo ano dessa faixa tem
uma configuração `general`.
Trocar a turma corrente pela tela de contexto não alcança o estado, porque toda turma da base cai
em uma das configurações existentes.

A regressão é coberta pelo spec de controller que acompanha a correção,
`spec/controllers/avaliation_recovery_diary_records_controller_spec.rb`, no describe
`#number_of_decimal_places`: o contexto em que só a avaliação tem configuração reprova com a
correção revertida.

**Detalhes Técnicos:**
- URL da edição: `/diario-de-recuperacoes-de-avaliacoes/1/editar`
- O que a tela mostra no lugar do formulário quando estoura: a página genérica "Ops! Ocorreu um
  erro", desenhada pelo `rescue_from Exception` do `ApplicationController`
- Asserções: a resposta 200, o formulário presente e o texto da página genérica ausente do corpo

### O que a tela prova no perfil que a sessão alcança

#### CT-02: a edição do diário de outra configuração abre na precisão da avaliação recuperada

- **Dado que** o usuário da sessão está na tela "Novo diário de recuperações de avaliações"
  (`/diario-de-recuperacoes-de-avaliacoes/novo`), que monta a precisão pela configuração da turma do
  perfil
- **Quando** abre a edição de um diário de recuperação de avaliação de outra turma e de outra
  configuração (`/diario-de-recuperacoes-de-avaliacoes/1/editar`)
- **Então** o formulário abre com a precisão da configuração da avaliação recuperada, diferente da
  precisão do perfil, e a nota já salva aparece com a casa decimal dela

Este cenário distingue a tela corrigida da anterior: antes da correção os dois formulários saíam
com a mesma precisão, a do perfil.
Ele não reproduz a página de erro, porque a base não tem o perfil sem configuração do CT-01.

**Detalhes Técnicos:**
- URL do contraste: `/diario-de-recuperacoes-de-avaliacoes/novo`; URL da edição:
  `/diario-de-recuperacoes-de-avaliacoes/1/editar`
- Leitura do `data-scale`: `#recovery-diary-record-students` (`data-scale="<casas>"`)
- Leitura da máscara: `input` da nota com `data-inputmask="'digits': <casas>"`
- Espera: `#left-panel` visível, que é o que as outras telas do app usam para saber que a página
  desenhou
- Asserções: a resposta 200 na edição, a precisão do perfil diferente da precisão da edição, a
  máscara de todos os campos de nota igual à precisão da edição, e a nota salva legível com a casa
  decimal
- Nada é gravado: o cenário só abre as duas telas

## Autovalidação do roteiro

- Critérios cobertos: 2 de 2.
  "O formulário abre em vez da página de erro" tem o CT-01, declarado não verificável na base de
  demonstração; "o formulário mostra a nota na precisão da configuração da avaliação recuperada"
  tem o CT-02, verificado na tela.
- Cenários com rastreio: 2 de 2.
- Cenários não verificáveis: 1 (CT-01).

| Achado | Decisão | Evidência |
|---|---|---|
| A base de demonstração não tem perfil com turma sem configuração de avaliação | O CT-01 é declarado não verificado e a regressão fica provada pelo spec de controller; o CT-02 cobre a mudança de precisão que a correção traz | os anos das turmas são 2022 a 2026 e a tabela `test_settings` tem configuração `general` em cada um deles |
| O critério do pedido diz "a precisão padrão", e a correção usa a precisão da avaliação | O roteiro segue o que o código passou a fazer, que é a precisão em que as notas do diário foram lançadas, e registra a divergência de redação com o pedido | `app/controllers/avaliation_recovery_diary_records_controller.rb:246-250` |
| A página genérica de erro também responde 200 | O oráculo do CT-01 não se contenta com o status: ele exige o formulário e o texto da página genérica ausente | `rescue_from Exception` em `app/controllers/application_controller.rb` |
| A tela de "novo" da mesma controller continua lendo a configuração do perfil | Ela serve ao CT-02 como a leitura do perfil, e o contraste é o que prova a troca da origem da precisão | `app/controllers/avaliation_recovery_diary_records_controller.rb:41` |
| A nota salva pode aparecer formatada com zeros à direita | O CT-02 assere o valor que a tela desenha, que é o que o usuário vê e regrava | na captura da base o campo mostra `7,30` e na da correção `7,3` |

### Prova de vermelho do spec

Com a correção revertida na árvore de trabalho, o CT-02 reprova:

```
Error: expect(received).not.toBe(expected) // Object.is equality

Expected: not 2

  77 |     expect(precisaoDoRegistro).not.toBe(precisaoDoPerfil);
```

Na base a edição sai com a mesma precisão do perfil, 2 casas.
Com a correção restaurada, o arquivo passa com 2 exemplos (1 passando, 1 `fixme`), e a edição sai
com 1 casa.
As duas rodadas não gravam nada: o cenário só abre as duas telas.
