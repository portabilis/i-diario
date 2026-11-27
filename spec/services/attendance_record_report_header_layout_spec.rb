# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AttendanceRecordReportHeaderLayout, type: :service do
  def layout(entity_texts: ['Prefeitura Municipal', 'Secretaria Municipal de Educação', 'Escola Municipal'],
             classroom: '6º Ano D', teacher: 'MARIA DA SILVA', discipline: 'Arte')
    described_class.new(entity_texts: entity_texts, classroom: classroom, year: '2026',
                        period: 'De 02/03/2026 a 31/03/2026', discipline: discipline, teacher: teacher)
  end

  it 'fills the page with six columns: logo and short teacher at fixed widths, discipline over classroom and year' do
    result = layout

    expect(result.column_widths.size).to eq(6)
    expect(result.column_widths.values_at(0, 5)).to eq([70.0, 200.0])
    expect(result.column_widths.sum).to be_within(0.05).of(described_class::PAGE_WIDTH)
    expect(result.discipline_width).to be_within(0.02).of(result.classroom_width + result.column_widths[4])
  end

  it 'grows the teacher column only as far as the Prawn table did, taking the width from the other columns' do
    short = layout
    long = layout(teacher: 'ALESSANDRA MENEZES BASTOS DA SILVA ' * 3)

    expect(long.teacher_width).to be > short.teacher_width
    expect(long.entity_width).to be < short.entity_width
    expect(long.column_widths.sum).to be_within(0.05).of(described_class::PAGE_WIDTH)
  end

  it 'measures characters outside the Windows-1252 table without failing' do
    expect { layout(teacher: 'Maria 😀 da Silva').column_widths }.not_to raise_error
  end
end
