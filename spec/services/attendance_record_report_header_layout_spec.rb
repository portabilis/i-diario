# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AttendanceRecordReportHeaderLayout, type: :service do
  it 'shrinks the entity column to the widest text and gives the rest to the teacher column' do
    layout = described_class.new(['Prefeitura Municipal', 'Secretaria Municipal de Educação', 'Escola Municipal'])

    expect(layout.entity_width).to be_between(150, 343.55).exclusive
    expect(layout.entity_width + layout.teacher_width).to be_within(0.01).of(543.55)
  end

  it 'keeps the entity column at its maximum width when a text is wider than it' do
    layout = described_class.new(['Prefeitura', 'Secretaria', 'ESCOLA MUNICIPAL DE ENSINO FUNDAMENTAL PROFESSORA ANA MARIA DOS SANTOS PEREIRA'])

    expect(layout.entity_width).to eq(343.55)
    expect(layout.teacher_width).to eq(200.0)
  end

  it 'does not shrink the entity column below the minimum width' do
    expect(described_class.new(['A', '', nil]).entity_width).to eq(150.0)
  end
end
