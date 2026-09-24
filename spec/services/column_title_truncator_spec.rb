require 'rails_helper'

RSpec.describe ColumnTitleTruncator, type: :service do
  subject(:truncator) { described_class.new(width: 51.8, max_lines: 8) }

  let(:long_title) do
    'Coleta Seletiva: Atividade de Raciocínio Computacional - Organizar informações, seguir ' \
      'sequências de ações e resolver problemas de forma lógica.'
  end

  it 'keeps a title that fits in the maximum lines' do
    expect(truncator.truncate('Prova bimestral')).to eq('Prova bimestral')
  end

  it 'collapses line breaks and repeated spaces, as the HTML does' do
    expect(truncator.truncate("Prova\n  bimestral ")).to eq('Prova bimestral')
  end

  it 'cuts a longer title at the last line that fits and ends it with an ellipsis' do
    # Na coluna o título quebra em: Coleta / Seletiva: / Atividade de / Raciocínio / Computacion /
    # al - Organizar / informações, / seguir sequências... A oitava linha recebe as reticências.
    expect(truncator.truncate(long_title)).to eq(
      'Coleta Seletiva: Atividade de Raciocínio Computacional - Organizar informações, seguir seq…'
    )
  end

  it 'keeps the full title when it fits exactly in the maximum lines' do
    fourteen_lines = described_class.new(width: 51.8, max_lines: 14)

    expect(fourteen_lines.truncate(long_title)).to eq(long_title)
  end

  it 'breaks a line after a hyphen between letters, as the PDF engine does' do
    # Na coluna o título quebra em: inter-relação / Atividade / ensino- / aprendizage /
    # m e leitura- / escrita e 1º/2º / leitura- / escrita ens…
    title = 'inter-relação Atividade ensino-aprendizagem e leitura-escrita e 1º/2º leitura-escrita ' \
            'ensino-aprendizagem semi-presencial'

    expect(truncator.truncate(title)).to eq(
      'inter-relação Atividade ensino-aprendizagem e leitura-escrita e 1º/2º leitura-escrita ens…'
    )
  end

  it 'keeps a hyphenated title that fits once broken after its hyphens' do
    # com auto- / avaliação / trabalho/pes / quisa sócio- / emocional / leitura- / escrita texto
    title = 'com auto-avaliação trabalho/pesquisa sócio-emocional leitura-escrita texto'

    expect(truncator.truncate(title)).to eq(title)
  end

  it 'measures accented letters with the width of the base letter' do
    single_line = described_class.new(width: 51.8, max_lines: 1)

    expect(single_line.truncate('informações,')).to eq('informações,')
  end

  it 'cuts a single word longer than all the lines between letters' do
    one_line = described_class.new(width: 51.8, max_lines: 1)

    expect(one_line.truncate('a' * 100)).to match(/\Aa+…\z/)
  end

  it 'returns an empty string for a blank title' do
    expect(truncator.truncate(nil)).to eq('')
  end
end
