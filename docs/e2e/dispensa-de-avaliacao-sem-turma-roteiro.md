# Roteiro E2E: listagem de dispensas de avaliação sem turma no perfil

## Contexto

A listagem de dispensas de avaliação monta o filtro padrão com a turma e a disciplina do perfil do usuário.
Quando o perfil está sem turma e sem disciplina, esses valores vêm nulos, e o filtro chamava `.id` no nulo: a tela respondia com a página de exceção do Rails, sem listagem.

Com o conserto, a tela abre com os dois filtros em branco.
Sem turma para filtrar, a listagem volta vazia, que é o esperado.

A mesma tela cobre o segundo ponto do arquivo: a lista de opções do filtro é montada a partir da turma do perfil e, com o nulo dentro dela, a listagem estourava de novo ao montar cada opção.

Telas envolvidas:

- **Dispensa de avaliações** (`/dispensa-de-avaliacoes`), listagem com os filtros de turma, aluno, disciplina, avaliação e data (view `app/views/avaliation_exemptions/index.html.erb`).
- **Alterar perfil**, o seletor de perfil do topo da tela (`/conta/editar`), usado para chegar ao estado sem turma e para devolver o perfil ao que era (componente `app/javascript/components/ProfileChanger.vue`).

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run, com a base de demonstração (`demo.localhost`).
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Usuário do `.env.e2e` com papel de administrador: é esse papel que recebe a opção em branco no campo Turma do perfil, e é por ela que o cenário chega ao estado sem turma.

O spec lê o perfil que encontrou no começo e o devolve no fim, inclusive quando a asserção falha.
O perfil é coluna de `users` no banco, não de sessão: enquanto o estado sem turma está no ar, toda requisição do usuário atende sem turma, e por isso o arquivo se declara serial e pede rodada isolada.

O caminho do professor sem turma no perfil tem ramo próprio no controller (as turmas vêm do vínculo do professor, não do perfil) e está coberto por `spec/controllers/avaliation_exemptions_controller_spec.rb`.

## Cenários

### Controle

#### CT-01: com turma e disciplina no perfil, o filtro nasce preenchido

- **Dado que** o perfil do usuário tem turma e disciplina
- **Quando** o usuário abre a listagem de dispensas de avaliação
- **Então** a tela responde 200 e os filtros de turma e de disciplina abrem preenchidos com os valores do perfil

**Detalhes Técnicos:**

- Caminho: `/dispensa-de-avaliacoes`
- Oráculo: status 200 e título `Dispensa de avaliações`; `[name="filter[by_classroom]"]` e `[name="filter[by_discipline]"]` com valor numérico; o texto escolhido em `#s2id_filter_by_classroom .select2-chosen` e em `#s2id_filter_by_discipline .select2-chosen` diferente de `Filtrar turma` e `Filtrar disciplina`
- É o controle da correção: sem os valores padrão, um conserto que apagasse o filtro padrão passaria no cenário do defeito e seria uma regressão que ninguém veria

### Caso do defeito

#### CT-02: sem turma e sem disciplina no perfil, a listagem abre vazia em vez de estourar

- **Dado que** o perfil do usuário está sem turma e sem disciplina
- **Quando** o usuário abre a listagem de dispensas de avaliação sem filtro na URL
- **Então** a tela responde 200, os dois filtros abrem em branco e a listagem mostra que não há registro

**Detalhes Técnicos:**

- Caminho: `/dispensa-de-avaliacoes`, com o perfil sem turma e sem disciplina
- Como chegar ao estado: em `/conta/editar`, abrir `Alterar perfil`, escolher a opção em branco do campo Turma e enviar o formulário; o envio sem turma grava o perfil sem turma, sem disciplina e sem professor
- Oráculo: status 200 e título `Dispensa de avaliações`; `[name="filter[by_classroom]"]` e `[name="filter[by_discipline]"]` vazios; o texto escolhido em `#s2id_filter_by_classroom .select2-chosen` e em `#s2id_filter_by_discipline .select2-chosen` igual a `Filtrar turma` e `Filtrar disciplina`; `#resources-tbody .no_record_found` visível
- Sem o conserto a navegação devolve 500 (`NoMethodError: undefined method 'id' for nil:NilClass`, na linha do filtro padrão), com a página de exceção do Rails

## Autovalidação do roteiro

Cobertura: os dois critérios da issue ("a tela abre com o filtro padrão" e "sem turma para filtrar, a listagem vem vazia em vez de estourar") são exercitados por CT-02; CT-01 é o controle de que o filtro padrão continua sendo preenchido para quem tem turma.
Navegabilidade: os dois cenários foram percorridos na tela do run antes de virarem spec.

| Achado | Decisão | Evidência |
|---|---|---|
| A issue relata o erro na linha do filtro padrão e o plano aponta um segundo ponto na lista de opções do filtro | O cenário cobre os dois: a listagem percorre a lista de turmas com `map(&:id)`, então o segundo ponto cairia no mesmo 500 | `app/controllers/avaliation_exemptions_controller.rb:13-14` monta o filtro a partir de `@classrooms` e `@disciplines` |
| O estado sem turma depende do papel do usuário | A opção em branco no campo Turma do perfil só existe para papel que não é de professor; o usuário do `.env.e2e` é administrador, e o estado é alcançável pela tela | `app/javascript/components/CurrentClassroom.vue:72-73` monta a lista de turmas com uma opção vazia quando o papel não é de professor |
| O caminho do professor sem turma (turmas vindas do vínculo, não do perfil) | Fora do navegador: o professor não alcança o estado pelo seletor de perfil, que exige turma para esse papel; o ramo está coberto no spec do controller | `spec/controllers/avaliation_exemptions_controller_spec.rb`, contexto `with a teacher` |
| A listagem vazia poderia vir de filtro aplicado em vez de lista sem turma | Os dois filtros são conferidos em branco no próprio cenário, e sem turma a consulta não tem por onde casar registro | `app/models/avaliation_exemption.rb:55-57` aplica `by_classroom` com a lista vazia |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Listagem de dispensas com o usuário sem turma e com filtro preenchido na URL | Já funcionava antes do conserto: com o filtro na URL, o valor padrão não chega a ser avaliado |
| Formulário de nova dispensa com o perfil sem turma | Defeito diferente, no mesmo controller, e não faz parte deste card; registrado como pendência da fase de implementação |
| Mesmo defeito do filtro padrão em outras três listagens | Fora do escopo deste card; registrado como pendência da fase de implementação |

## Divergências contra o critério de aceite

Nenhuma: com o perfil sem turma e sem disciplina a tela abre com os filtros em branco e a listagem vazia, e com turma e disciplina no perfil o filtro continua nascendo preenchido.
