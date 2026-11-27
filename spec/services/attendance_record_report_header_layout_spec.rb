# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AttendanceRecordReportHeaderLayout, type: :service do
  def layout(entity_texts: ['Prefeitura Municipal', 'Secretaria Municipal de Educação', 'Escola Municipal'],
             classroom: '6º Ano D', teacher: 'MARIA DA SILVA')
    described_class.new(entity_texts: entity_texts, classroom: classroom, teacher: teacher)
  end

  it 'keeps the base widths when the classroom and the teacher names fit' do
    result = layout

    expect(result.entity_width).to eq(343.55)
    expect(result.classroom_width).to eq(100.0)
    expect(result.teacher_width).to eq(200.0)
    expect(result.discipline_width).to eq(200.0)
  end

  it 'grows the teacher column by what the name needs and takes it from the entity column' do
    result = layout(teacher: 'ALESSANDRA MENEZES BASTOS DE ALBUQUERQUE DA SILVA')

    expect(result.teacher_width).to be > 200
    expect(result.teacher_width).to be < 320
    expect(result.entity_width + result.teacher_width).to be_within(0.01).of(543.55)
  end

  it 'grows the classroom columns and the discipline cell that spans them' do
    result = layout(classroom: 'AEE 4º feira - VESP - 1º turma')

    expect(result.classroom_width).to be > 100
    expect(result.discipline_width).to eq(result.classroom_width + 100)
    expect(result.entity_width + result.classroom_width).to be_within(0.01).of(443.55)
  end

  it 'never shrinks the entity column below its widest word' do
    result = layout(entity_texts: ['Prefeitura', 'Secretaria', 'Escola'], teacher: 'NOME ' * 40, classroom: 'TURMA ' * 20)
    widest_word = ReportTextLineCounter.new(width: 400, size: 12).text_width('Secretaria')

    expect(result.entity_width).to be_within(2).of(widest_word + 1)
    expect(result.entity_width + result.classroom_width + result.teacher_width).to be_within(0.02).of(643.55)
  end
end
