# Relatórios HTML → PDF: motor PlutoBook (driver `pluto`)

O i-Diário gera PDF enviando HTML para o serviço de renderização (URL em `report_html_url`, nos secrets) através do `ReportGenerator`. O serviço oferece mais de um motor; o i-Diário usa dois:

| driver | quando usar |
|---|---|
| `pluto` (PlutoBook) | **relatório novo** e alvo da migração dos existentes |
| `chrome` | default do `ReportGenerator`; só para os relatórios ainda não migrados |

O default do método continua `:chrome`, então `driver: :pluto` é sempre explícito na chamada.

## Estado atual dos relatórios HTML

| relatório | controller | layout | driver |
|---|---|---|---|
| Registro de Frequência | `attendance_record_report_controller.rb` | `report_landscape` | `pluto` |
| Registro de Avaliações | `exam_record_report_controller.rb` | `report_landscape` | `pluto` |
| Registro de Frequência por aluno | `attendance_record_report_by_students_controller.rb` | `report_pluto` | `pluto` |
| Quadro de Aulas | `lessons_boards_controller.rb` | `report_pluto` | `pluto` |
| Impressão do plano de aula por disciplina | `discipline_lesson_plans_controller.rb` (`print`) | sem layout (`shared/contents_report`) | `pluto` |
| Impressão do plano de aula por áreas de conhecimento | `knowledge_area_lesson_plans_controller.rb` (`print`) | sem layout (`shared/contents_report`) | `pluto` |
| Impressão do plano de ensino por disciplina | `discipline_teaching_plans_controller.rb` (`show`, formato pdf) | sem layout (`shared/contents_report`) | `pluto` |
| Impressão do plano de ensino por áreas de conhecimento | `knowledge_area_teaching_plans_controller.rb` (`show`, formato pdf) | sem layout (`shared/contents_report`) | `pluto` |
| PEI (plano e versões) | `concerns/renders_iep_pdf.rb` | `pdf_individualized_educational_plan` | `chrome` |

Os registros de Frequência e de Avaliações são a exceção ao `report_pluto`. Os dois relatórios são em paisagem e têm cabeçalho próprio (turma, ano letivo, período ou etapa, disciplina e professor), repetido nas páginas conforme a configuração de cabeçalho. Legenda, observações, assinaturas e numeração saem em cada página, que o service de dados (`AttendanceRecordReportData`, `ExamRecordReportData`) já entrega montada. Por isso eles usam o layout mínimo `report_landscape` e declaram `@page`, cabeçalho e rodapé na própria view. Relatório em retrato com o cabeçalho padrão continua no `report_pluto`.

Os relatórios de registros de conteúdos (`discipline_lesson_plan_report_controller.rb`) e as impressões de plano (o plano de aula e o plano de ensino, por disciplina e por áreas de conhecimento) são a outra exceção.
Eles reproduzem o cabeçalho do `BaseReport` (título, brasão, entidade, órgão e unidade, numa página ou em todas conforme a configuração), e não o do `report_pluto`.
Os services de dados (`ContentsReportData` e `PlanPdfData`, sobre a `PositionedReportData`) entregam cada página já montada, com o cabeçalho, a identificação e o rodapé posicionados em pontos.
A `PlanPdfData` é a base das impressões de plano: a faixa de título das tabelas, as caixas dos campos do editor e os rótulos customizáveis; a `LessonPlanPdfData` acrescenta o que é só do plano de aula (as caixas de lista dos conteúdos e dos objetivos e a célula da unidade temática e do parecer), e a `TeachingPlanPdfData`, o que é só do plano de ensino (a identificação com o professor e o período escolar, a caixa do campo de abertura, que é a unidade temática ou os campos de experiência, e as dos conteúdos e dos objetivos).
Por isso a view `shared/contents_report` desenha a folha inteira e é renderizada sem layout.
A impressão do plano de ensino é pedida como `.pdf` (`show`); o controller troca o formato para HTML antes de montar a view, senão o Rails procura a view no formato pdf e não a acha.

## Ganho medido

Medições numa rede com volume de dados, 5 execuções por cenário, **mesmo HTML enviado aos dois motores** — a única variável é o motor. O valor é a mediana; o serviço tem outliers ocasionais de ~4s que a mediana absorve.

| relatório | HTML | chrome | pluto | PDF chrome | PDF pluto |
|---|---|---|---|---|---|
| Frequência, 1 turma | 16 KB | 1,01s | **0,50s** | 120 KB | **46 KB** |
| Frequência, unidade toda (78 turmas) | 239 KB | 3,01s | **1,38s** | 1.771 KB | **183 KB** |
| Quadro de Aulas | 9 KB | 0,92s | **0,46s** | 62 KB | **35 KB** |
| PEI (ainda no chrome) | 6 KB | 0,95s | **0,44s** | 59 KB | **42 KB** |

O pluto fica em torno de 2x mais rápido em todos os cenários, e a diferença de tamanho do PDF cresce com o volume: no relatório de unidade inteira o arquivo cai de 1,7 MB para 183 KB.

O serviço tem falhas transientes — durante as medições alguns POSTs devolveram `OpenTimeout` e a repetição imediata passou. O `ReportGenerator` hoje não tem retry.

**O chrome emite em `letter` (612×792pt), papel americano.** O `report_pluto` declara `size: A4 portrait`.

## Como chamar

```ruby
html_content = render_to_string(action: :report, layout: 'report_pluto')

response = ReportGenerator.call(html_content, driver: :pluto)
```

O `ReportGenerator` comprime o corpo com gzip automaticamente acima de `GZIP_THRESHOLD_BYTES` (1 MB). Abaixo do limiar o corpo vai form-encoded, a não ser que a chamada passe `as: :json`: a borda do serviço recusa com 403 alguns corpos form-encoded de relatórios extensos, e o mesmo conteúdo em JSON é aceito. Os registros de Frequência e de Avaliações usam essa opção.

Relatório emitido por formulário usa o concern `SendsPlutoReport`, que faz a chamada acima em JSON, publica o PDF numa URL própria com `send_pdf` e trata a falha do serviço: notifica o Honeybadger com o contexto recebido, põe o aviso `errors.general.report_generation_failed` no flash e devolve `false` para o controller voltar ao formulário. Resposta 200 sem a assinatura de PDF (o serviço pode responder com uma mensagem de erro em texto) segue o mesmo caminho, em vez de ser publicada como arquivo.

```ruby
include SendsPlutoReport

render_form unless send_pluto_report(
  t('routes.exam_record_report'),
  layout: 'report_landscape',
  error_context: { classroom_id: resource_params[:classroom_id] }
)
```

## Layout `report_pluto`

Use `app/views/layouts/report_pluto.html.erb`. Ele resolve cabeçalho, numeração de página e margens; o relatório entrega só o conteúdo.

O cabeçalho é o mesmo dos demais relatórios do i-Diário: o **título do relatório** sobre o **brasão** e a identificação da rede — apenas `entity_name` e `organ_name` do `current_entity_configuration`. O título vem do relatório, pelo `content_for :report_title`; o resto o layout resolve sozinho.

```erb
<% content_for :report_title, 'Registro de Frequência por aluno' %>
```

**O relatório não deve repetir esses dados na própria view** — sai duplicado no PDF. Não acrescente endereço, telefone ou e-mail: não é o que os relatórios daqui identificam.

O rodapé traz só "Página N de M", como margin box do `@page`. No pluto a numeração é responsabilidade do CSS da view, não de parâmetro da requisição:

```css
@page {
  size: A4 portrait;
  margin: 12mm 10mm 16mm 10mm;
  @bottom-right { content: "Página " counter(page) " de " counter(pages); vertical-align: top; padding-top: 4.2mm; }
}
```

**A margem inferior precisa comportar a numeração inteira**: o pluto não empurra o conteúdo para abrir espaço, e o que não couber vira sobreposição silenciosa. A validação tem de ser numa página **cheia** — página com sobra de espaço não exercita o encontro entre a última linha e a numeração.

### Estilo próprio do relatório

O relatório declara o que é dele no `content_for :head`, que o layout injeta depois do CSS base. O Quadro de Aulas é o exemplo: o `report_pluto` deixa `th` sem cor de fundo, e aquele relatório distingue cabeçalho de conteúdo por ela.

```erb
<% content_for :report_title, 'Quadro de Aulas' %>

<% content_for :head do %>
  <style>
    .lessons-table th { background-color: #DEDEDE; }
  </style>
<% end %>
```

Regra de `table`, `th` ou `td` declarada pelo relatório alcança também a tabela do cabeçalho do layout. O layout pina a posição e o corpo de fonte do cabeçalho por classe para ele sair igual em todos os relatórios; não sobrescreva `.report-header`.

## Armadilhas do motor

Todas observadas nos relatórios daqui, não deduzidas.

**O pluto não encolhe a página.** O chrome reduz o documento inteiro até o conteúdo caber, mascarando elementos largos demais e imprimindo a fonte menor do que o CSS declara. No pluto, o que excede a largura útil (190mm com as margens do `report_pluto`) vaza para fora do papel, e a fonte sai no tamanho declarado. Ao migrar um layout que estourava a área imprimível, **calibre pelo tamanho impresso no PDF antigo, não pelo CSS antigo** — o Quadro de Aulas declarava 12px e imprimia 11,2px (fator 0,935, medido com `pdftotext -bbox` na mesma palavra nos dois PDFs).

**Não repita o cabeçalho de tabela (`thead`) entre páginas.** O `report_pluto` declara `display: table-row-group`, e o relatório não deve voltar para `table-header-group`: o cabeçalho sai só no início da tabela. Com a repetição ligada, o pluto:

- ignora `break-inside` e `break-after` em `thead` e `tr` — nenhuma regra de quebra em linha de tabela tem efeito;
- quando a tabela começa empurrada para a página nova, desenha o cabeçalho duas vezes, com a segunda cópia por cima das primeiras linhas.

**O pluto quebra página entre quaisquer linhas de tabela**, com ou sem repetição. Linhas que precisam sair juntas (como Série e Turma no Registro de Frequência) vão numa **única célula**, empilhadas em `div` — o pluto não quebra dentro de uma linha. `break-inside: avoid` só tem efeito em bloco: envolver a tabela num `div` evita a quebra, mas empurra a tabela inteira para a página seguinte sempre que ela não cabe no espaço restante, e uma tabela maior que o espaço abaixo do cabeçalho deixa a primeira página praticamente vazia.

**Fundo de célula apaga borda compartilhada.** O pluto pinta o fundo da célula por cima da borda que ela divide com a vizinha: numa faixa com cor de fundo somem as linhas da grade. A cor de fundo vai na linha (`tr`), nunca na célula (inclusive a célula de título), com `border-collapse: collapse` e borda de 0,5pt. O pluto grava a borda como área preenchida, não como traço de linha: no modelo separado (`border-collapse: separate`) ou abaixo de 0,5pt a linha existe no arquivo, mas sai cinza no visualizador de PDF em 100%. Por isso a grade se confere no próprio visualizador, em 100% e numa faixa com fundo; imagem em alta resolução esconde o problema.

**Texto que ocupa a célula quase inteira quebra diferente do Prawn.** A célula de tabela do Prawn soma 1pt de tolerância à largura útil antes de quebrar o texto (`FPTolerance` do prawn-table) e aplica o ajuste de espaço entre pares de letras da Helvetica. O pluto desenha a borda do lado de dentro da célula e aplica o ajuste da Liberation Sans, que é menor: o par T-A aproxima 74 milésimos do corpo da fonte no pluto e 120 no Prawn. Um nome que no Prawn cabe numa linha quebra no pluto, e a linha da tabela fica mais alta que a do relatório migrado. Na migração de relatório com texto quebrando em célula, calibre o espaçamento lateral para igualar o início do texto e essa largura útil, medindo as bordas nos dois PDFs: no Prawn a borda é um traço centrado na posição da coluna, no pluto uma área preenchida.

**Largura declarada numa parte das células alarga a coluna.** O prawn-table só fixa a coluna quando o cabeçalho e as células das linhas têm `width`.
Declarada só nas linhas, ou só no cabeçalho, a largura vira a mínima da coluna e a sobra da página é repartida entre as colunas.
Num relatório de conteúdos curtos, as colunas de data saem bem mais largas que o valor do código, e quem reproduz a tabela em HTML precisa da mesma conta, conferida nas posições do PDF gerado pelo Prawn.

**Largura de coluna tirada do prawn-table vem da tabela inteira.**
Quando a largura das colunas sai do próprio prawn-table (`make_table(...).column_widths`), a tabela montada para a conta precisa ter todas as linhas da tabela do Prawn, inclusive a faixa de título que ocupa todas as colunas.
Enquanto o texto cabe, a faixa não muda nada; quando o texto das células não cabe na largura (a lista de áreas de conhecimento de um plano com dez áreas), o prawn-table usa a faixa para fechar a soma das colunas na largura da tabela.
Sem ela, as colunas somam mais que a largura e a caixa passa da borda das outras tabelas.

**A altura da linha igual não garante o texto na mesma altura.** A fonte embutida pelo pluto (Liberation Sans) tem ascendente maior que a Helvetica do Prawn, e coloca a linha de base mais abaixo dentro da mesma caixa de texto. Com padding simétrico a grade fecha na mesma altura e o texto sai deslocado dentro da célula. Confira as duas medidas separadas: a posição das bordas (renderize a página em alta resolução e procure as linhas escuras) e a posição da linha de base (`pdftotext -bbox`; `yMax` é a linha de base mais o descendente, quase igual nas duas fontes). Numa página com cabeçalho e grade, um cabeçalho mais curto e um texto mais baixo se cancelam e a primeira página parece certa; a página seguinte, que começa pela grade, mostra o desvio.

**Tamanhos de fonte misturados na mesma célula alargam a linha.** Um trecho em corpo 7 dentro de uma célula em corpo 8 forma uma caixa de linha com a altura das duas fontes, maior que qualquer uma delas. Cada linha secundária vira um bloco (`display: block`) com `line-height` próprio, e a altura fecha na medida declarada; um bloco vazio não ocupa altura, o mesmo que o Prawn faz com uma linha vazia no fim do texto.

**A borda fica dentro da caixa, e o espaço entre tabelas desconta isso.** No Prawn a borda é um traço centrado no limite da célula; no pluto ela ocupa o lado de dentro da caixa. Uma margem de 8pt entre a tabela de cabeçalho e a grade mede 8pt mais meia borda de cada lado; para reproduzir a distância entre os traços do Prawn, a margem desconta as duas metades.

**O pluto ignora `-webkit-line-clamp`.** Com `display: -webkit-box` o bloco não é limitado e o texto sai inteiro. Para limitar um texto a N linhas, a altura vai num bloco comum (`display: block`, `max-height` de N vezes a entrelinha, `overflow: hidden`), que corta sem reticências. Quando as reticências importam, o texto chega cortado do servidor: o `ColumnTitleTruncator` simula a quebra pelo `ReportTextLineCounter`, com a métrica da Helvetica Bold, que tem as mesmas larguras da fonte embutida pelo pluto, e o `max-height` continua como garantia. A simulação precisa seguir as oportunidades de quebra do pluto, e ele não quebra só nos espaços: quebra também depois de hífen entre letras (`auto-` / `avaliação`). Quando a simulação prevê menos linhas do que o pluto desenha, a linha das reticências cai além do `max-height` e o texto sai cortado sem elas.

**Rodapé com `position: absolute` não reserva espaço.**
O pluto desenha legenda, assinaturas e numeração posicionadas pelo pé da página por cima do que estiver ali, sem empurrar a tabela.
A faixa do rodapé vai no fluxo, como `padding-bottom` da página com a altura até o topo do rodapé, e a página tem altura mínima, não fixa: se a grade passar da faixa, a página cresce e o rodapé desce junto em vez de cobrir a última linha.
Isso só evita a sobreposição; para a grade não passar da folha, a paginação precisa ser pela altura que as linhas ocupam, não pela quantidade.
Linha com nome em duas ou três linhas (nome social, nome que quebra) e cabeçalho de coluna com título longo mudam essa altura.
O cabeçalho do relatório também: nome de escola que quebra na célula ao lado do brasão aumenta a tabela.
O `ExamRecordReportPaginator` e o `AttendanceRecordReportPaginator` fazem essa conta com o `ReportTextLineCounter` e as medidas do CSS de cada view.

**Texto numa área de altura fixa se mede na largura que ela tem no HTML.**
Uma faixa com `overflow: hidden` esconde a linha que não cabe, sem aviso.
Quando o texto que sobra continua em outro lugar (as observações do Registro de Frequência seguem numa página própria), o ponto de corte precisa ser calculado na largura da faixa na página do pluto, com a simulação de quebra do `ReportTextLineCounter`.
Medido numa largura maior, como a do relatório em Prawn, o corte cai depois do fim da última linha visível, e as palavras entre os dois pontos somem do PDF.

**O pluto não converte JPEG CMYK.** A imagem sai com as cores trocadas, sem erro nem aviso; o chrome converte e mascara o problema. O `EntityLogoUploader` grava a versão `pdf` do brasão em PNG sRGB, e é ela que `EntityConfiguration#logo_base64_data_uri` entrega. Brasão gravado antes dessa versão existir ainda sai com os bytes originais, e um JPEG CMYK nesse caso sai errado até ser reprocessado com `rake entity_logo:optimize`.

**O pluto grava uma cópia da imagem para cada `img`.**
Um brasão repetido no cabeçalho de cada página com `<img src="data:...">` entra no PDF uma vez por página, mesmo com o mesmo endereço, e um brasão com transparência leva junto a máscara.
Declarado uma vez no CSS como `background-image` de uma classe, ele é gravado uma vez e reaproveitado em todas as páginas.
`background-size: contain` numa caixa de 50pt centralizada reproduz o `fit: [50, 50]` do Prawn, que amplia ou reduz o brasão até caber.
Para conferir, `pdfimages -list arquivo.pdf` mostra o mesmo `object ID` em todas as páginas.

**Texto do editor se mede com o próprio Prawn.**
Os campos do editor de texto (atividades, recursos, avaliação, parecer) chegam com negrito, itálico, sublinhado, parágrafos e tamanho de fonte misturados na mesma linha, e a caixa que os imprime continua na página seguinte quando o texto não cabe.
Uma quebra de linha reimplementada para vários estilos erra em algum ponto (palavra que muda de estilo no meio, linha com corpo maior), e uma linha de diferença desloca todas as páginas seguintes.
O `PositionedLayout::PrawnText` passa o texto pelo parser de `inline_format` e pela caixa de texto do Prawn em dry run, e entrega cada fragmento com o texto, a fonte e a posição em que o Prawn o desenharia; a view só desenha os fragmentos.
O parser do Prawn imprime como texto as tags que não conhece (`div`, `span`, `img`) e não converte `&nbsp;`: o `PrawnText.inline_markup` leva o HTML do editor para o que o parser entende antes da medida.
A caixa do Prawn copia o resto do texto a cada linha, e o `height_of` mede o texto inteiro: chamados a cada página sobre o texto que sobrou, o custo cresce com o quadrado do tamanho do texto.
O `PrawnText` mede só um começo do texto, um pouco maior que o que cabe, e o resultado é o mesmo.
O `font_size` do Prawn com bloco devolve o corpo restaurado, não o valor do bloco: medida feita dentro dele (entrelinha, altura) se guarda numa variável lida depois do bloco.
O pluto desenha o itálico e o negrito-itálico da Liberation Sans com as mesmas larguras da Helvetica Oblique e Bold Oblique; o sublinhado do Prawn (traço 1,25pt abaixo da linha de base) vai como linha da grade.

## Conferir o motor de um PDF

```bash
pdfinfo arquivo.pdf | grep Creator   # pluto → Creator: PlutoBook
```

## Medir um relatório

Para comparar os motores, **renderize o HTML uma vez e envie o mesmo conteúdo aos dois** — assim a única variável é o motor:

1. Instancie o controller fora do ciclo de request e injete as ivars que a view consome. Sete `@current_entity` direto: o `current_entity` resolve o tenant por `request.host`, e a tabela `entities` não existe na conexão aberta pelo `using_connection`.
2. Chame `render_to_string(action:, layout: 'report_pluto', formats: [:html])` uma vez e guarde o HTML.
3. Passe esse mesmo HTML por `ReportGenerator.call(html, driver: :chrome)` e `driver: :pluto`, cronometrando cada chamada e repetindo ao menos 5 vezes. **Use a mediana.**
4. Grave os PDFs em `tmp/` e confira:

```bash
pdfinfo tmp/saida.pdf                              # páginas, tamanho da folha, motor
pdftoppm -png -r 80 -f 1 -l 1 tmp/saida.pdf pagina # inspeção visual
pdftotext -bbox -f 1 -l 1 tmp/saida.pdf saida.xml  # largura de palavra, para comparar métrica
```

Confira a **segunda** página e as quebras entre turmas/registros, não só a primeira — é onde o motor diverge. E valide em mais de uma rede e unidade: uma amostra só esconde quebra que cai em lugar diferente com outro volume.
