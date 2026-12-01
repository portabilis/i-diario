require 'rails_helper'

RSpec.describe ContentsReportData, type: :service do
  # Subclasse mínima: identificação em duas colunas sem colspan e uma linha da tabela por item do
  # registro, o que a base de disciplina não faz.
  let(:columns_spec) { [{ label: 'Data' }, { label: 'Item' }] }

  let(:report_class) do
    columns = columns_spec

    Class.new(described_class) do
      define_method(:general_columns_spec) { columns }

      private

      def title
        'Relatório de teste'
      end

      def preload_records(relation)
        relation
      end

      def record_classroom(record)
        record.classroom
      end

      def identification_blocks
        classroom = record_classroom(@first_record)

        [
          [{ label: 'Unidade', value: classroom.unity.name, width: 240 },
           { label: 'Turma', value: classroom.description }],
          [{ label: 'Professor', value: @teacher.name }, { label: 'Período', value: period_text }]
        ]
      end

      def general_text_rows(record)
        record.items.map { |item| [record.date, item] }
      end
    end
  end

  let(:item_class) { Struct.new(:date, :items, :classroom) }
  let(:unity) { Unity.new(name: 'Escola Municipal Exemplo') }
  let(:classroom) { Classroom.new(description: '9º ano A', unity: unity) }
  let(:records) { [item_class.new('01/02/2017', %w[Leitura Escrita], classroom)] }

  subject(:report) do
    report_class.call(
      entity_configuration: EntityConfiguration.new(entity_name: 'Prefeitura Exemplo', organ_name: 'Secretaria'),
      date_start: '01/02/2017',
      date_end: '28/02/2017',
      records: records,
      teacher: Teacher.new(name: 'Professora Exemplo')
    )
  end

  before do
    allow(GeneralConfiguration).to receive(:current).and_return(
      GeneralConfiguration.new(display_header_on_all_reports_pages: false)
    )
  end

  def texts
    report[:pages].first[:texts]
  end

  def plain(text)
    text[:lines].map { |chunks| chunks.map(&:first).join }.join("\n")
  end

  def text_named(label)
    texts.find { |text| plain(text) == label }
  end

  describe 'identification blocks' do
    # Larguras que o prawn-table dá às duas colunas: a unidade fixa 240pt na célula do valor.
    def prawn_column_widths
      document = Prawn::Document.new(page_size: 'A4', margin: described_class::MARGIN)
      header = ->(text) { document.make_cell(content: text, size: 8, font_style: :bold, padding: [2, 2, 4, 4]) }
      value = lambda do |text, options = {}|
        document.make_cell({ content: text, size: 10, padding: [0, 2, 4, 4] }.merge(options))
      end

      document.make_table(
        [[header.call('Unidade'), header.call('Turma')],
         [value.call('Escola Municipal Exemplo', width: 240), value.call('9º ano A')],
         [header.call('Professor'), header.call('Período')],
         [value.call('Professora Exemplo'), value.call('01/02/2017 a 28/02/2017')]],
        width: document.bounds.width
      ).column_widths
    end

    it 'prints the cells of a block side by side, with the column widths of the prawn table' do
      widths = prawn_column_widths
      left = described_class::MARGIN + 4

      expect(text_named('Unidade')[:x]).to be_within(0.001).of(left)
      expect(text_named('Turma')[:x]).to be_within(0.001).of(left + widths[0])
      expect(text_named('Período')[:x]).to be_within(0.001).of(left + widths[0])
      expect(text_named('Turma')[:y]).to eq(text_named('Unidade')[:y])
    end

    it 'prints each value under its label' do
      expect(texts.map { |text| plain(text) }).to include(
        'Escola Municipal Exemplo', '9º ano A', 'Professora Exemplo', '01/02/2017 a 28/02/2017'
      )
    end

    context 'when the texts of the cells do not fit the width' do
      let(:areas) { (['Linguagens e suas tecnologias'] * 12).join(', ') }

      let(:report_class) do
        long_text = areas

        Class.new(super()) do
          define_method(:identification_blocks) do
            [
              [{ label: 'Unidade', value: 'Escola Municipal Exemplo', colspan: 4 }],
              [{ label: 'Áreas de conhecimento', value: long_text, colspan: 2 },
               { label: 'Turma', value: '9º ano A', colspan: 2 }],
              [{ label: 'Professor', value: 'Professora Exemplo', colspan: 2 },
               { label: 'Data inicial', value: '01/02/2017' }, { label: 'Data final', value: '28/02/2017' }]
            ]
          end
        end
      end

      # Tabela do relatório impresso, que tem a faixa "Identificação" na mesma tabela, na linha 0.
      def prawn_table
        document = Prawn::Document.new(page_size: 'A4', margin: described_class::MARGIN)
        header = lambda do |text, colspan = 1|
          document.make_cell(content: text, size: 8, font_style: :bold, padding: [2, 2, 4, 4], colspan: colspan)
        end
        value = lambda do |text, colspan = 1|
          document.make_cell(content: text, size: 10, padding: [0, 2, 4, 4], colspan: colspan)
        end
        title = document.make_cell(content: 'Identificação', size: 12, font_style: :bold, height: 20,
                                   padding: [2, 2, 4, 4], colspan: 4)

        document.make_table(
          [[title],
           [header.call('Unidade', 4)], [value.call('Escola Municipal Exemplo', 4)],
           [header.call('Áreas de conhecimento', 2), header.call('Turma', 2)],
           [value.call(areas, 2), value.call('9º ano A', 2)],
           [header.call('Professor', 2), header.call('Data inicial'), header.call('Data final')],
           [value.call('Professora Exemplo', 2), value.call('01/02/2017'), value.call('28/02/2017')]],
          width: document.bounds.width
        )
      end

      it 'keeps the columns within the width of the table, as in the printed report' do
        widths = prawn_table.column_widths

        expect(widths.sum).to be_within(0.001).of(described_class::BOUNDS_WIDTH)
        expect(text_named('Data final')[:x]).to be_within(0.001).of(described_class::MARGIN + 4 + widths.first(3).sum)
      end

      it 'gives each row of the blocks the height of the printed report, without the band' do
        heights = prawn_table.row_heights.drop(1)

        expect(text_named('Áreas de conhecimento')[:y] - text_named('Unidade')[:y])
          .to be_within(0.001).of(heights[0] + heights[1])
        expect(text_named('Professor')[:y] - text_named('Áreas de conhecimento')[:y])
          .to be_within(0.001).of(heights[2] + heights[3])
      end
    end
  end

  describe 'a width fixed only on the body cells' do
    let(:columns_spec) { [{ label: 'Data', body_width: 80 }, { label: 'Item' }] }

    # O prawn-table toma a largura das células das linhas como a mínima da coluna e a alarga com
    # a sobra quando o cabeçalho não a fixa.
    def prawn_column_widths
      document = Prawn::Document.new(page_size: 'A4', margin: described_class::MARGIN)
      head = [document.make_cell(content: 'Data', size: 8, font_style: :bold, padding: [2, 2, 4, 4]),
              document.make_cell(content: 'Item', size: 8, font_style: :bold, padding: [2, 2, 4, 4])]
      body = %w[Leitura Escrita].map do |item|
        [document.make_cell(content: '01/02/2017', size: 10, width: 80), document.make_cell(content: item, size: 10)]
      end

      document.make_table([head] + body, width: document.bounds.width).column_widths
    end

    it 'widens the column as the prawn table does' do
      widths = prawn_column_widths

      expect(widths.first).to be > 80
      expect(text_named('Item')[:x]).to be_within(0.001).of(described_class::MARGIN + 4 + widths.first)
    end
  end

  describe 'a nil text in a row' do
    let(:records) { [item_class.new(nil, %w[Leitura], classroom)] }

    it 'prints the row with the cell blank' do
      expect(texts.map { |text| plain(text) }).to include('Leitura')
    end
  end

  describe 'rows per record' do
    let(:records) do
      [
        item_class.new('01/02/2017', %w[Leitura Escrita], classroom),
        item_class.new('08/02/2017', %w[Gramática], classroom)
      ]
    end

    it 'prints one table row per line the record asks for, repeating the other columns' do
      printed = texts.map { |text| plain(text) }

      expect(printed.count('01/02/2017')).to eq(2)
      expect(printed.count('08/02/2017')).to eq(1)
      expect(printed).to include('Leitura', 'Escrita', 'Gramática')
    end

    it 'paginates the rows as one table, with the header of the columns once on the page' do
      expect(texts.count { |text| plain(text) == 'Item' }).to eq(1)
    end
  end

  describe 'the default of the rows per record' do
    let(:report_class) do
      Class.new(described_class) do
        private

        def title
          'Relatório de teste'
        end

        def preload_records(relation)
          relation
        end

        def record_classroom(record)
          record.classroom
        end

        def identification_blocks
          [[{ label: 'Unidade', value: 'Escola' }]]
        end

        def general_columns_spec
          [{ label: 'Data' }, { label: 'Item' }]
        end

        def general_texts(record)
          [record.date, record.items.join(', ')]
        end
      end
    end

    it 'prints one row per record with the texts of the record' do
      expect(texts.map { |text| plain(text) }).to include('Leitura, Escrita')
    end
  end
end
