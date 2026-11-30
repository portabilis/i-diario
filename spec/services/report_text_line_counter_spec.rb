require 'rails_helper'

RSpec.describe ReportTextLineCounter, type: :service do
  it 'counts a text that fits the width as one line' do
    expect(described_class.new(width: 100).lines_count('Prova')).to eq(1)
  end

  it 'breaks the text at the spaces when it does not fit the width' do
    # "Nome de registro: CAROLINA FONSECA DE ANDRADE" mede 202,26pt na Helvetica 8pt
    text = 'Nome de registro: CAROLINA FONSECA DE ANDRADE'

    expect(described_class.new(width: 202.3).lines_count(text)).to eq(1)
    expect(described_class.new(width: 202.2).lines_count(text)).to eq(2)
  end

  it 'measures the bold font wider than the regular one' do
    text = 'Nome de registro: CAROLINA FONSECA DE ANDRADE'

    expect(described_class.new(width: 202.3, bold: true).lines_count(text)).to eq(2)
  end

  it 'measures the text in the given font size' do
    # "ESCOLA MUNICIPAL DE ENSINO FUNDAMENTAL" mede 280,04pt na Helvetica 12pt
    text = 'ESCOLA MUNICIPAL DE ENSINO FUNDAMENTAL'

    expect(described_class.new(width: 280.1, size: 12).lines_count(text)).to eq(1)
    expect(described_class.new(width: 280.0, size: 12).lines_count(text)).to eq(2)
  end

  it 'breaks after a hyphen between letters, as the PDF engine does' do
    expect(described_class.new(width: 40, bold: true).lines_count('auto-avaliação')).to eq(2)
  end

  it 'breaks a word longer than the width between letters' do
    expect(described_class.new(width: 51.8).lines_count('a' * 20)).to eq(2)
  end

  it 'counts a blank text as one line' do
    expect(described_class.new(width: 51.8).lines_count(nil)).to eq(1)
  end
end
