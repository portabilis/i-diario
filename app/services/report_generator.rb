# frozen_string_literal: true

class ReportGenerator
  # Timeouts para o serviço externo de geração (HTML -> PDF). Sem eles, um serviço
  # lento penduraria o worker HTTP indefinidamente e poderia esgotar o pool.
  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 30

  # Acima deste tamanho o corpo vai comprimido: corpo grande estoura os limites de
  # transporte do serviço de renderização (413/502). 1 MB é margem de segurança,
  # não o limite exato do serviço.
  GZIP_THRESHOLD_BYTES = 1.megabyte

  # `as: :json` envia em JSON também o corpo abaixo do limiar: a borda do serviço recusa
  # com 403 alguns corpos form-encoded de relatórios extensos, e o mesmo conteúdo em JSON
  # é aceito.
  def self.call(html, driver: :chrome, as: :form)
    payload, encoding_headers = build_request({ html: html, driver: driver }, as: as)

    RestClient::Request.execute(
      method: :post,
      url: Rails.application.secrets.report_html_url,
      payload: payload,
      headers: encoding_headers.merge(Authorization: "Bearer #{Rails.application.secrets.report_html_secret_key}"),
      open_timeout: OPEN_TIMEOUT,
      read_timeout: READ_TIMEOUT
    )
  end

  # O serviço só descomprime corpo JSON: o header Content-Encoding sem o corpo
  # efetivamente comprimido (ou o inverso) devolve 400. Por isso o corpo troca de
  # formato no limiar — abaixo, form-encoded (ou JSON sem compressão, com `as: :json`);
  # acima, JSON comprimido — e os headers de codificação vêm junto do payload correspondente.
  #
  # O limiar mede o corpo serializado, não o HTML: o escaping do JSON infla o
  # payload em ~48%, então medir só o HTML deixaria passar sem comprimir corpos
  # que já estouram o limite de transporte.
  private_class_method def self.build_request(params, as:)
    body = params.to_json
    below_threshold = body.bytesize < GZIP_THRESHOLD_BYTES

    return [body, { content_type: :json }] if below_threshold && as == :json
    return [params, {}] if below_threshold

    [
      ActiveSupport::Gzip.compress(body),
      { content_type: :json, 'Content-Encoding' => 'gzip' }
    ]
  end
end
