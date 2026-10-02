# Roteiro E2E: limite de 80 caracteres na Descrição da avaliação numérica

## Contexto

A **Descrição** da avaliação numérica vira o título da coluna no Registro de avaliações; texto
longo quebra em muitas linhas no cabeçalho e empurra a tabela para fora da folha.
Por isso a Descrição aceita no máximo 80 caracteres, a tela mostra um contador e um texto de
ajuda apontando o campo **Observações**, e a avaliação já gravada acima do limite exibe um aviso
que não bloqueia o salvamento enquanto a descrição não for alterada.

Telas envolvidas:

- **Cadastro/edição de avaliação numérica** (`/avaliacoes/novo` e `/avaliacoes/:id/editar`),
  view `app/views/avaliations/_form.html.erb`.
- **Cadastro em múltiplas turmas** (`/avaliacoes/multiplas-turmas`),
  view `app/views/avaliations/multiple_classrooms.html.erb`.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run.
- Sessão autenticada em `spec/e2e/.auth/user.json`.
- O usuário do `.env.e2e` precisa ter turma e disciplina selecionadas e ao menos uma avaliação
  numérica já cadastrada (a lista de `/avaliacoes` é a fonte do registro usado nos cenários de
  edição). Sem avaliação na lista, os cenários CT-04 e CT-05 são pulados.

## Cenários

### Validação no cadastro novo

#### CT-01: O cadastro novo mostra o texto de ajuda e o contador em 80
- **Dado que** o professor está na lista de avaliações numéricas
- **Quando** abre **Nova avaliação numérica > Da turma**
- **Então** o campo Descrição aparece com o limite de 80 no próprio campo, o contador em 80
  caracteres restantes e o texto de ajuda apontando **Observações**

**Detalhes Técnicos:**
- Caminho: `/avaliacoes` > botão `Nova avaliação numérica` > link `Da turma` > `/avaliacoes/novo`
- Campo: `#avaliation_description`
- Contador: `.maxlength` logo depois do campo, texto `80 caractere(s) restante(s)`
- Texto de ajuda: `p.help-block`, texto
  `Máximo de 80 caracteres. Para textos longos, use o campo Observações.`
- Assertions: `toHaveAttribute('maxlength', '80')`, contador com o texto acima

#### CT-02: O contador acompanha a digitação e o campo para em 80 caracteres
- **Dado que** o professor está no cadastro novo
- **Quando** digita 20 caracteres e depois tenta digitar mais 70
- **Então** o contador cai de 60 para 0 e o campo mantém 80 caracteres, sem passar disso

**Detalhes Técnicos:**
- Digitação real (teclado): `pressSequentially`, que respeita o `maxlength`
- Depois de 20 caracteres: contador `60 caractere(s) restante(s)`
- Depois de tentar 90: `inputValue().length` igual a 80 e contador `0 caractere(s) restante(s)`

#### CT-03: O backend recusa o cadastro novo acima de 80 caracteres
- **Dado que** o professor preencheu o cadastro novo com uma descrição de 81 caracteres
- **Quando** salva
- **Então** a avaliação não é criada, a tela volta ao formulário com a mensagem de limite e a
  descrição digitada não é truncada

**Detalhes Técnicos:**
- O `maxlength` do campo é removido no próprio teste (`evaluate`), porque o limite do navegador
  impede digitar além de 80 e o caminho a exercitar aqui é o da validação do servidor
- O valor é atribuído direto no campo (`evaluate`), que é o que garante os 81 caracteres
- Submit: `input[type=submit][value="Salvar"]`
- Oráculo: `.alert-danger` com o texto
  `Descrição deve ter no máximo 80 caracteres. Use o campo Observações para textos longos`
  e `#avaliation_description` ainda presente com 81 caracteres
- A URL após a falha é `/avaliacoes` (o `create` renderiza `:new`), por isso a URL **não** serve
  de oráculo aqui: a mensagem de erro e o campo preenchido é que distinguem falha de sucesso
- Contador na tela re-renderizada: `-1 caractere(s) restante(s)`

### Edição de avaliação existente

#### CT-04: A edição de avaliação existente salva alterando só a data
- **Dado que** existe uma avaliação com descrição dentro do limite
- **Quando** o professor abre a edição, troca apenas a data e salva
- **Então** a avaliação é salva sem exigir mudança na descrição e o aviso de limite não aparece

**Detalhes Técnicos:**
- Registro: o primeiro link `Editar` da lista `/avaliacoes` cuja edição (`/avaliacoes/:id/editar`)
  abre com a descrição dentro do limite. A descrição é lida no formulário, e não na lista: a
  coluna da lista mostra o nome do tipo de avaliação quando ele não permite desmembramento
- Data: `#avaliation_test_date`. O campo tem `data-mask="99/99/9999"` e `fill()` não altera o
  valor: a troca é feita com clique, seleção do texto e digitação (`pressSequentially`)
- A data nova é o dia seguinte, pulando sábado e domingo. Não há consulta a etapa nem a feriado:
  se o dia seguinte não for letivo no calendário da escola, o salvamento é recusado
- Assertions na abertura: sem `.alert-warning` e contador igual a 80 menos o tamanho da descrição
- Oráculo do salvamento: URL de volta em `/avaliacoes` e a linha da avaliação, localizada pelo link
  de edição, com a data nova
- A data original é restaurada depois do teste, também quando ele falha ou estoura o tempo depois do
  primeiro salvamento, para a base voltar ao estado anterior

#### CT-05: A edição de avaliação existente com descrição acima de 80 é recusada e mostra o aviso
- **Dado que** o professor edita uma avaliação existente
- **Quando** troca a descrição por um texto de 81 caracteres e salva
- **Então** a alteração não é gravada, a mensagem de limite aparece e o aviso que sugere
  **Observações** é exibido sem impedir a edição

**Detalhes Técnicos:**
- Mesmo caminho do CT-04, com o `maxlength` removido antes de atribuir os 81 caracteres
- Oráculo: `.alert-danger` com a mensagem de limite **e** `.alert-warning` com
  `A descrição desta avaliação tem mais de 80 caracteres. Recomendamos mover o texto para o campo Observações. O salvamento não é bloqueado enquanto a descrição não for alterada.`
- O valor no campo continua com 81 caracteres, sem truncamento
- A URL permanece na edição (`/avaliacoes/:id`), e não volta para a lista
- A edição reaberta mostra a descrição anterior: a alteração recusada não foi gravada
- Se a descrição longa chegar a ser gravada (a recusa falhou), a descrição anterior é devolvida
  depois do teste

### Cadastro em múltiplas turmas

#### CT-06: O cadastro em múltiplas turmas mostra o contador e recusa acima de 80
- **Dado que** o professor abre o cadastro em múltiplas turmas
- **Quando** preenche a descrição com 81 caracteres e salva
- **Então** o texto de ajuda e o contador aparecem no topo do formulário, a descrição é recusada
  no próprio campo e nenhuma avaliação é criada

**Detalhes Técnicos:**
- URL: `/avaliacoes/multiplas-turmas`
- Campo: `#avaliation_multiple_creator_form_description`, com `maxlength` 80, contador
  `.maxlength` e `p.help-block` com o mesmo texto de ajuda
- Submit: `input[type=submit][value="Salvar"]`, com o `maxlength` removido e 81 caracteres no campo
- Oráculo: `.help-inline` com
  `deve ter no máximo 80 caracteres. Use o campo Observações para textos longos` dentro de
  `.control-group.avaliation_multiple_creator_form_description.error`, e a URL na rota de envio
  `/avaliacoes/criar-multiplas-turmas` (o `create_multiple_classrooms` renderiza
  `:multiple_classrooms` na falha, sem redirecionar)
- Nenhuma turma é marcada no formulário: o form não chega a gravar, e a contagem de avaliações da
  base não muda

## Autovalidação do roteiro

Cobertura: 6 das 7 linhas de critério do pedido têm `CT`; a sétima (o Registro de avaliações) fica
declarada fora do roteiro.

| Critério | `CT` que exercita |
| --- | --- |
| Não é possível salvar uma nova avaliação com descrição acima de 80 caracteres | CT-02 (limite no campo), CT-03 (validação no servidor) |
| Em avaliação existente, alterar data, peso ou notas salva sem exigir mudança na descrição | CT-04 (alteração de data); o registro usado tem descrição dentro do limite, porque a base demo não tem registro acima dele |
| Em avaliação existente, alterar a descrição exige que ela fique dentro do limite | CT-05 |
| É exibido o aviso sugerindo o uso do campo Observações, sem bloquear o salvamento | CT-05 |
| Em nenhum caso a descrição é truncada automaticamente pelo sistema | CT-03, CT-05 (o campo preserva os 81 caracteres) |
| O professor é orientado, na própria tela, a usar o campo Observações | CT-01, CT-06 (texto de ajuda) |
| O Registro de avaliações continua exibindo descrições de até 80 caracteres | Fora do roteiro: o limite de 80 caracteres é garantido na origem, no cadastro, e o roteiro não cobre o relatório |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| A base demo não tem avaliação com descrição acima de 80 caracteres | O aviso de avaliação acima do limite é exercitado pelo caminho de edição recusada, que renderiza a mesma condição da view (`persisted? && description_over_max_length?`). O cenário "abrir avaliação já gravada acima do limite" fica como não verificável neste ambiente, porque o roteiro usa os dados existentes e o cadastro não aceita registro acima do limite | `select max(length(description)) from avaliations` na base do ambiente; `app/views/avaliations/_form.html.erb:16` |
| O limite no campo impede digitar mais de 80, então a validação do servidor não é alcançável só pela interface | O `maxlength` é removido no próprio teste para exercitar a validação do servidor. O limite do campo é verificado separadamente, no CT-02 | `vendor/assets/javascripts/jquery-maxlength.min.js`; `app/views/avaliations/_form.html.erb:68` |
| O campo de data não aceita `fill()` por causa do `inputmask` | A troca de data é feita por clique, seleção e digitação | `data-mask="99/99/9999"` em `#avaliation_test_date` |
| A URL após falha no cadastro novo e a URL de sucesso são a mesma (`/avaliacoes`) | O oráculo do CT-03 é a mensagem de erro com o campo preservado, não a URL | `AvaliationsController#create` (`render :new` na falha, `respond_with resource, location: avaliations_path` no sucesso) |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Avaliação já gravada acima de 80 caracteres abrindo com o aviso | A base demo não tem registro nessa condição, e o roteiro não cria dado de teste |
| Avaliações conceituais | Não têm descrição livre nem coluna de título no relatório |
| Impressão do Registro de avaliações com descrição de 80 caracteres | O relatório não faz parte desta funcionalidade; o limite é garantido no cadastro |
