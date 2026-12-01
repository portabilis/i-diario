require 'rails_helper'

RSpec.describe SendsPlutoReport, type: :model do
  subject(:report_controller) do
    Class.new do
      include SendsPlutoReport

      attr_reader :flash, :sent

      def initialize
        @flash = ActionDispatch::Flash::FlashHash.new
      end

      def render_to_string(action:, layout:)
        "<html>#{action} #{layout}</html>"
      end

      def send_pdf(route_name, body)
        @sent = [route_name, body]
      end

      def t(key)
        I18n.t(key)
      end

      # O método do concern é privado; o teste o expõe para poder chamá-lo direto.
      public :send_pluto_report
    end.new
  end

  let(:error_context) { { classroom_id: '1' } }
  let(:service_response) { instance_double(RestClient::Response, body: '%PDF-1.4 fake') }

  before do
    allow(Honeybadger).to receive(:notify)
  end

  context 'when the report service answers' do
    before do
      allow(ReportGenerator).to receive(:call).and_return(service_response)
    end

    it 'sends the rendered report to the pluto driver and publishes the PDF' do
      result = report_controller.send_pluto_report('relatorio', layout: 'report_landscape',
                                                                error_context: error_context)

      expect(result).to eq(true)
      expect(ReportGenerator).to have_received(:call)
        .with('<html>report report_landscape</html>', driver: :pluto)
      expect(report_controller.sent).to eq(['relatorio', '%PDF-1.4 fake'])
      expect(Honeybadger).to_not have_received(:notify)
    end

    it 'renders the informed action and layout' do
      report_controller.send_pluto_report('relatorio', action: :content_record_report, layout: false,
                                                       error_context: error_context)

      expect(ReportGenerator).to have_received(:call)
        .with('<html>content_record_report false</html>', driver: :pluto)
    end
  end

  # Sem stub no service, a chamada passa pela assinatura real dele até a borda HTTP.
  context 'when the request reaches the report service' do
    before do
      allow(RestClient::Request).to receive(:execute).and_return(service_response)
    end

    it 'posts the rendered report as compressed JSON for the pluto driver and publishes the PDF' do
      payload = nil
      allow(RestClient::Request).to receive(:execute) do |request|
        payload = request[:payload]
        service_response
      end

      result = report_controller.send_pluto_report('relatorio', layout: 'report_landscape',
                                                                error_context: error_context)

      expect(result).to eq(true)
      expect(RestClient::Request).to have_received(:execute).with(
        hash_including(method: :post, headers: hash_including(content_type: :json, 'Content-Encoding' => 'gzip'))
      )
      expect(JSON.parse(ActiveSupport::Gzip.decompress(payload)))
        .to eq('html' => '<html>report report_landscape</html>', 'driver' => 'pluto')
      expect(report_controller.sent).to eq(['relatorio', '%PDF-1.4 fake'])
    end
  end

  context 'when the report service answers success with an error message instead of a PDF' do
    let(:service_response) do
      instance_double(RestClient::Response, body: 'Internal server error.', code: 200,
                                            headers: { content_type: 'text/plain' })
    end

    before do
      allow(ReportGenerator).to receive(:call).and_return(service_response)
    end

    it 'notifies with the response and the report context, warns the user and does not publish' do
      result = report_controller.send_pluto_report('relatorio', layout: 'report_landscape',
                                                                error_context: error_context)

      expect(result).to eq(false)
      expect(Honeybadger).to have_received(:notify).with(
        an_instance_of(SendsPlutoReport::InvalidReportResponse)
          .and(having_attributes(message: 'status 200, text/plain: Internal server error.')),
        context: error_context
      )
      expect(report_controller.flash.now[:alert]).to eq(I18n.t('errors.general.report_generation_failed'))
      expect(report_controller.sent).to be_nil
    end
  end

  [
    RestClient::Exceptions::OpenTimeout,
    RestClient::Exceptions::ReadTimeout,
    RestClient::InternalServerError,
    RestClient::Forbidden,
    Errno::ECONNREFUSED,
    SocketError
  ].each do |error|
    context "when the report service raises #{error}" do
      before do
        allow(ReportGenerator).to receive(:call).and_raise(error)
      end

      it 'notifies with the report context, warns the user and does not publish' do
        result = report_controller.send_pluto_report('relatorio', layout: 'report_landscape',
                                                                  error_context: error_context)

        expect(result).to eq(false)
        expect(Honeybadger).to have_received(:notify).with(kind_of(error), context: error_context)
        expect(report_controller.flash.now[:alert]).to eq(I18n.t('errors.general.report_generation_failed'))
        expect(report_controller.sent).to be_nil
      end
    end
  end
end
