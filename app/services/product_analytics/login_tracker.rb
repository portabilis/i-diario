# frozen_string_literal: true

module ProductAnalytics
  # Evento de login, chamado pelo callback do Warden depois de toda autenticação: senha, sessão
  # lembrada (cookie do rememberable) e SSO. A troca de perfil e a navegação comum não passam por aqui,
  # porque o Warden só dispara o evento :authentication quando o usuário entra.
  class LoginTracker
    def self.call(user, warden)
      ProductAnalytics.track('login_realizado', user: user, entity: Entity.current, metodo: login_method(warden))
    rescue StandardError => e
      # Roda dentro da autenticação: uma falha do analytics não pode impedir a entrada do usuário.
      Rails.logger.error("ProductAnalytics: login_realizado não registrado: #{e.class}: #{e.message}")
      Honeybadger.notify(e, context: { product_analytics_event: 'login_realizado' })
      nil
    end

    # As estratégias do Devise não têm nome próprio: a de senha e a de sessão lembrada se distinguem
    # pela classe. O SSO entra por sign_in direto no callback do OmniAuth, sem estratégia vencedora;
    # outros sign_in diretos (como o da troca de senha) entram como senha.
    def self.login_method(warden)
      return 'sso' if warden.env['omniauth.auth'].present?
      return 'lembrar_me' if warden.winning_strategy.is_a?(Devise::Strategies::Rememberable)

      'senha'
    end
  end
end
