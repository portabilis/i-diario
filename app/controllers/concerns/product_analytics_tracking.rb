# frozen_string_literal: true

# Eventos de navegação (tela inicial e abertura de módulo do menu) e apoio às propriedades dos
# eventos disparados pelos controllers. O envio é de ProductAnalytics.
module ProductAnalyticsTracking
  extend ActiveSupport::Concern

  included do
    after_action :track_page_access, if: :user_signed_in?
  end

  private

  # Conta a abertura da tela, não o uso dela: só GET de página inteira com sucesso. XHR, JSON, PDF e
  # redirecionamento ficam fora, e os filtros por GET que recarregam a tela contam de novo.
  def track_page_access
    return unless ProductAnalytics.configured? && page_access?

    if controller_path == 'dashboard' && action_name == 'index'
      ProductAnalytics.track('home_acessada')
    elsif (menu = ProductAnalytics::MenuMap.module_for(controller_path, action_name))
      ProductAnalytics.track('modulo_acessado', modulo: menu, tela: controller_name, acao_tela: action_name)
    end
  rescue StandardError => e
    # Roda depois de a página ter sido montada: uma falha aqui chegaria ao rescue_from do controller,
    # que tenta redirecionar uma resposta já pronta e troca a tela por erro.
    Rails.logger.error(
      "ProductAnalytics: acesso a #{controller_path}##{action_name} não registrado: #{e.class}: #{e.message}"
    )
    Honeybadger.notify(e, context: { product_analytics_event: 'navegacao' })
    nil
  end

  def page_access?
    request.get? && !request.xhr? && request.format.html? && response.status == 200
  end

  def analytics_frequency_type(discipline_id)
    discipline_id.present? ? 'por_disciplina' : 'geral'
  end

  # Data vinda do formulário, já aceita pela ação; valor que não é data vai vazio.
  def analytics_date(value)
    value.presence&.to_date
  rescue ArgumentError
    nil
  end
end
