# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ReportGenerator, type: :service do
  let(:report_url) { Rails.application.secrets.report_html_url }
  let(:secret_key) { Rails.application.secrets.report_html_secret_key }
  let(:executed_requests) { [] }
  let(:html) { '<html><body>Relatório</body></html>' }

  before do
    allow(RestClient::Request).to receive(:execute) do |args|
      executed_requests << args
      double(body: '%PDF-fake')
    end
  end

  def sent_params
    JSON.parse(ActiveSupport::Gzip.decompress(executed_requests.first[:payload]))
  end

  describe '.call' do
    it 'sends one request with the timeouts' do
      described_class.call(html)

      expect(executed_requests.size).to eq(1)
      expect(executed_requests.first).to include(
        method: :post,
        url: report_url,
        open_timeout: described_class::OPEN_TIMEOUT,
        read_timeout: described_class::READ_TIMEOUT
      )
    end

    # O serviço devolve 400 se o header vier sem o corpo comprimido, ou o inverso: os dois
    # andam sempre juntos.
    it 'sends the gzip encoding headers alongside the compressed body' do
      described_class.call(html)

      expect(executed_requests.first[:headers]).to eq(
        content_type: :json,
        'Content-Encoding' => 'gzip',
        Authorization: "Bearer #{secret_key}"
      )
      expect(sent_params).to eq('html' => html, 'driver' => 'chrome')
    end

    it 'forwards the requested driver' do
      described_class.call(html, driver: :pluto)

      expect(sent_params).to eq('html' => html, 'driver' => 'pluto')
    end

    it 'compresses a small report as well' do
      described_class.call(html)

      expect(executed_requests.first[:payload].bytes.first(2)).to eq([0x1f, 0x8b])
    end

    it 'sends a body much smaller than the repetitive report markup' do
      large_html = "<html><body>#{'<div class="cell" style="left:10pt;top:20pt;">x</div>' * 20_000}</body></html>"

      described_class.call(large_html, driver: :pluto)

      expect(executed_requests.first[:payload].bytesize).to be < large_html.bytesize / 10
      expect(sent_params).to eq('html' => large_html, 'driver' => 'pluto')
    end
  end
end
