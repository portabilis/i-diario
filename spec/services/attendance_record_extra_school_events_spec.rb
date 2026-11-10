require 'rails_helper'

RSpec.describe AttendanceRecordExtraSchoolEvents, type: :service do
  let(:school_calendar) { build(:school_calendar) }

  def extra_school_event(description:, start_date: Date.new(2017, 2, 10), end_date: nil, **attributes)
    build(
      :school_calendar_event,
      { description: description, start_date: start_date, end_date: end_date || start_date,
        event_type: EventTypes::EXTRA_SCHOOL, show_in_frequency_record: true }.merge(attributes)
    )
  end

  def notes_for(*events)
    allow(school_calendar).to receive(:events).and_return(events)

    described_class.new(school_calendar: school_calendar, start_at: '01/02/2017', end_at: '28/02/2017')
  end

  # Observações com nomes de mesmo tamanho: "Atividade 00: 10/02/2017", separadas por vírgula
  def notes_with(count)
    notes_for(*Array.new(count) { |index| extra_school_event(description: format('Atividade %02d', index)) })
  end

  describe '#text' do
    it 'lists the extra school events marked for the record that fall in the period' do
      notes = notes_for(
        extra_school_event(description: 'Passeio'),
        extra_school_event(description: 'Feira', start_date: Date.new(2017, 2, 20), end_date: Date.new(2017, 2, 21)),
        extra_school_event(description: 'Fora do período', start_date: Date.new(2017, 3, 10)),
        extra_school_event(description: 'Não marcado', show_in_frequency_record: false),
        extra_school_event(description: 'Outro tipo', event_type: EventTypes::NO_SCHOOL)
      )

      expect(notes.text).to eq('Passeio: 10/02/2017, Feira: 20/02/2017 à 21/02/2017')
    end

    it 'has no text without events' do
      notes = notes_for

      expect(notes.text).to eq(nil)
      expect(notes.band_and_page_texts).to eq([nil, nil])
    end
  end

  describe '#band_and_page_texts' do
    it 'keeps a text that fits in the two lines of the band' do
      notes = notes_with(3)

      expect(notes.band_and_page_texts).to eq([notes.text, nil])
    end

    it 'continues on the own page what does not fit in the two lines of the band' do
      notes = notes_with(18)
      band, own_page = notes.band_and_page_texts

      expect(notes.text.size).to eq(466)
      expect(own_page).to_not eq(nil)
      expect("#{band} #{own_page}").to eq(notes.text)
    end

    it 'keeps in the band only what fits in two lines of the page width' do
      band, = notes_with(18).band_and_page_texts
      line_counter = ReportTextLineCounter.new(width: AttendanceRecordReportPaginator::PAGE_WIDTH)

      expect(line_counter.lines_count(band)).to eq(2)
    end

    it "sends a text longer than #{described_class::OWN_PAGE_TEXT_LENGTH} characters entirely to the own page" do
      notes = notes_with(19)

      expect(notes.text.size).to eq(492)
      expect(notes.band_and_page_texts).to eq([nil, notes.text])
    end
  end
end
