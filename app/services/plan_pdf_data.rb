# Base das impressões de plano (planos de aula e planos de ensino), já paginadas e posicionadas para
# a view só desenhar. O que elas têm em comum, além do cabeçalho e da identificação da
# PositionedReportData: a faixa de título das tabelas, as caixas de texto dos campos do editor, que
# continuam na página seguinte quando não cabem, e os rótulos customizáveis por rede. As caixas medem
# o texto com o próprio Prawn (PositionedLayout::PrawnText), para quebrar e paginar como o relatório
# impresso.
#
# A subclasse informa o título, a unidade do cabeçalho, os blocos da identificação, a montagem
# (`build_pages`), os campos do editor (`editor_fields`) e o registro que os guarda (`editor_record`),
# o grupo das traduções dos rótulos (`translation_group`) e o tipo do plano nas chaves de tradução
# (`record_type`).
class PlanPdfData < PositionedReportData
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
  # Com o cabeçalho só na primeira página, o conteúdo termina GAP acima da margem inferior; com o
  # cabeçalho em todas, 10pt acima.
  HEADER_ON_FIRST_PAGE_FOOTER_SPACE = GAP
  # A caixa de texto do Prawn é 1pt mais larga que a área útil.
  CELL_TOLERANCE = 1

  def initialize(entity_configuration:)
    super(entity_configuration: entity_configuration)
    @prawn_text = PositionedLayout::PrawnText.new
  end

  private

  # --- definidos pela subclasse ----------------------------------------------------------------

  # Campos do editor com rótulo customizável: [atributo, chave da tradução, rótulo padrão].
  def editor_fields
    raise NotImplementedError
  end

  # Registro que guarda os campos do editor.
  def editor_record
    raise NotImplementedError
  end

  # Grupo das traduções dos rótulos customizáveis (`lesson_plans` ou `teaching_plans`).
  def translation_group
    raise NotImplementedError
  end

  # Tipo do plano nas chaves de tradução: `discipline` ou `knowledge_area`.
  def record_type
    raise NotImplementedError
  end

  # --- documento ---------------------------------------------------------------------------

  def flow_bottom
    BOUNDS_HEIGHT - (@header_on_all_pages ? FOOTER_SPACE : HEADER_ON_FIRST_PAGE_FOOTER_SPACE)
  end

  # Faixa de título de uma tabela, que começa na página seguinte quando não cabe.
  def title_table(table_title)
    title_row = full_width_title(table_title)
    start_table(title_row[:height])
    draw_row(title_row)
    @cursor += title_row[:height]
  end

  # --- caixas de texto -----------------------------------------------------------------------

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
      break unless printable?(remaining)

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

  # A sobra só com espaço e quebra de linha, do texto que termina em linha em branco, não abre uma
  # folha com a caixa vazia.
  def printable?(remaining)
    remaining.any? { |fragment| fragment[:text].strip.present? }
  end

  # O texto que não coube continua na caixa da página seguinte como ficou: com a formatação e sem
  # espaço a mais entre os trechos.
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

  def editor_boxes
    editor_fields.each { |field, key, default| editor_box(editor_label(key, default), editor_record.send(field)) }
  end

  # Rótulo customizável por rede, com o texto padrão quando a tradução está vazia. Com a mesma
  # chave repetida, vale a tradução mais antiga.
  def editor_label(key, default)
    editor_labels[editor_label_key(key)].presence || default
  end

  def editor_labels
    @editor_labels ||= Translation.where(group: translation_group, key: editor_label_keys)
                                  .order(id: :desc).pluck(:key, :translation).to_h
  end

  def editor_label_keys
    editor_fields.map { |_, key, _| editor_label_key(key) }
  end

  def editor_label_key(key)
    "navigation.#{key}_by_#{record_type}"
  end
end
