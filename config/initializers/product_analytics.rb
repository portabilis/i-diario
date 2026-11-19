# frozen_string_literal: true

# Login de usuário para o analytics de produto (ProductAnalytics). after_authentication só roda no
# evento :authentication do Warden, isto é, quando o usuário entra, e não a cada request.
Warden::Manager.after_authentication do |user, warden, _options|
  ProductAnalytics::LoginTracker.call(user, warden)
end
