# O sidekiq-unique-jobs 7 não registra os próprios middlewares e só trava o worker que declara `lock:`;
# a chave `unique:` é ignorada sem erro.
# Desligado nos testes: o middleware de cliente roda também sob Sidekiq::Testing e exigiria Redis.
SidekiqUniqueJobs.configure do |config|
  config.enabled = !Rails.env.test?
end

Sidekiq.configure_server do |config|
  config.client_middleware do |chain|
    chain.add SidekiqUniqueJobs::Middleware::Client
  end

  config.server_middleware do |chain|
    chain.add SidekiqUniqueJobs::Middleware::Server
  end

  SidekiqUniqueJobs::Server.configure(config)
end

Sidekiq.configure_client do |config|
  config.client_middleware do |chain|
    chain.add SidekiqUniqueJobs::Middleware::Client
  end
end
