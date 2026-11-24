# Base das impressões do plano de aula (por disciplina e por áreas de conhecimento). O documento
# impresso tem a identificação, a tabela do plano (com a célula própria de cada impressão), as caixas
# de texto dos conteúdos e dos objetivos, as dos campos do editor (atividades, recursos, avaliação,
# referências e adaptação curricular) e as informações adicionais (parecer).
#
# A subclasse informa o título, os blocos da identificação, o tipo do plano (`record_type`, que
# escolhe as traduções dos rótulos) e a célula da tabela do plano (`plan_cell`), e pode desligar a
# caixa dos objetivos (`objectives?`).
class LessonPlanPdfData < PlanPdfData
  # A caixa dos conteúdos e dos objetivos ganha 30pt além do texto na primeira página e 15pt nas
  # seguintes, e para 15pt antes do fim da área.
  LIST_BOX_EXTRA = 30
  LIST_BOX_CONTINUATION_EXTRA = 15
  LIST_BOX_BOTTOM = 15

  # Célula de texto do prawn-table: a caixa de texto é 1pt mais larga e mais alta que a área útil,
  # e o texto desce metade da entrelinha e do descendente da fonte regular no corpo padrão.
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
  end

  private

  # --- definidos pela subclasse ----------------------------------------------------------------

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

  def editor_fields
    EDITOR_FIELDS
  end

  def editor_record
    @lesson_plan
  end

  def translation_group
    'lesson_plans'
  end

  def build_pages
    new_page(first: true)
    identification
    @cursor += GAP

    class_plan_table
    list_box(contents_label, contents_text)
    list_box(objectives_label, objectives_text) if objectives?
    editor_boxes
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
  # do editor abaixo dele.
  def rich_table(table_title, cell)
    title_table(table_title)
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

  # A continuação da lista, como a do editor: com a formatação e sem espaço a mais entre os trechos.
  def list_continuation(remaining)
    remaining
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
end
