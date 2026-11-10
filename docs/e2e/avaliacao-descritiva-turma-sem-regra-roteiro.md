# Roteiro E2E: cadastro de avaliação descritiva em turma sem regra que permita descritiva

## Contexto

O cadastro de avaliação descritiva (`/avaliacoes-descritivas/novo`) só existe para turma cuja regra de avaliação permite lançamento descritivo (`ExamRule#allow_descriptive_exam?`, `app/models/exam_rule.rb:32`).
Quando a regra não permite, `DescriptiveExamsController#validate_opinion_type` responde com o alerta **"A regra de avaliação da turma informada não permite lançamento de avaliações descritivas."** e redireciona para a página inicial (`app/controllers/descriptive_exams_controller.rb:337-339`).

O redirect precisa encerrar a action.
Sem isso, o `new` segue até `authorize @descriptive_exam`; quando a policy nega, o `rescue_from Pundit::NotAuthorizedError` redireciona outra vez e a resposta sai como `AbstractController::DoubleRenderError` (erro 500) - o defeito relatado no Honeybadger.
Em `create` e `update`, o `render :new`/`render :edit` depois do redirect levanta o mesmo erro, sem depender da permissão do usuário.

Telas envolvidas:

- **Cadastro novo**: `/avaliacoes-descritivas/novo` (view `app/views/descriptive_exams/new.html.erb`), alcançada pelo menu **Avaliações > Avaliações descritivas**. Neste cenário ela não chega a renderizar: o alerta substitui o formulário.
- **Página inicial**: `/`, para onde o alerta devolve o usuário.
- **Envio do formulário**: `POST /avaliacoes-descritivas` (action `create`).

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run e sessão autenticada em `spec/e2e/.auth/user.json`.
- O usuário do `.env.e2e` precisa ter turma no perfil cuja regra de avaliação **não** permita avaliação descritiva.
  Na base demo, a turma do perfil tem regra com `opinion_type` `DONT_USE` (não permite descritiva) e o usuário é administrador (`admin` verdadeiro).
- A regra que decide o alerta no `create` é a da turma do perfil (`current_user_classroom`), não a da turma enviada no formulário: `select_options_by_user` busca `@exam_rules` da turma do perfil quando o usuário é administrador ou servidor (`app/controllers/descriptive_exams_controller.rb:281-298`, `:282-285`).

## Cenários

### Abrir o cadastro novo

#### CT-01: o cadastro novo volta para a página inicial com o alerta da regra
- **Dado que** o usuário tem como turma do perfil uma turma cuja regra de avaliação não permite avaliação descritiva
- **Quando** abre `/avaliacoes-descritivas/novo`
- **Então** a página inicial abre com o alerta da regra de avaliação e o formulário de cadastro não é renderizado

**Detalhes Técnicos:**
- Caminho: `/` (autenticado) > `/avaliacoes-descritivas/novo`
- Oráculo: a URL final termina em `/` (redirect para a página inicial) e `#flash-messages .alert-danger` traz o texto `A regra de avaliação da turma informada não permite lançamento de avaliações descritivas.`
- Com o defeito, o `new` não levantava erro para o usuário administrador (a policy aprova o administrador em `app/models/user.rb:237`, e o `render` implícito é pulado quando a resposta já saiu): o CT-01 guarda o resultado que o usuário vê, e o CT-02 é quem distingue a correção.

### Enviar o formulário

#### CT-02: o envio do formulário não renderiza a tela depois do redirect
- **Dado que** o usuário está na página inicial, com a turma do perfil sem regra que permita descritiva
- **Quando** o formulário de cadastro é enviado com os campos que o cadastro monta (turma do perfil, tipo de parecer por etapa e etapa em branco)
- **Então** a resposta volta para a página inicial com o alerta da regra, em vez de renderizar o formulário depois do redirect

**Detalhes Técnicos:**
- O formulário de cadastro não chega a ser montado para essa turma (o CT-01 redireciona antes): o envio é feito por um formulário equivalente, submetido pelo próprio navegador a partir da página inicial, com o `authenticity_token` do `meta[name=csrf-token]` e os campos `descriptive_exam[classroom_id]`, `descriptive_exam[opinion_type]` (`"3"`, `BY_STEP`) e `descriptive_exam[step_id]` (`""`), os mesmos do spec de controller (`spec/controllers/descriptive_exams_controller_spec.rb`)
- A etapa em branco é o que faz o registro não passar na validação e cair no ramo que re-renderiza o formulário (`app/controllers/descriptive_exams_controller.rb:31-43`); nada é gravado
- Turma enviada: `input[name="user[current_classroom_id]"]` do seletor de perfil, que é a turma usada pela validação
- Oráculo: a URL final é a página inicial (`/`) com `#flash-messages .alert-danger` no texto da regra; com o defeito a resposta é `AbstractController::DoubleRenderError` na URL `/avaliacoes-descritivas` (erro 500)

## Autovalidação do roteiro

Cobertura: os dois comportamentos que o card muda na resposta ao usuário (voltar para a página inicial com o alerta, em vez de seguir para o `authorize` ou re-renderizar a tela) têm `CT`.

| Critério | `CT` que exercita |
| --- | --- |
| Abrir "Avaliações descritivas > Novo" numa turma sem regra descritiva não devolve erro 500 | CT-01 |
| A tela informa que a regra não permite o lançamento, em vez de seguir a action | CT-01, CT-02 |
| O `create` não renderiza depois do redirect | CT-02 |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| Com o usuário do `.env.e2e` (administrador), o `new` já redirecionava antes da correção: a policy aprova o administrador e o `render` implícito é pulado quando a resposta já saiu | CT-01 fica como guarda do resultado visível, e o CT-02 assume a prova que distingue a correção. O vermelho foi medido: com o controller da base, o CT-01 fica verde e o CT-02 fica vermelho | `app/policies/application_policy.rb:7-9`, `app/models/user.rb:237`, `app/policies/descriptive_exam_policy.rb:2-4` |
| O formulário não é alcançável para a turma sem regra descritiva, então o ramo do `create` não é atingível por clique | O CT-02 envia o formulário equivalente pelo navegador, com os mesmos campos do spec de controller | `app/controllers/descriptive_exams_controller.rb:7-22`, `spec/controllers/descriptive_exams_controller_spec.rb` |
| O "Esperado" da issue pede o formulário de volta com a mensagem de regra não encontrada | Divergência contra o pedido, já assumida na implementação: para turma **com** regra que não permite descritiva o resultado é o redirect com alerta para a página inicial (o comportamento que o usuário autorizado já recebia); "regra não encontrada" é o caminho da turma **sem** nenhuma regra de avaliação | `app/controllers/descriptive_exams_controller.rb:309-311` (regra não encontrada) e `:337-339` (regra que não permite descritiva) |
| O `update` recebe a mesma guarda do `create` e não tem cenário aqui | Fora do roteiro: exigiria uma avaliação descritiva gravada cuja turma deixou de permitir descritiva, e o cenário salvaria registro de tela | `app/controllers/descriptive_exams_controller.rb:64-70` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Abrir "Novo" como professor cuja policy nega a permissão (o caminho do 500 em produção) | A sessão do E2E é de um usuário administrador, e a base demo não tem login de professor com senha conhecida. Não é papel do roteiro criar usuário nem trocar o setup de autenticação |
| Edição de avaliação descritiva em turma que deixou de permitir descritiva (`update`) | Exigiria registro prévio e um cenário que grava na base |
| Turma sem nenhuma regra de avaliação | Outro ramo do controller (`@exam_rules.blank?`), que renderiza o formulário com o aviso de regra não encontrada |
