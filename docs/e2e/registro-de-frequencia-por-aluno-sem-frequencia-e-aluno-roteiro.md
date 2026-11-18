# Roteiro E2E: Registro de frequência por aluno sem turma com frequência e aluno no período

## Contexto

O Registro de frequência por aluno monta uma linha por turma do filtro que tenha, ao mesmo tempo, frequência lançada no período e aluno enturmado nele.
A consulta de frequência não filtra por ano letivo, mas a de matrículas filtra pelo ano da turma, então um recorte pode ter frequência lançada e nenhum aluno enturmado.
Quando nenhuma turma do filtro tem as duas coisas, a emissão levanta `DailyFrequenciesNotFoundError` e o controller devolve o formulário com o aviso em `flash.now[:alert]`, em vez de estourar na montagem do relatório.

Telas envolvidas:

- **Registro de frequência por aluno** (`/relatorios/registro-de-frequencia-por-aluno`), o formulário com Escola, Turma, Período, Data inicial, Data final e o botão Imprimir (view `app/views/attendance_record_report_by_students/form.html.erb`).
- **A aba do envio**, que o Imprimir abre por `target="_blank"`: com relatório, ela baixa o PDF; sem turma com frequência e aluno, ela abre o mesmo formulário com o aviso.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run, com a base de demonstração (`demo.localhost`).
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Usuário do `.env.e2e` com papel de administrador e professor assumido: é o que abre o formulário com a turma e o período do perfil e o que recebe a opção "Todas" no campo Turma.
- A janela de datas precisa ter frequência lançada em alguma turma da escola que não tenha aluno enturmado no ano letivo do formulário.
  O formulário traz o ano letivo do perfil, e o cenário usa 6 a 31 de janeiro do ano anterior a ele: na base de demonstração há frequência nessa janela em turmas de 2025 e de 2026.
- O ambiente do run não tem o serviço de conversão HTML para PDF configurado, então a emissão bem-sucedida não é verificável aqui (ver "Fora de escopo").

## Cenários

### Caso do defeito

#### CT-01: o envio sem turma com frequência e aluno devolve o formulário com o aviso

- **Dado que** o formulário está aberto com a Escola do perfil e o ano letivo do perfil
- **Quando** o usuário escolhe a Turma "Todas", informa de 6 a 31 de janeiro do ano anterior e clica em `Imprimir`
- **Então** a aba do envio abre o formulário de novo, com o aviso "Não foram encontradas frequencias nessa turma e nesse periodo" e as datas que ele informou, em vez da página de exceção

**Detalhes Técnicos:**

- Caminho: `/relatorios/registro-de-frequencia-por-aluno`
- Como chegar ao recorte: campo Turma (`#s2id_attendance_record_report_by_student_form_classroom_id`) aberto no select2 e a opção "Todas" escolhida, o que leva o campo Período a `all`; as datas entram com o teclado, porque o campo tem máscara (`06/01/<ano anterior>` e `31/01/<ano anterior>`)
- O formulário abre o envio em outra aba (`target="_blank"`), então o cenário escuta a nova página do contexto antes do clique
- Oráculo: `.alert.fade.in.alert-danger` da aba do envio com o texto `Não foram encontradas frequencias nessa turma e nesse periodo`; título da aba igual a `Registro de frequência por aluno`; `#attendance_record_report_by_student_form_start_at` com a data informada
- Sem o conserto a aba do envio é a página de exceção do Rails (`NoMethodError: undefined method 'each' for nil:NilClass`, em `_student_fields.html.erb:2`), sem aviso e com outro título
- O recorte é o que separa o caminho novo do que já existia: com uma turma só, a consulta de frequência voltaria vazia e o aviso sairia pela guarda anterior, que já cobria o caso de nenhuma frequência no período

## Autovalidação do roteiro

Cobertura: o critério "a tela avisar em vez de estourar" é exercitado por CT-01, que é o único caminho visível que a correção muda.
Aderência: CT-01 rastreia a esse critério; não há cenário de validação, borda ou navegação porque a correção de defeito não abre ramo novo na tela.
Navegabilidade: o cenário foi percorrido na tela do run antes de virar spec, com e sem o conserto.

| Achado | Decisão | Evidência |
|---|---|---|
| O critério também admite "o relatório sair" | A saída em PDF depende do serviço de conversão HTML para PDF, que o ambiente do run não tem: sem ele o controller levanta `ArgumentError: must pass :url` antes de responder o arquivo. O cenário cobre o outro ramo, e a emissão bem-sucedida continua coberta pelo spec de unidade do relatório | `app/services/report_generator.rb:17` |
| Uma turma só não chega ao caminho novo | O cenário usa "Todas": com a turma do perfil e a mesma janela, a consulta de frequência volta vazia e o aviso sai pela guarda que já existia, sem exercitar a correção | Consulta de frequência restrita à turma; a base tem frequência na janela em turmas de outro ano letivo |
| A aba do envio mostra duas mensagens de erro | Além do aviso, o formulário reexibido traz a notificação genérica e o erro do campo Turma, porque o formulário acrescenta um erro depois da validação e ninguém o lê. É débito anterior a esta correção e ficou fora do escopo; o oráculo lê o aviso pelo seletor do flash, que é o elemento que a correção mudou | `app/forms/attendance_record_report_by_student_form.rb:53-57` |
| O aviso é o mesmo do caso "nenhuma frequência no período" | A correção reaproveita a mensagem que já existe, por decisão de escopo: uma mensagem nova para "sem aluno enturmado" exigiria outra exceção e outro tratamento no controller | `app/reports/attendance_record_report_by_student.rb` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Emissão bem-sucedida, com turma que tem frequência e aluno no período | O ambiente do run não tem o serviço de conversão HTML para PDF configurado, e a emissão falha antes de responder o arquivo. O caminho normal é coberto pelo spec de unidade do relatório, que prova que a guarda não barra a turma com as duas coisas |
| Filtro de uma turma só, com frequência e sem aluno no período | Depende de uma turma da base com frequência e sem matrícula no mesmo ano letivo, que a base de demonstração não tem no ano corrente |

## Divergências contra o critério de aceite

Nenhuma: no recorte sem turma com frequência e aluno, a tela volta ao formulário com o aviso em vez de estourar, e o comportamento é o mesmo que a tela já tinha para o caso de nenhuma frequência no período.
