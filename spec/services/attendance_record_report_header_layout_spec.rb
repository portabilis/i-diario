# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AttendanceRecordReportHeaderLayout, type: :service do
  def layout(entity_texts: ['Prefeitura Municipal', 'Secretaria Municipal de Educação', 'Escola Municipal'],
             classroom: '6º Ano D', teacher: 'MARIA DA SILVA', discipline: 'Arte')
    described_class.new(entity_texts: entity_texts, classroom: classroom, year: '2026',
                        period: 'De 02/03/2026 a 31/03/2026', discipline: discipline, teacher: teacher)
  end

  it 'fills the page width with the six columns' do
    expect(layout.column_widths.size).to eq(6)
    expect(layout.column_widths.sum).to be_within(0.05).of(described_class::PAGE_WIDTH)
  end

  it 'keeps the logo column at its fixed width and the teacher column at its minimum for short names' do
    widths = layout(entity_texts: ['Prefeitura Municipal de Vila Nova do Sul', 'Secretaria Municipal de Educação',
                                   'Escola Municipal Helena Prado']).column_widths

    expect(widths.first).to eq(70.0)
    expect(widths.last).to be >= 200.0
  end

  it 'grows the teacher column only as far as the Prawn table did, taking the width from the other columns' do
    short = layout
    long = layout(teacher: 'ALESSANDRA MENEZES BASTOS DA SILVA ' * 3)

    expect(long.teacher_width).to be > short.teacher_width
    expect(long.teacher_width).to be < long.column_widths.sum / 2
    expect(long.entity_width).to be < short.entity_width
    expect(long.column_widths.sum).to be_within(0.05).of(described_class::PAGE_WIDTH)
  end

  it 'spans the discipline over the classroom columns and the year column' do
    result = layout

    expect(result.discipline_width).to be_within(0.02).of(result.classroom_width + result.column_widths[4])
  end

  it 'measures characters outside the Windows-1252 table without failing' do
    expect { layout(teacher: 'Maria 😀 da Silva').column_widths }.not_to raise_error
  end
end
