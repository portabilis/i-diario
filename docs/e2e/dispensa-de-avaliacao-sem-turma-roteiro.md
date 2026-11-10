# Roteiro E2E: dispensas de avaliação com o perfil sem turma

## Contexto

Duas telas da dispensa de avaliação partem da turma do perfil do usuário e quebram quando ela não existe: a listagem e o formulário de nova dispensa.
O caso do professor, que é o perfil com turma obrigatória, é o que a regra de negócio alcança; o do administrador é o que a correção não pode quebrar.

A listagem de dispensas de avaliação monta o filtro padrão com a turma e a disciplina do perfil do usuário.
Quando o perfil está sem turma e sem disciplina, esses valores vêm nulos, e o filtro chamava `.id` no nulo: a tela respondia com a página de exceção do Rails, sem listagem.

Com o conserto, a tela abre com os dois filtros em branco.
Sem turma para filtrar, a listagem volta vazia, que é o esperado.

A mesma tela cobre o segundo ponto do arquivo: a lista de opções do filtro é montada a partir da turma do perfil e, com o nulo dentro dela, a listagem estourava de novo ao montar cada opção.

No formulário de nova dispensa (`/dispensa-de-avaliacoes/novo`) a turma do perfil entra em outro ponto: para quem não é administrador nem servidor, as turmas e disciplinas do formulário são filtradas pela série da turma do perfil, e a leitura dessa série chamava `classrooms_grades` na turma nula.
A tela respondia com a página de exceção do Rails.
Com o conserto, o usuário sem turma no perfil é levado à página inicial com o alerta que as demais telas de lançamento já mostram, e o administrador, que monta o formulário por busca e não depende da turma do perfil, continua abrindo o formulário.

Telas envolvidas:

- **Dispensa de avaliações** (`/dispensa-de-avaliacoes`), listagem com os filtros de turma, aluno, disciplina, avaliação e data (view `app/views/avaliation_exemptions/index.html.erb`).
- **Nova dispensa de avaliação** (`/dispensa-de-avaliacoes/novo`), formulário com unidade, curso, série, turma, disciplina, etapa e avaliação (views `app/views/avaliation_exemptions/new.html.erb` e `_form.html.erb`).
- **Alterar perfil**, o seletor de perfil do topo da tela (`/conta/editar`), usado para chegar ao estado sem turma e para devolver o perfil ao que era (componente `app/javascript/components/ProfileChanger.vue`).

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run, com a base de demonstração (`demo.localhost`).
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Usuário do `.env.e2e` com papel de administrador: é esse papel que recebe a opção em branco no campo Turma do perfil, e é por ela que o cenário chega ao estado sem turma.

O spec lê o perfil que encontrou no começo e o devolve no fim, inclusive quando a asserção falha.
O perfil é coluna de `users` no banco, não de sessão: enquanto o estado sem turma está no ar, toda requisição do usuário atende sem turma, e por isso o arquivo se declara serial e pede rodada isolada.

O caminho do professor sem turma no perfil tem ramo próprio no controller (as turmas vêm do vínculo do professor, não do perfil) e está coberto por `spec/controllers/avaliation_exemptions_controller_spec.rb`.

O usuário da sessão do `.env.e2e` tem um único papel, o de administrador, e o seletor de perfil só oferece os papéis do próprio usuário: o navegador deste ambiente não alcança o estado de professor sem turma, e o roteiro não cria usuário no banco para alcançá-lo.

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

#### CT-03: administrador sem turma no perfil abre o formulário de nova dispensa

- **Dado que** o perfil do usuário está sem turma, e a conta tem papel de administrador
- **Quando** o usuário abre o formulário de nova dispensa de avaliação
- **Então** a tela responde 200, sem sair da URL, e o formulário aparece

**Detalhes Técnicos:**

- Caminho: `/dispensa-de-avaliacoes/novo`, com o perfil sem turma
- Como chegar ao estado: o mesmo do CT-02, em `/conta/editar`
- Oráculo: status 200 da resposta; `page.url()` terminando em `/dispensa-de-avaliacoes/novo`; `form#new_avaliation_exemption` visível
- É o controle da correção do formulário: o administrador monta o formulário por busca (`select2_unity`, `select2_classroom`, `select2_discipline`), sem depender da turma do perfil, e a forma ingênua do guarda (exigir a turma de todo mundo) o tiraria de uma tela que hoje funciona

### Caso do defeito não verificado na tela

#### CT-04: professor sem turma no perfil é levado à página inicial com o alerta

- **Dado que** o perfil do usuário está sem turma, e a conta tem papel de professor
- **Quando** o usuário abre o formulário de nova dispensa de avaliação
- **Então** a tela leva à página inicial com o alerta `É necessário vincular uma turma ao perfil atual para acessar esse cadastro`, sem a página de exceção

**Detalhes Técnicos:**

- Caminho: `/dispensa-de-avaliacoes/novo`, com o perfil de professor sem turma
- **Não verificado na tela:** o usuário da sessão deste ambiente tem um único papel, o de administrador, e o seletor de perfil exige turma para o papel de professor, então nenhum caminho de tela chega a esse estado; o roteiro não cria usuário no banco
- Oráculo previsto: URL diferente de `/dispensa-de-avaliacoes/novo`, com a mensagem no `.alert` da página inicial
- No spec fica como `test.fixme`, e o caso do professor segue coberto por `spec/controllers/avaliation_exemptions_controller_spec.rb`

## Autovalidação do roteiro

Cobertura: os dois critérios do defeito da listagem ("a tela abre com o filtro padrão" e "sem turma para filtrar, a listagem vem vazia em vez de estourar") são exercitados por CT-02; CT-01 é o controle de que o filtro padrão continua sendo preenchido para quem tem turma.
O critério do formulário ("o professor sem turma é levado à página inicial com o alerta, e o administrador sem turma continua abrindo o formulário") tem o lado do administrador em CT-03, verificado na tela, e o lado do professor em CT-04, não verificado.
Navegabilidade: CT-01, CT-02 e CT-03 foram percorridos na tela do run antes de virarem spec; CT-04 não tem caminho de tela neste ambiente.
Contadores: 4 cenários, 3 verificados na tela, 1 não verificado, 1 lacuna declarada (o estado de professor sem turma).

| Achado | Decisão | Evidência |
|---|---|---|
| A issue relata o erro na linha do filtro padrão e o plano aponta um segundo ponto na lista de opções do filtro | O cenário cobre os dois: a listagem percorre a lista de turmas com `map(&:id)`, então o segundo ponto cairia no mesmo 500 | `app/controllers/avaliation_exemptions_controller.rb:13-14` monta o filtro a partir de `@classrooms` e `@disciplines` |
| O estado sem turma depende do papel do usuário | A opção em branco no campo Turma do perfil só existe para papel que não é de professor; o usuário do `.env.e2e` é administrador, e o estado é alcançável pela tela | `app/javascript/components/CurrentClassroom.vue:72-73` monta a lista de turmas com uma opção vazia quando o papel não é de professor |
| O caminho do professor sem turma (turmas vindas do vínculo, não do perfil) | Fora do navegador: o professor não alcança o estado pelo seletor de perfil, que exige turma para esse papel; o ramo está coberto no spec do controller | `spec/controllers/avaliation_exemptions_controller_spec.rb`, contexto `with a teacher` |
| A listagem vazia poderia vir de filtro aplicado em vez de lista sem turma | Os dois filtros são conferidos em branco no próprio cenário, e sem turma a consulta não tem por onde casar registro | `app/models/avaliation_exemption.rb:55-57` aplica `by_classroom` com a lista vazia |
| O formulário de nova dispensa é outra tela do mesmo controller, com o mesmo defeito de turma nula | Virou cenário próprio: o guarda da ação `new` vale para quem não é administrador nem servidor, e as duas pontas são CT-03 (administrador, verificado) e CT-04 (professor, não verificado) | `app/controllers/avaliation_exemptions_controller.rb:8` |
| O estado do CT-04 não é alcançável pelo seletor de perfil | O papel de professor exige turma no perfil, e o usuário da sessão não tem papel de professor entre os disponíveis; o cenário entra como não verificado, com `test.fixme` no spec | `app/forms/current_role_form.rb:13`, `app/javascript/components/CurrentClassroom.vue:72-73` |
| O CT-03 sozinho não reproduz o defeito relatado | É o controle contra a forma ingênua do guarda, que tiraria o administrador do formulário; a prova de vermelho foi feita com essa forma aplicada à mão, e o cenário reprovou | `app/controllers/avaliation_exemptions_controller.rb:8` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Listagem de dispensas com o usuário sem turma e com filtro preenchido na URL | Já funcionava antes do conserto: com o filtro na URL, o valor padrão não chega a ser avaliado |
| Mesmo defeito do filtro padrão em outras três listagens | Fora do escopo deste card; registrado como pendência da fase de implementação |

## Divergências contra o critério de aceite

Nenhuma na tela: com o perfil sem turma e sem disciplina a listagem abre com os filtros em branco e a listagem vazia, com turma e disciplina no perfil o filtro continua nascendo preenchido, e o administrador sem turma continua abrindo o formulário de nova dispensa.

O caso do professor sem turma, que é o defeito relatado, não foi verificado na tela pelo motivo do CT-04.
