# Roteiro E2E: frequência em lote aberta sem o período

## Contexto

A tela da frequência em lote monta a tabela de lançamento a partir do período que chega na URL (`start_date` e `end_date`) de `create_or_update_multiple`.
Quem abre a tela por link direto, favorito, recarregamento ou pelo link do e-mail de confirmação pode chegar sem o período, ou com uma data que não existe no calendário.

Sem o período, a conversão da data estourava na montagem da tela e o professor recebia a página de erro do sistema, sem formulário.
Com o conserto, a requisição volta para o formulário da frequência em lote com o aviso de que é preciso informar uma data inicial e uma data final válidas.

Telas envolvidas:

- **Frequência em lote** (`/frequencia-em-lote/novo`), formulário de escolha de escola, turma, disciplina e período (view `app/views/daily_frequencies_in_batchs/new.html.erb`).
- **Frequência em lote - lançamento** (`/frequencia-em-lote/create_or_update_multiple`), a tela que o período da URL monta (view `app/views/daily_frequencies_in_batchs/create_or_update_multiple.html.erb`).

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run, com a base de demonstração (`demo.localhost`).
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Perfil com turma, disciplina e quadro de aulas no ano letivo corrente: sem quadro de aulas o controller redireciona para a home antes de montar a tela, e a abertura sem período não chega ao ponto do defeito.
- Turma do perfil com dia letivo dentro do calendário do ano corrente para o cenário de controle (`17/08/2026` na base de demonstração).

## Cenários

### Caso do defeito

#### CT-01: abrir a frequência em lote sem as datas do período

- **Dado que** o professor abre a rota que monta a tela da frequência em lote sem `start_date` e sem `end_date`
- **Quando** a página carrega
- **Então** chega no formulário da frequência em lote, com o aviso de que é preciso informar uma data inicial e uma data final válidas, e o formulário está pronto para nova escolha

**Detalhes Técnicos:**

- Caminho: `/frequencia-em-lote/create_or_update_multiple?classroom_id=<turma do perfil>&discipline_id=<disciplina do perfil>`
- Oráculo: a resposta final da navegação tem status 200; a URL termina em `/frequencia-em-lote/novo`; `#flash-messages .alert-danger` traz `Informe uma data inicial e uma data final válidas para lançar a frequência em lote.`; `#frequency_in_batch_form_start_date` está visível
- Sem o conserto a navegação devolve 500 (`NoMethodError: undefined method 'to_date' for nil`), com a página de exceção do Rails, e o formulário não aparece

#### CT-02: abrir a frequência em lote só com a data inicial

- **Dado que** a rota recebe `start_date` e não recebe `end_date`
- **Quando** a página carrega
- **Então** o resultado é o mesmo do CT-01: formulário com o aviso do período

**Detalhes Técnicos:**

- Caminho: mesma rota com `start_date=17/08/2026` e sem `end_date`
- Oráculo: igual ao CT-01
- Sem o conserto a conversão da data final em `nil` derruba a tela

#### CT-03: abrir a frequência em lote com uma data que não existe

- **Dado que** o período informado na URL tem a data final `31/06/2026`
- **Quando** a página carrega
- **Então** o resultado é o mesmo do CT-01: formulário com o aviso do período

**Detalhes Técnicos:**

- Caminho: mesma rota com `start_date=01/06/2026` e `end_date=31/06/2026` (junho não tem dia 31)
- Oráculo: igual ao CT-01
- Sem o conserto a conversão levanta `Date::Error` e derruba a tela do mesmo jeito

### Controle

#### CT-04: com período válido a tela da frequência em lote continua abrindo

- **Dado que** o período da URL é um dia letivo da turma do perfil
- **Quando** a página carrega
- **Então** a tela de lançamento abre com a tabela de alunos da turma e sem aviso de período

**Detalhes Técnicos:**

- Caminho: mesma rota com `start_date=17/08/2026&end_date=17/08/2026`, mais a turma e a disciplina do perfil
- Oráculo: a URL continua na rota do período; `#frequency-batch-form tbody tr` tem ao menos uma linha; nenhum `#flash-messages .alert-danger`
- É o controle do defeito: garante que o aviso do período não aparece em toda abertura, só quando o período falta ou não existe

## Autovalidação do roteiro

Cobertura: os critérios da issue ("a abertura sem as datas deixa de derrubar a tela" e "o professor recebe o aviso, ou volta ao formulário") são exercitados por CT-01; a mesma regra com data inexistente, que a issue trata como o mesmo defeito, por CT-03; CT-02 cobre o caso parcial; CT-04 é o controle de que a tela normal não mudou.

| Achado | Decisão | Evidência |
|---|---|---|
| A issue cita também o `POST` em JSON sem as datas | Fora do escopo do navegador: o salvamento da tela envia o período que o formulário tem, e a requisição sem as datas não é alcançável pela tela. O caminho está coberto por `spec/controllers/daily_frequencies_in_batchs_controller_spec.rb` | `app/controllers/daily_frequencies_in_batchs_controller.rb:249-257` responde o JSON de sucesso antes de usar o período |
| O `POST` como formulário (envio sem JavaScript) sem o período | Fora do escopo do navegador: o cenário exigiria enviar o formulário sem os campos de período e sem o JS que monta a tabela. Coberto pelo spec do controller | `spec/controllers/daily_frequencies_in_batchs_controller_spec.rb` |
| Como chegar ao ponto do defeito sem depender de id fixo da base | A turma e a disciplina do cenário saem dos campos ocultos do próprio formulário, que abre com o perfil da sessão | `app/views/daily_frequencies_in_batchs/new.html.erb` |
| O aviso de período precisa de um dia letivo para aparecer? | Não: o conserto redireciona antes de olhar o calendário, então o dia usado na URL é só o valor que a data inexistente e a data válida precisam ter | `app/controllers/daily_frequencies_in_batchs_controller.rb:936-943` |
| Perfil sem quadro de aulas | Fora do cenário: o `require_allocation_on_lessons_board` redireciona para a home antes do ponto do defeito, e o cenário reprovaria com o formulário certo por outro motivo | `app/controllers/daily_frequencies_in_batchs_controller.rb:821-828` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Salvamento sem JavaScript (`POST` de formulário) sem o período | O envio depende de o navegador mandar o formulário sem o JS que monta a tabela; o ramo é do controller e tem exemplo no spec do controller |
| Abertura da rota sem `classroom_id` | Ponta conhecida e fora deste card: sem a turma, a busca da turma falha depois do período e a tela ainda responde erro. Registrada como pendência da fase de implementação |

## Divergências contra o critério de aceite

Nenhuma: sem o período, ou com data inexistente, a tela deixa de derrubar e volta ao formulário com o aviso, e com período válido a tela de lançamento continua abrindo.
