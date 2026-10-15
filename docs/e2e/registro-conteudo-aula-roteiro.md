# Roteiro E2E: campo Aula no reenvio do registro de conteúdos por disciplina

## Contexto

Com a configuração "Permitir informar número de aula no Registro de conteúdos" ativa, o
professor escolhe uma ou mais aulas ao salvar um registro de conteúdo por disciplina.
Quando o formulário volta por erro de validação, o campo Aula ficava bloqueado: o `disabled`
do input era decidido por `action_name`, que no reenvio do `create` não é `new`.
Com o input desabilitado o parâmetro não vai no POST, e o servidor estoura ao separar a lista
de aulas inexistente (`resource_params[:class_number].split`) - o erro 500 que o professor
via ao corrigir e salvar de novo.

O contrato é: na volta do formulário o campo Aula continua liberado, com as aulas já
escolhidas, e a ausência de aula vira erro de validação do model, sem gravar nada e sem
responder sucesso.

Este roteiro cobre o critério de aceite da issue.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário do perfil precisa ter professor, turma e disciplina correntes, senão a tela de
  novo registro redireciona para a tela inicial por falta de turma corrente
- A configuração "Permitir informar número de aula no Registro de conteúdos" ativa.
  A própria suíte liga a configuração em `beforeAll` pela tela `/configuracoes-gerais/editar`
  e devolve o valor original em `afterAll`; nenhuma aula é gravada por este roteiro.

## Cenários

### Validações

#### CT-01: sem aula escolhida o formulário volta com o erro no campo Aula

- **Dado que** o usuário abre o novo registro de conteúdo por disciplina com a configuração ativa
- **Quando** salva sem escolher nenhuma aula
- **Então** o formulário é reexibido no próprio caminho da coleção, com o campo Aula em erro
  ("não pode ficar em branco") e liberado, sem responder sucesso e sem gravar registro

Oráculo: o texto do erro no próprio grupo do campo `.discipline_content_record_class_number`
e a URL final igual ao caminho da coleção (o `create` reexibe em cima do próprio POST). A URL
de sucesso é a mesma, então o que separa os dois é o formulário presente com o erro no campo.

**Detalhes Técnicos:**
- URL: `<baseURL>/registros-de-conteudos-por-disciplina/novo`
- Seletor do campo: `#discipline_content_record_class_number` (input escondido do select2)
- Seletor do erro: `.discipline_content_record_class_number .help-inline`
- Esperas: `toBeVisible({ timeout: 15000 })` no input do campo; a submissão é navegação, então
  o clique no "Salvar" já aguarda o documento novo
- Asserções: URL `!` regex `/registros-de-conteudos-por-disciplina$/`, grupo com classe `error`,
  `.help-inline` com o texto `não pode ficar em branco`, input sem o atributo `disabled`

### Defeito

#### CT-02: o formulário reexibido mantém o campo Aula liberado e as aulas escolhidas

- **Dado que** o usuário escolhe duas aulas no novo registro
- **Quando** força um erro de validação na data (data futura, recusada por `on_or_before`)
- **Então** o formulário reexibido traz o campo Aula liberado, com o valor `1,2` e os dois
  chips renderizados

Oráculo: o `value` do input escondido do select2 e a contagem de chips no grupo do campo.
Sem a liberação, o input sai `disabled` e o valor cai para a última aula do laço - os dois
sinais só batem com o comportamento consertado.

**Detalhes Técnicos:**
- URL: `<baseURL>/registros-de-conteudos-por-disciplina/novo`
- Seletor do combo: `#s2id_discipline_content_record_class_number` (o input visível do select2)
- Seletor das opções: `#select2-drop` com `getByRole('option', { name, exact: true })`
- Seletor do campo de data: `#discipline_content_record_content_record_attributes_record_date`
- As aulas disponíveis são lidas do `data-elements` do próprio input, porque o número de aulas
  vem do calendário da escola e não pode ser fixado no spec
- Data futura: hoje + 7 dias, montada em `dd/mm/aaaa`; o campo tem inputmask e o valor é
  digitado com clique, `ControlOrMeta+a` e `pressSequentially`
- Asserções: input sem `disabled`, `toHaveValue('aula1,aula2')` e `toHaveCount(2)` nos chips

#### CT-03: o reenvio do formulário reexibido não perde a aula

- **Dado que** o formulário voltou por erro de validação com as aulas escolhidas
- **Quando** o professor salva de novo, sem tocar em nada
- **Então** o POST leva o número das aulas e a tela volta ao formulário com o erro, em vez de
  estourar ao separar a lista de aulas ausente

Oráculo: o campo Aula ainda presente com o valor das aulas depois do segundo POST, e o
formulário ainda renderizado na URL da coleção. Sem a liberação, o segundo POST perde o
parâmetro e a tela responde com a página de exceção (no ambiente de desenvolvimento o
tratamento genérico de erro não está registrado).

**Detalhes Técnicos:**
- URL: `<baseURL>/registros-de-conteudos-por-disciplina/novo`
- Passos: escolher duas aulas, forçar a data futura, salvar, salvar de novo
- Asserções: `toHaveValue` das aulas antes e depois do segundo envio, URL `!` regex do caminho
  da coleção e a notificação de erro do formulário (`.alert-danger`) visível

## Autovalidação do roteiro

Contadores: 3 cenários, 3 critérios cobertos, 0 lacunas, 0 divergências.

| Critério do pedido | Cenário |
| --- | --- |
| Na volta do formulário o campo Aula fica liberado | CT-02, CT-03 |
| As aulas já escolhidas permanecem escolhidas | CT-02, CT-03 |
| A ausência de aula vira erro de validação, sem sucesso falso | CT-01 |
| Corrigir e salvar de novo não devolve 500 | CT-03 |

- **Cobertura:** cada critério tem ao menos um `CT`.
- **Aderência:** todos os `CT` rastreiam ao pedido; nenhum `CT` sobrando.
- **Navegabilidade:** a tela de novo registro e a tela de configurações gerais foram abertas
  na Fase 1; os passos iniciais são `GET /registros-de-conteudos-por-disciplina/novo` e
  `GET /configuracoes-gerais/editar`.
- **Sem lacuna declarada** e sem divergência contra o pedido.
