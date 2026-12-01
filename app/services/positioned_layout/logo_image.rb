module PositionedLayout
  # Brasão da rede no tamanho em que o Prawn o desenharia numa célula com `fit`, reduzido para
  # caber mantendo a proporção, e a data URI que a view usa. Só há brasão quando o Prawn conseguiria
  # ler a imagem: formato que ele não lê deixa a célula vazia.
  class LogoImage
    def self.call(entity_configuration, fit:)
      data = entity_configuration&.cached_logo_data
      return unless data

      info = Prawn.image_handler.find(data[:data]).new(data[:data])
      width, height = info.calc_image_dimensions(fit: fit)

      { width: width, height: height, src: entity_configuration.logo_base64_data_uri }
    rescue Prawn::Errors::UnsupportedImageType
      nil
    rescue StandardError => e
      # O leitor de imagem do Prawn não tem exceção própria para arquivo truncado ou corrompido: ele
      # falha com o erro do ponto em que o arquivo acabou (NoMethodError, ArgumentError). O brasão
      # ilegível não impede o relatório, e o arquivo precisa ser trocado.
      Honeybadger.notify(e, context: { entity_configuration_id: entity_configuration.id })
      nil
    end
  end
end
