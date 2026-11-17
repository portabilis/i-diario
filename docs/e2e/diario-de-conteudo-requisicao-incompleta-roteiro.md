# Roteiro E2E: requisição incompleta no Diário de conteúdo por componente

## Contexto

O Diário de conteúdo por componente grava duas linhas por lançamento: o `discipline_content_record`,
que liga professor, componente e aula, e o `content_record`, que guarda unidade, turma, data,
atividades e conteúdos.
O formulário manda os dois no mesmo POST, com os campos do registro de conteúdo dentro do bloco
`discipline_content_record[content_record_attributes]`.

O `Salvar` monta o registro em duas etapas antes de validar: constrói o `content_record` a partir do
bloco que chegou e, em seguida, atribui professor, conteúdos e origem a ele.
Numa requisição sem esse bloco a montagem encontrava o registro de conteúdo nulo e estourava antes
de qualquer validação: a tela devolvia a página de erro do Rails, e nem a validação nem a gravação
aconteciam.

Na edição o defeito tinha outra porta: o bloco chegava completo, mas sem o `id` do registro de
conteúdo que já existe.
O `accepts_nested_attributes_for` de um `belongs_to` só atualiza o registro existente quando o `id`
vem nos atributos; sem ele, o Rails construía um `ContentRecord` novo no lugar do atual.
Esse registro novo não tinha professor, e a validação de vínculo levantava exceção sem mensagem: de
novo a página de erro, e o registro de conteúdo que existia ficaria órfão se a gravação passasse.

O contrato: requisição sem o bloco do registro de conteúdo volta ao formulário com as mensagens de
validação na criação e segue para a listagem na edição, sempre sobre o registro de conteúdo que já
existe; nada é gravado pela metade e nenhum registro de conteúdo é trocado ou criado.

Oráculo: a resposta que o navegador recebe do `Salvar` e a página que ela renderiza.
A página de erro do Rails responde 500 e não tem nem o formulário nem a listagem, então ela
distingue o defeito do conserto nos dois lados.
Na edição o oráculo se fecha no formulário reaberto: o par `content_record_attributes[id]` é o mesmo
de antes do salvamento, o texto digitado nas atividades está lá e os conteúdos marcados continuam
marcados - é isso que prova que a gravação caiu no registro de conteúdo que já existia, e não num
novo.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` deste run, com a base de demonstração (`demo.localhost`)
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Perfil com professor, turma e componente correntes: sem eles o formulário de novo registro
  redireciona para a tela inicial
- Pelo menos um registro de conteúdo por componente na listagem, com conteúdos marcados, para a
  edição: a automação usa a primeira linha da listagem, que é o registro que a tela oferece primeiro,
  em vez de fixar um id no spec

## Cenários

### Defeito e conserto

#### CT-01: criar o registro sem os dados do registro de conteúdo

- **Dado que** o usuário abre o novo registro de conteúdo por componente com o formulário completo
- **Quando** o POST do `Salvar` sai sem os campos do registro de conteúdo
- **Então** a tela volta ao formulário com "Por favor, verifique os campos obrigatórios e tente
  novamente", com os erros nos campos obrigatórios e com "Ao menos um conteúdo deve ser selecionado",
  e nenhum registro é gravado

Oráculo: o status da resposta do POST (200, com o formulário renderizado, em vez de 500) e o total
da listagem, lido antes e depois do salvamento, que tem de continuar igual.

**Detalhes Técnicos:**
- URL: `POST /registros-de-conteudos-por-disciplina`, a partir do formulário de
  `/registros-de-conteudos-por-disciplina/novo`
- Seletores: `form.smart-form`,
  `[name^="discipline_content_record[content_record_attributes]"]` (os campos removidos),
  `#discipline_content_record_content_record_attributes_record_date`, `.alert-danger`, `.help-inline`,
  `#page_entries_info`
- Espera: o campo de data visível no formulário aberto (`toBeVisible`, `timeout: 30000`) e o
  carregamento da página depois do clique no `Salvar`
- Asserção: status 200; a URL de volta em `/registros-de-conteudos-por-disciplina`; o formulário
  renderizado; o aviso de campos obrigatórios e o erro de conteúdos visíveis; o total da listagem
  igual ao de antes

#### CT-02: editar o registro sem o id do registro de conteúdo

- **Dado que** o usuário abre a edição de um registro de conteúdo por componente existente e digita
  um texto nas atividades
- **Quando** o POST do `Salvar` sai com os campos do registro de conteúdo, mas sem o `id`
- **Então** a tela segue para a listagem, e o formulário reaberto mostra o mesmo registro de conteúdo,
  o texto digitado e os conteúdos que já estavam marcados

Oráculo: o status da resposta (302, o redirecionamento para a listagem, em vez de 500) e, no
formulário reaberto, o valor de `#discipline_content_record_content_record_attributes_id` igual ao
de antes do salvamento, o texto nas atividades e os `content_ids` marcados.
Um `ContentRecord` novo apareceria com outro `id`, e uma gravação recusada deixaria o texto fora do
formulário.

**Detalhes Técnicos:**
- URL: `POST /registros-de-conteudos-por-disciplina/<id>`, a partir do formulário de
  `/registros-de-conteudos-por-disciplina/<id>/editar`
- Seletores: `#discipline_content_record_content_record_attributes_id`,
  `#discipline_content_record_content_record_attributes_daily_activities_record`,
  `#contents-list input:checked`, `table#resources tbody tr a[href$="/editar"]`
- Espera: o formulário visível (`toBeVisible`, `timeout: 30000`)
- Asserção: status 302; a URL de volta na listagem; depois de reabrir a edição, o mesmo `id` de
  registro de conteúdo, o texto digitado e a mesma lista de conteúdos marcados
- O texto digitado é devolvido ao valor de antes no fim do cenário, para a base do run ficar como
  estava

#### CT-03: editar o registro sem os dados do registro de conteúdo

- **Dado que** o usuário abre a edição de um registro existente
- **Quando** o POST do `Salvar` sai sem nenhum campo do registro de conteúdo
- **Então** a tela segue para a listagem, e o formulário reaberto mostra o mesmo registro de conteúdo
  com os conteúdos que já estavam marcados

Oráculo: o status da resposta (302, o redirecionamento para a listagem, em vez de 500) e, no
formulário reaberto, o mesmo `id` de registro de conteúdo e a mesma lista de conteúdos marcados.
Sem a leitura tolerante do bloco ausente, o salvamento estoura ao montar a lista de conteúdos; sem a
guarda na edição, ele zeraria os conteúdos do registro.

**Detalhes Técnicos:**
- URL: `POST /registros-de-conteudos-por-disciplina/<id>`, a partir do formulário de
  `/registros-de-conteudos-por-disciplina/<id>/editar`
- Seletores: os mesmos do CT-02, sem o campo de atividades
- Espera: o formulário visível (`toBeVisible`, `timeout: 30000`)
- Asserção: status 302; a URL de volta na listagem; depois de reabrir a edição, o mesmo `id` de
  registro de conteúdo e a mesma lista de conteúdos marcados

## Autovalidação do roteiro

- Critérios cobertos: 3 de 3. A criação sem o bloco volta ao formulário com validação (CT-01); a
  edição sem o `id` grava no registro de conteúdo existente (CT-02); a edição sem o bloco não perde
  nem troca o registro de conteúdo (CT-03).
- Cenários com automação: 3 de 3 (`spec/e2e/diario-de-conteudo-requisicao-incompleta.spec.js`).
- Cenários não verificáveis na base do run: 0.
- Lacuna declarada: 0.

| Achado | Decisão | Evidência |
|---|---|---|
| O defeito não aparece por um clique comum no `Salvar`: o formulário sempre manda o bloco do registro de conteúdo, com o `id` na edição | A automação tira os campos do próprio formulário antes do clique, e o navegador envia exatamente a requisição que os faults mostram, sem reescrever o corpo por fora da tela | `app/views/discipline_content_records/_form.html.erb` (campos do bloco sempre renderizados; `hidden_field :id` na edição) |
| A tela em modo de desenvolvimento responde com a página de exceção do Rails, e não com o aviso "Ops! Ocorreu um erro" que existe em produção | A asserção não depende do texto da página de erro: ela exige a resposta 200 com o formulário (criação) ou com a listagem (edição), e qualquer 500 reprova | `app/controllers/application_controller.rb:11-13` e `:528-534` (`rescue_from Exception` só fora de desenvolvimento) |
| O total da listagem não prova sozinho que nada foi gravado, porque um registro incompleto também não apareceria com os campos obrigatórios | O total entra como asserção de apoio no CT-01, e a prova principal é a resposta do POST | `app/models/content_record.rb` (validações de unidade, turma, data e conteúdos) |
| O registro usado na edição não pode ser fixado no spec: ids da base de demonstração não são estáveis entre execuções | A automação lê o caminho de edição da primeira linha da listagem e guarda o `id` do registro de conteúdo antes de salvar | `table#resources tbody tr` da listagem |
| O texto digitado no CT-02 altera um registro da base do run | O cenário devolve o campo ao valor que encontrou antes de encerrar, e confere no formulário reaberto | `#discipline_content_record_content_record_attributes_daily_activities_record` |
