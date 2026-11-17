# frozen_string_literal: true

module ProductAnalytics
  # Evento de login, chamado pelo callback do Warden depois de toda autenticação: senha, sessão
  # lembrada (cookie do rememberable) e SSO. A troca de perfil e a navegação comum não passam por aqui,
  # porque o Warden só dispara o evento :authentication quando o usuário entra.
  class LoginTracker
    STRATEGIES = {
      database_authenticatable: 'senha',
      rememberable: 'lembrar_me'
    }.freeze

    def self.call(user, warden)
      ProductAnalytics.track('login_realizado', user: user, entity: Entity.current, metodo: login_method(warden))
    end

    # O SSO entra por sign_in direto no callback do OmniAuth, sem estratégia do Warden; outros sign_in
    # diretos (como o da troca de senha) entram como senha.
    def self.login_method(warden)
      return 'sso' if warden.env['omniauth.auth'].present?

      STRATEGIES.fetch(warden.winning_strategy&.key, 'senha')
    end
  end
end
