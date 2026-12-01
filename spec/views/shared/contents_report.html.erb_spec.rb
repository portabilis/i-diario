require 'rails_helper'

# Renderiza a view a partir do hash no formato entregue pela PositionedReportData, sem banco.
RSpec.describe 'shared/contents_report', type: :view do
  let(:text) do
    { x: 10, y: 20, width: 100, size: 10, align: :left, line_height: 11.56, bold: false, italic: false,
      lines: [[['Leitura', nil, nil]]] }
  end
  let(:texts) do
    [
      text,
      text.merge(italic: true, lines: [[['itálico', nil, nil]]]),
      text.merge(bold: true, italic: true, link: 'https://exemplo.com.br/?a=1&b=2', lines: [[['o vídeo', nil, nil]]])
    ]
  end

  before do
    assign(:report_data, pages: [{ rects: [], lines: [], images: [], texts: texts }], logo_src: nil)
    render template: 'shared/contents_report'
  end

  it 'marks the italic text with its class' do
    expect(rendered).to match(%r{<div class="text\s+italic" style="[^"]*">itálico</div>})
  end

  it 'prints the text with a link inside the link, keeping the bold and the italic of the text' do
    expect(rendered).to match(
      %r{<div class="text bold italic" style="[^"]*"><a href="https://exemplo.com.br/\?a=1&amp;b=2">o vídeo</a></div>}
    )
  end

  it 'prints the text without a link and without italic as plain text' do
    expect(rendered).to match(%r{<div class="text\s*" style="[^"]*">Leitura</div>})
    expect(rendered.scan('<a ').size).to eq(1)
  end
end
