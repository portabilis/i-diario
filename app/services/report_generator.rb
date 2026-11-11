# frozen_string_literal: true

class ReportGenerator
  # Timeouts para o serviço externo de geração (HTML -> PDF). Sem eles, um serviço
  # lento penduraria o worker HTTP indefinidamente e poderia esgotar o pool.
  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 30

  def self.call(html, driver: :chrome)
    RestClient::Request.execute(
      method: :post,
      url: Rails.application.secrets.report_html_url,
      payload: compressed_body(html: html, driver: driver),
      headers: request_headers,
      open_timeout: OPEN_TIMEOUT,
      read_timeout: READ_TIMEOUT
    )
  end

  private_class_method def self.request_headers
    {
      content_type: :json,
      'Content-Encoding' => 'gzip',
      Authorization: "Bearer #{Rails.application.secrets.report_html_secret_key}"
    }
  end

  # O corpo vai sempre em JSON comprimido. O HTML de relatório repete marcação e estilo
  # e encolhe cerca de dez vezes: o envio deixa de pesar no tempo de emissão, e corpo
  # grande não estoura os limites de transporte do serviço (413/502). O serviço só
  # descomprime corpo JSON, e o header Content-Encoding sem o corpo comprimido (ou o
  # inverso) devolve 400: os dois andam sempre juntos.
  private_class_method def self.compressed_body(params)
    ActiveSupport::Gzip.compress(params.to_json)
  end
end
