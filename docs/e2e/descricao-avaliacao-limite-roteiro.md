# Roteiro E2E: limite de 80 caracteres na Descrição da avaliação numérica

## Contexto

A **Descrição** da avaliação numérica vira o título da coluna no Registro de avaliações.
Texto longo quebra em muitas linhas no cabeçalho e empurra a tabela para fora da folha.
Por isso a Descrição aceita no máximo 80 caracteres.

O limite é de validação, não de bloqueio.
O campo aceita o texto inteiro, digitado ou colado, e um contador `n/80` mostra quanto ele excede.
Acima do limite, o contador fica vermelho e uma mensagem no próprio campo diz quantos caracteres passaram.
Essa mensagem é a única orientação sobre o limite: o texto do servidor (`use o campo Observações`) não é repetido na tela.
Quem bloqueia o salvamento é a validação do servidor.
O campo não tem `maxlength`: o navegador cortaria o texto colado sem avisar.

A avaliação já gravada acima do limite exibe um aviso que não bloqueia o salvamento enquanto a descrição não for alterada.
Nela, o contador abre neutro e só entra em erro quando o professor altera a descrição.

O contador é o componente `app/assets/javascripts/character_counter.js`, ativado por `data-character-limit` em qualquer input ou textarea.

Telas envolvidas:

- **Cadastro/edição de avaliação numérica** (`/avaliacoes/novo` e `/avaliacoes/:id/editar`), view `app/views/avaliations/_form.html.erb`.
- **Cadastro em múltiplas turmas** (`/avaliacoes/multiplas-turmas`), view `app/views/avaliations/multiple_classrooms.html.erb`.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run.
- Sessão autenticada em `spec/e2e/.auth/user.json`.
- O perfil do usuário do `.env.e2e` precisa ter turma e disciplina de nota numérica e ao menos uma avaliação numérica cadastrada.
  A lista de `/avaliacoes` é a fonte dos registros usados nos cenários de edição.
- Sem avaliação dentro do limite na lista, os cenários CT-04 e CT-05 são pulados.
- Sem avaliação gravada acima do limite e com a Descrição visível, os cenários CT-07 e CT-08 são pulados.

## Cenários

### Cadastro novo

#### CT-01: O cadastro novo mostra o texto de ajuda e o contador em 0/80
- **Dado que** o professor está na lista de avaliações numéricas
- **Quando** abre **Nova avaliação numérica > Da turma**
- **Então** o campo Descrição aparece sem limite de digitação, com o contador em `0/80` e o texto de ajuda apontando **Observações**

**Detalhes Técnicos:**
- Caminho: `/avaliacoes` > botão `Nova avaliação numérica` > link `Da turma` > `/avaliacoes/novo`
- Campo: `#avaliation_description`, sem o atributo `maxlength`
- Contador: `.character-counter` logo depois do campo, texto `0/80`
- Mensagem do campo: `.character-counter-message`, oculta
- Texto de ajuda: `p.help-block`, texto `Máximo de 80 caracteres. Para textos longos, use o campo Observações.`

#### CT-02: O texto colado é aceito inteiro e o excesso é sinalizado no campo
- **Dado que** o professor está no cadastro novo
- **Quando** cola um texto de 92 caracteres no campo
- **Então** o campo mantém os 92 caracteres, o contador mostra `92/80` em vermelho e a mensagem diz quanto excedeu
- **E quando** apaga 12 caracteres, o erro some

**Detalhes Técnicos:**
- Colagem real pela área de transferência: permissão `clipboard-read`/`clipboard-write`, `navigator.clipboard.writeText` e `ControlOrMeta+v` no campo
- Oráculo: `toHaveValue` com o texto colado inteiro, contador `92/80` com a classe `character-counter-over`, mensagem `Descrição deve ter no máximo 80 caracteres. Você excedeu 12 caracteres.` e `aria-invalid="true"` no campo
- Depois de 12 `Backspace`: contador `80/80` sem a classe de erro, mensagem oculta e campo sem `aria-invalid`

#### CT-03: O backend recusa o cadastro novo acima de 80 caracteres
- **Dado que** o professor preencheu o cadastro novo com uma descrição de 81 caracteres
- **Quando** salva
- **Então** a avaliação não é criada, a tela volta ao formulário com a mensagem de limite e a descrição digitada não é truncada

**Detalhes Técnicos:**
- Preenchimento com `fill()`: sem `maxlength`, o campo aceita os 81 caracteres pela interface
- Antes de salvar, o contador já está em `81/80` com a mensagem do campo
- Submit: `input[type=submit][value="Salvar"]`
- Oráculo: sem `.alert-danger` nem `.help-inline` com `deve ter no máximo 80 caracteres. Use o campo Observações para textos longos`; a orientação sobre o limite aparece uma vez, no `.character-counter-message`, com os 81 caracteres preservados no campo; a frase `deve ter no máximo 80 caracteres` aparece uma vez no texto visível da tela (a região `sr-only` do leitor de tela fica fora da contagem)
- A URL após a falha é `/avaliacoes` (o `create` renderiza `:new`), por isso a URL **não** serve de oráculo aqui

### Edição de avaliação existente

#### CT-04: A edição de avaliação existente salva alterando só a data
- **Dado que** existe uma avaliação com descrição dentro do limite
- **Quando** o professor abre a edição, troca apenas a data e salva
- **Então** a avaliação é salva sem exigir mudança na descrição e o aviso de limite não aparece

**Detalhes Técnicos:**
- Registro: o primeiro link `Editar` da lista `/avaliacoes` cuja edição abre com a descrição dentro do limite.
  A descrição é lida no formulário, e não na lista: a coluna da lista mostra o nome do tipo de avaliação quando ele não permite desmembramento
- Data: `#avaliation_test_date`.
  O campo tem `data-mask="99/99/9999"` e `fill()` não altera o valor: a troca é feita com clique, seleção do texto e digitação (`pressSequentially`)
- A data nova é o dia útil seguinte.
  Feriado não é consultado: quando o servidor recusa com `deve ser um dia letivo`, o teste tenta o dia útil seguinte, até 5 vezes
- Assertions na abertura: sem o aviso de limite (`.alert-warning` com `tem mais de 80 caracteres`) e contador igual a `<tamanho da descrição>/80`.
  O aviso é localizado pelo texto porque a tela pode ter outros avisos, como o de perfil incompleto
- Oráculo do salvamento: URL de volta em `/avaliacoes` e a linha da avaliação, localizada pelo link de edição, com a data nova
- A data original é restaurada no `afterEach`, também quando o teste falha ou estoura o tempo depois do primeiro salvamento

#### CT-05: A edição de avaliação existente com descrição acima de 80 é recusada sem o aviso de avaliação antiga
- **Dado que** o professor edita uma avaliação existente com a descrição dentro do limite
- **Quando** troca a descrição por um texto de 81 caracteres e salva
- **Então** a alteração não é gravada, a mensagem de limite aparece no contador e o aviso de avaliação antiga não é exibido

**Detalhes Técnicos:**
- Mesmo caminho do CT-04, com `fill()` de 81 caracteres na Descrição
- Oráculo: sem `.alert-warning` com `tem mais de 80 caracteres` e o `.character-counter-message` com a mensagem do limite; o texto do servidor não aparece no topo nem abaixo do campo, e a frase `deve ter no máximo 80 caracteres` aparece uma vez no texto visível da tela
- O aviso amarelo mede a descrição gravada (`Avaliation#saved_description_over_limit_warning?`): a recusa não gravou o texto longo, então ele não aparece; quem orienta sobre o limite é o contador do campo
- O valor no campo continua com 81 caracteres, sem truncamento
- O contador continua em erro na tela re-renderizada: a descrição foi alterada pelo professor, então o limite vale
- A edição reaberta mostra a descrição anterior: a alteração recusada não foi gravada
- Se a descrição longa chegar a ser gravada (a recusa falhou), a descrição anterior é devolvida no `afterEach`

#### CT-07: Avaliação já gravada acima de 80 abre com o contador neutro
- **Dado que** existe uma avaliação gravada com descrição acima de 80 caracteres
- **Quando** o professor abre a edição
- **Então** o aviso de **Observações** aparece, o contador mostra o tamanho sem estado de erro e a mensagem do campo fica oculta
- **E quando** o professor altera a descrição, o contador entra em erro

**Detalhes Técnicos:**
- Registro: o primeiro link `Editar` da lista cuja edição abre com a descrição acima do limite **e** visível.
  O tipo de avaliação que não permite desmembramento esconde a Descrição, e a visibilidade só se decide depois das requisições que a tela dispara ao abrir (`networkidle`)
- A view marca o campo com `data-character-limit-allow-saved-value="true"` enquanto a descrição gravada não foi alterada (`Avaliation#description_length_enforced?` falso)
- Alteração: `End` e um caractere digitado; o contador passa a `<tamanho + 1>/80` com a mensagem do campo
- O cenário não salva

#### CT-08: A avaliação já gravada acima de 80 salva a troca de data com o aviso visível
- **Dado que** existe uma avaliação gravada com descrição acima de 80 caracteres e com a Descrição visível na edição
- **Quando** o professor abre a edição, troca apenas a data e salva
- **Então** a avaliação é salva, a lista mostra a data nova e o aviso de **Observações** continua na edição reaberta, com a descrição longa inteira

**Detalhes Técnicos:**
- Registro: o mesmo filtro do CT-07, o primeiro link `Editar` da lista cuja edição abre com a descrição acima do limite **e** visível
- Na abertura, o aviso de limite (`.alert-warning` com `tem mais de 80 caracteres`) está visível e o contador não tem a classe `character-counter-over`
- Data: `#avaliation_test_date`, com a mesma troca do CT-04 (clique, seleção e digitação), tentando o dia útil seguinte até 5 vezes quando o servidor recusa com `deve ser um dia letivo`
- Oráculo do salvamento: URL de volta em `/avaliacoes` e a linha da avaliação, localizada pelo link de edição, com a data nova
- A edição reaberta mostra a descrição anterior inteira (`toHaveValue`) e o aviso de limite continua
- O limite só vale para a descrição alterada (`Avaliation#description_length_enforced?`): a troca de data em registro acima do limite não é bloqueada
- A data original é restaurada no `afterEach`, como no CT-04

### Cadastro em múltiplas turmas

#### CT-06: O cadastro em múltiplas turmas mostra o contador e recusa acima de 80
- **Dado que** o professor abre o cadastro em múltiplas turmas
- **Quando** preenche a descrição com 81 caracteres e salva
- **Então** o texto de ajuda e o contador aparecem no topo do formulário, o contador sinaliza o excesso antes do envio, a descrição é recusada no próprio campo e nenhuma avaliação é criada

**Detalhes Técnicos:**
- URL: `/avaliacoes/multiplas-turmas`
- Campo: `#avaliation_multiple_creator_form_description`, sem `maxlength`, com contador `.character-counter` em `0/80` e `p.help-block` com o mesmo texto de ajuda
- Submit: `input[type=submit][value="Salvar"]`, com 81 caracteres no campo
- Oráculo: sem `.help-inline` com `deve ter no máximo 80 caracteres. Use o campo Observações para textos longos`, `.character-counter-message` com a mensagem do limite, a frase `deve ter no máximo 80 caracteres` uma vez no texto visível da tela e a URL na rota de envio `/avaliacoes/criar-multiplas-turmas` (o `create_multiple_classrooms` renderiza `:multiple_classrooms` na falha, sem redirecionar)
- Nenhuma turma é marcada no formulário: o form não chega a gravar, e a contagem de avaliações da base não muda

## Autovalidação do roteiro

Cobertura: 6 das 7 linhas de critério do pedido têm `CT`.
A sétima (o Registro de avaliações) fica declarada fora do roteiro.

| Critério | `CT` que exercita |
| --- | --- |
| Não é possível salvar uma nova avaliação com descrição acima de 80 caracteres | CT-03 (cadastro da turma), CT-06 (múltiplas turmas) |
| Em avaliação existente, alterar data, peso ou notas salva sem exigir mudança na descrição | CT-04 (alteração de data em registro dentro do limite); CT-07 (registro acima do limite abre sem estado de erro); CT-08 (registro acima do limite salva a troca de data com o aviso visível) |
| Em avaliação existente, alterar a descrição exige que ela fique dentro do limite | CT-05, CT-07 |
| É exibido o aviso sugerindo o uso do campo Observações, sem bloquear o salvamento | CT-07 e CT-08 (pulados quando a base não tem registro acima do limite) |
| Em nenhum caso a descrição é truncada automaticamente pelo sistema | CT-02 (colagem), CT-03, CT-05 (o campo preserva o texto inteiro) |
| O professor é orientado, na própria tela, a usar o campo Observações | CT-01, CT-06 (texto de ajuda) |
| O Registro de avaliações continua exibindo descrições de até 80 caracteres | Fora do roteiro: o limite é garantido na origem, no cadastro, e o roteiro não cobre o relatório |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O `maxlength` do HTML corta o texto colado sem avisar | O campo não usa `maxlength`; o limite é mostrado pelo contador e garantido pelo servidor | `app/assets/javascripts/character_counter.js` |
| O cadastro não aceita registro acima do limite, então o CT-07 e o CT-08 dependem de dado já existente | O roteiro não cria dado de teste; sem registro na condição, o CT-07 e o CT-08 são pulados | `Avaliation#description_length_enforced?` |
| A Descrição fica oculta quando o tipo de avaliação não permite desmembramento | O CT-07 e o CT-08 só usam registro com a Descrição visível depois do carregamento da tela | `app/assets/javascripts/views/avaliations/form.js.erb` |
| O campo de data não aceita `fill()` por causa do `inputmask` | A troca de data é feita por clique, seleção e digitação | `data-mask="99/99/9999"` em `#avaliation_test_date` |
| A URL após falha no cadastro novo e a URL de sucesso são a mesma (`/avaliacoes`) | O oráculo do CT-03 é a mensagem de erro com o campo preservado, não a URL | `AvaliationsController#create` (`render :new` na falha, `respond_with resource, location: avaliations_path` no sucesso) |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Avaliações conceituais | Não têm descrição livre nem coluna de título no relatório |
| Impressão do Registro de avaliações com descrição de 80 caracteres | O relatório não faz parte desta funcionalidade; o limite é garantido no cadastro |
| Anúncio do leitor de tela (`aria-live`) | Coberto no Jest do componente (`spec/javascript/character_counter.test.js`); o Playwright não reproduz o leitor de tela |
