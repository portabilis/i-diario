require 'rails_helper'

RSpec.describe DisciplineContentRecordReportHelper, type: :helper do
  describe '#content_record_report_line' do
    it 'prints a chunk without spacing as plain text' do
      expect(helper.content_record_report_line([['Leitura e escrita', nil, nil]])).to eq('Leitura e escrita')
    end

    it 'wraps the chunks with word or letter spacing in a styled span' do
      line = helper.content_record_report_line(
        [['Roda', nil, nil], [' ', 0.12, nil], ['AVA', nil, -0.4], [' ', 0.3, 0.05]]
      )

      expect(line).to eq(
        'Roda<span style="word-spacing:0.12pt"> </span><span style="letter-spacing:-0.4pt">AVA</span>' \
        '<span style="word-spacing:0.3pt;letter-spacing:0.05pt"> </span>'
      )
    end

    it 'escapes the record text' do
      expect(helper.content_record_report_line([['<b>a & b</b>', 0.1, nil]]))
        .to eq('<span style="word-spacing:0.1pt">&lt;b&gt;a &amp; b&lt;/b&gt;</span>')
    end
  end
end
