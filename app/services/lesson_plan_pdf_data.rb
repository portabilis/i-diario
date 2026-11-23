# Base das impressões do plano de aula (por disciplina e por áreas de conhecimento), já paginadas e
# posicionadas para a view só desenhar. O documento impresso tem a identificação, a tabela do plano
# (com a célula própria de cada impressão), as caixas de texto dos conteúdos, dos objetivos e dos
# campos do editor (atividades, recursos, avaliação, referências e adaptação curricular), que
# continuam na página seguinte quando não cabem, e as informações adicionais (parecer). As caixas e
# as células medem o texto com o próprio Prawn (PositionedLayout::PrawnText), para quebrar e paginar
# como o relatório impresso.
#
# A subclasse informa o título, os blocos da identificação, o tipo do plano (`record_type`, que
# escolhe as traduções dos rótulos) e a célula da tabela do plano (`plan_cell`), e pode desligar a
# caixa dos objetivos (`objectives?`).
class LessonPlanPdfData < PositionedReportData
  TEXT_SIZE = 10
  LABEL_SIZE = 8
  # O texto das caixas começa 5pt dentro da borda esquerda e ocupa a largura menos 10pt.
  TEXT_INSET = 5
  TEXT_WIDTH = BOUNDS_WIDTH - (2 * TEXT_INSET)
  # O rótulo da caixa fica com a linha de base 10pt abaixo do topo dela, e o texto começa 15pt
  # abaixo do topo.
  LABEL_BASELINE = 10
  TEXT_TOP = 15
  # A caixa começa na página seguinte quando sobram menos de 45pt.
  MIN_BOX_SPACE = 45
  # Os campos do editor ganham 180pt de altura além da do texto, até o fim da página.
  EDITOR_BOX_EXTRA = 180
  EDITOR_BOX_BOTTOM = 5
  # A caixa dos conteúdos e dos objetivos ganha 30pt além do texto na primeira página e 15pt nas
  # seguintes, e para 15pt antes do fim da área.
  LIST_BOX_EXTRA = 30
  LIST_BOX_CONTINUATION_EXTRA = 15
  LIST_BOX_BOTTOM = 15
  # Com o cabeçalho só na primeira página, o conteúdo termina GAP acima da margem inferior; com o
  # cabeçalho em todas, 10pt acima.
  HEADER_ON_FIRST_PAGE_FOOTER_SPACE = GAP

  # Célula de texto do prawn-table: a caixa de texto é 1pt mais larga e mais alta que a área útil,
  # e o texto desce metade da entrelinha e do descendente da fonte regular no corpo padrão.
  CELL_TOLERANCE = 1
  CONTINUATION_TOP_PADDING = COLUMN_HEADER_PADDING[0]
  MIN_SPLIT_LINES = 2
  CELL_TEXT_DROP = (PositionedLayout::CellLayout::LINE_GAP[:normal] + DESCENDER) *
                   PositionedLayout::CellLayout::DOCUMENT_FONT_SIZE / 2

  EDITOR_FIELDS = [
    [:activities, 'actives_methodology', 'Atividades/metodologia'],
    [:resources, 'resources', 'Recursos'],
    [:evaluation, 'avaliation', 'Avaliação'],
    [:bibliography, 'references', 'Referências'],
    [:curriculum_adaptation, 'curriculum_adaptation', 'Adaptação curricular']
  ].freeze

  def initialize(entity_configuration:, lesson_plan:, teacher:)
    super(entity_configuration: entity_configuration)
    @lesson_plan = lesson_plan
    @teacher = teacher
    @prawn_text = PositionedLayout::PrawnText.new
  end

  private

  # --- definidos pela subclasse ----------------------------------------------------------------

  # Tipo do plano nas chaves de tradução: `discipline` ou `knowledge_area`. Escolhe os rótulos dos
  # conteúdos e dos objetivos (`activerecord.attributes.<tipo>_lesson_plan.*`) e os rótulos
  # customizáveis dos campos do editor (`navigation.<campo>_by_<tipo>`).
  def record_type
    raise NotImplementedError
  end

  # Rótulo e texto da célula da tabela do plano, abaixo da faixa de título, ou nil quando não há.
  def plan_cell
    raise NotImplementedError
  end

  # --- documento ---------------------------------------------------------------------------

  def header_unity_name
    @lesson_plan.unity.name
  end

  def date_text(date)
    date.strftime('%d/%m/%Y')
  end

  def flow_bottom
    BOUNDS_HEIGHT - (@header_on_all_pages ? FOOTER_SPACE : HEADER_ON_FIRST_PAGE_FOOTER_SPACE)
  end

  def build_pages
    new_page(first: true)
    identification
    @cursor += GAP

    class_plan_table
    list_box(contents_label, contents_text)
    list_box(objectives_label, objectives_text) if objectives?
    EDITOR_FIELDS.each { |field, key, default| editor_box(editor_label(key, default), @lesson_plan.send(field)) }
    additional_information_table if @lesson_plan.opinion.present?
  end

  # --- tabelas -------------------------------------------------------------------------------

  def class_plan_table
    rich_table(Translator.t('navigation.lesson_plans_menu'), plan_cell)
  end

  def additional_information_table
    rich_table('Informações adicionais', ['Parecer', @lesson_plan.opinion.to_s])
  end

  # Tabela com a faixa de título e, quando há, uma célula com o rótulo em 8pt negrito e o texto
  # do editor abaixo dele. A tabela começa na página seguinte quando a faixa não cabe.
  def rich_table(table_title, cell)
    title_row = full_width_title(table_title)
    start_table(title_row[:height])
    draw_row(title_row)
    @cursor += title_row[:height]
    rich_cell(*cell) if cell
  end

  # A célula que não cabe no que sobra da página é dividida e continua na página seguinte, sem
  # perder texto; ela só vai inteira para a página seguinte quando ali cabem menos de
  # MIN_SPLIT_LINES linhas dela. Cada pedaço termina na última linha que ele leva, e a continuação
  # começa CONTINUATION_TOP_PADDING abaixo da borda, porque não tem o rótulo.
  def rich_cell(label, text)
    content = "<font size='#{LABEL_SIZE}'><b>#{label}</b></font>\n#{markup(text)}"
    top_padding = VALUE_PADDING[0]

    loop do
      height = rich_cell_height(content, top_padding)
      new_page if height > space_left && !at_flow_top? && !splittable_here?(content, top_padding)

      box = cell_box(content, [height, space_left].min, top_padding)
      segment_height = box[:remaining].empty? ? height : cell_height(box, top_padding)
      @layout.add_rect(x: 0, y: @cursor, width: BOUNDS_WIDTH, height: segment_height)
      draw_fragments(box[:fragments], left: VALUE_PADDING[3], top: @cursor + top_padding + CELL_TEXT_DROP)
      @cursor += segment_height
      break if box[:remaining].empty?

      new_page
      content = box[:remaining]
      top_padding = CONTINUATION_TOP_PADDING
    end
  end

  def at_flow_top?
    frame_height < space_left + FLOAT_PRECISION
  end

  def splittable_here?(content, top_padding)
    box = cell_box(content, space_left, top_padding)
    box[:fragments].map { |fragment| fragment[:baseline] }.uniq.size >= MIN_SPLIT_LINES
  end

  def cell_box(content, box_height, top_padding)
    @prawn_text.formatted_box(
      content, width: BOUNDS_WIDTH - VALUE_PADDING[1] - VALUE_PADDING[3] + CELL_TOLERANCE,
               height: box_height - top_padding - VALUE_PADDING[2] + CELL_TOLERANCE, size: TEXT_SIZE
    )
  end

  # Altura natural da célula no prawn-table: a do texto mais a entrelinha da última linha e o
  # padding.
  def rich_cell_height(content, top_padding)
    cell_height(cell_box(content, 1_000_000, top_padding), top_padding)
  end

  def cell_height(box, top_padding)
    box[:height] + box[:line_gap] + top_padding + VALUE_PADDING[2]
  end

  # --- caixas de texto -----------------------------------------------------------------------

  # Conteúdos e objetivos: a caixa tem a altura do texto mais uma folga e para antes do fim da
  # área. O texto que não coube continua numa caixa na página seguinte, com a formatação.
  def list_box(label, text)
    new_page if space_left < MIN_BOX_SPACE
    draw_box_label(label)

    measured = text
    content = markup(text)
    extra = LIST_BOX_EXTRA
    loop do
      text_height = @prawn_text.plain_height(measured, width: TEXT_WIDTH, size: TEXT_SIZE,
                                                       limit: space_left - LIST_BOX_BOTTOM - extra)
      box_height = text_height ? [space_left - LIST_BOX_BOTTOM, text_height + extra].min : space_left - LIST_BOX_BOTTOM
      remaining = draw_text_box(content, box_height: box_height, text_height: box_height - TEXT_TOP)
      break if remaining.empty?

      new_page
      content = list_continuation(remaining)
      measured = remaining.map { |fragment| fragment[:text] }.join
      extra = LIST_BOX_CONTINUATION_EXTRA
    end
  end

  # Campos do editor: a caixa tem a altura do texto, medida com as tags contando como texto, mais
  # EDITOR_BOX_EXTRA, e vai até o fim da página quando passa dela. O texto que não coube continua
  # numa caixa na página seguinte, com a formatação.
  def editor_box(label, text)
    new_page if space_left < MIN_BOX_SPACE
    draw_box_label(label)

    text = text.nil? ? '-' : text
    measured = text
    content = markup(text).gsub('</p>', '</p><br>')
    loop do
      text_height = @prawn_text.plain_height(measured, width: TEXT_WIDTH, size: TEXT_SIZE,
                                                       limit: space_left - EDITOR_BOX_EXTRA)
      box_height = text_height ? text_height + EDITOR_BOX_EXTRA : space_left
      remaining = draw_text_box(content, box_height: box_height - EDITOR_BOX_BOTTOM,
                                         text_height: box_height - EDITOR_BOX_BOTTOM - TEXT_TOP)
      break if remaining.empty?

      new_page
      content = editor_continuation(remaining)
      measured = tagged_text(remaining)
    end
  end

  def draw_box_label(label)
    @layout.add_text(x: TEXT_INSET, baseline: @cursor + LABEL_BASELINE, width: BOUNDS_WIDTH - TEXT_INSET,
                     lines: [label], size: LABEL_SIZE, style: :bold)
  end

  def draw_text_box(content, box_height:, text_height:)
    box = @prawn_text.formatted_box(content, width: TEXT_WIDTH, height: text_height, size: TEXT_SIZE)
    @layout.add_rect(x: 0, y: @cursor, width: BOUNDS_WIDTH, height: box_height)
    draw_fragments(box[:fragments], left: TEXT_INSET, top: @cursor + TEXT_TOP)
    @cursor += box_height
    box[:remaining]
  end

  def draw_fragments(fragments, left:, top:)
    fragments.each do |fragment|
      baseline = top + fragment[:baseline]
      text = @layout.add_text(x: left + fragment[:x], baseline: baseline, width: fragment[:width] + CELL_TOLERANCE,
                              lines: [fragment[:text]], size: fragment[:size], style: fragment[:style])
      text[:link] = fragment[:link] if fragment[:link]
      next unless fragment[:underline]

      @layout.add_rect(x: left + fragment[:x], y: baseline + PositionedLayout::PrawnText::UNDERLINE_OFFSET,
                       width: fragment[:width], height: 0, borders: 'T')
    end
  end

  # HTML do editor no que o parser do Prawn entende, sem imprimir tag nem entidade como texto.
  def markup(text)
    PositionedLayout::PrawnText.inline_markup(text)
  end

  # O texto que não coube continua na caixa da página seguinte como ficou: com a formatação e sem
  # espaço a mais entre os trechos.
  def list_continuation(remaining)
    remaining
  end

  def editor_continuation(remaining)
    remaining
  end

  # O texto que sobrou, como o Prawn o remonta para medir a caixa da página seguinte: cada trecho
  # com as tags de negrito, itálico e sublinhado de volta, separados por espaço.
  def tagged_text(fragments)
    fragments.map do |fragment|
      styles = fragment[:styles] || []
      text = fragment[:text]
      text = "<b>#{text}</b>" if styles.include?(:bold)
      text = "<i>#{text}</i>" if styles.include?(:italic)
      text = "<u>#{text}</u>" if styles.include?(:underline)
      text
    end.join(' ')
  end

  # --- textos --------------------------------------------------------------------------------

  def contents_text
    contents = @lesson_plan.contents_ordered.to_a
    contents.empty? ? '-' : contents.map(&:to_s).join("\n ")
  end

  def objectives_text
    objectives = @lesson_plan.objectives_ordered.to_a
    objectives.empty? ? '-' : objectives.map(&:to_s).join("\n ")
  end

  # A caixa dos objetivos sai em todo plano; a subclasse a desliga conforme a configuração.
  def objectives?
    true
  end

  def contents_label
    Translator.t("activerecord.attributes.#{record_type}_lesson_plan.contents")
  end

  def objectives_label
    Translator.t("activerecord.attributes.#{record_type}_lesson_plan.objectives")
  end

  # Rótulo customizável por rede, com o texto padrão quando a tradução está vazia. Com a mesma
  # chave repetida, vale a tradução mais antiga.
  def editor_label(key, default)
    editor_labels[editor_label_key(key)].presence || default
  end

  def editor_labels
    @editor_labels ||= Translation.where(group: 'lesson_plans', key: editor_label_keys)
                                  .order(id: :desc).pluck(:key, :translation).to_h
  end

  def editor_label_keys
    EDITOR_FIELDS.map { |_, key, _| editor_label_key(key) }
  end

  def editor_label_key(key)
    "navigation.#{key}_by_#{record_type}"
  end
end
