# frozen_string_literal: true

module ProductAnalytics
  # Evento de login. O callback do Warden no evento :authentication cobre senha, sessão lembrada
  # (cookie do rememberable) e SSO. A troca de perfil e a navegação comum não passam por aqui.
  #
  # O sign_in direto do Devise (entrada depois de redefinir a senha, cadastro) usa o evento :set_user e
  # não chama esse callback: os dois controllers registram o login com o `metodo` explícito.
  class LoginTracker
    def self.call(user, warden = nil, metodo: nil)
      ProductAnalytics.track(
        'login_realizado', user: user, entity: Entity.current, metodo: metodo || login_method(warden)
      )
    rescue StandardError => e
      # Roda dentro da autenticação: uma falha do analytics não pode impedir a entrada do usuário.
      Rails.logger.error("ProductAnalytics: login_realizado não registrado: #{e.class}: #{e.message}")
      Honeybadger.notify(e, context: { product_analytics_event: 'login_realizado' })
      nil
    end

    # As estratégias do Devise não têm nome próprio: a de senha e a de sessão lembrada se distinguem
    # pela classe. O SSO entra por sign_in com `event: :authentication` no callback do OmniAuth, sem
    # estratégia vencedora.
    def self.login_method(warden)
      return 'sso' if warden.env['omniauth.auth'].present?
      return 'lembrar_me' if warden.winning_strategy.is_a?(Devise::Strategies::Rememberable)

      'senha'
    end
  end
end
