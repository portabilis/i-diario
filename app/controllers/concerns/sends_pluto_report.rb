# Gera o PDF de um relatório no motor pluto do serviço externo de geração e o publica numa URL
# própria. Em falha do serviço (timeout, erro HTTP ou conexão recusada) o erro vai para o
# Honeybadger com o contexto do relatório e o usuário recebe um aviso; quem chama decide como
# voltar ao formulário.
module SendsPlutoReport
  extend ActiveSupport::Concern

  # O serviço pode responder 200 com uma mensagem de erro em texto no corpo: publicar esse corpo
  # entregaria ao usuário um arquivo que não abre.
  class InvalidReportResponse < StandardError; end

  REPORT_SERVICE_ERRORS = [
    RestClient::Exception,
    RestClient::Exceptions::Timeout,
    Errno::ECONNREFUSED,
    SocketError,
    InvalidReportResponse
  ].freeze

  PDF_SIGNATURE = '%PDF'.freeze

  private

  # Devolve true quando o PDF foi enviado e false quando o serviço falhou.
  #
  # O corpo vai em JSON mesmo abaixo do limiar de compressão: a borda do serviço recusa com 403
  # alguns corpos form-encoded de relatórios extensos. O PDF é publicado em uma URL própria em vez
  # de devolvido no corpo do POST: ao salvar um PDF exibido na aba, o navegador refaz a requisição
  # da mesma URL como GET, o que devolveria o formulário em HTML no lugar do arquivo.
  def send_pluto_report(route_name, layout:, error_context:, action: :report)
    response = ReportGenerator.call(render_to_string(action: action, layout: layout), driver: :pluto, as: :json)
    ensure_pdf_response!(response)
    send_pdf(route_name, response.body)
    true
  rescue *REPORT_SERVICE_ERRORS => e
    Honeybadger.notify(e, context: error_context)
    flash.now[:alert] = t('errors.general.report_generation_failed')
    false
  end

  def ensure_pdf_response!(response)
    return if response.body.start_with?(PDF_SIGNATURE)

    raise InvalidReportResponse,
          "status #{response.code}, #{response.headers[:content_type]}: #{response.body.truncate(100)}"
  end
end
