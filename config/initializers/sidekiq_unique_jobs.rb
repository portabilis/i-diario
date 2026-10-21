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
    chain.add SidekiqUniqueJobsLocklessJobRequeuer
    chain.add SidekiqUniqueJobs::Middleware::Server
  end

  # Os hooks do ciclo de vida são registrados aqui, e não por SidekiqUniqueJobs::Server.configure,
  # porque o :startup do Sidekiq roda com reraise e a conversão das travas da v6 pode levantar
  # Redis::CommandError: a exceção abortaria o boot do processo, e o reaper não subiria.
  config.on(:startup) { SidekiqUniqueJobsStartup.call }
  config.on(:shutdown) { SidekiqUniqueJobs::Server.stop }

  config.death_handlers << SidekiqUniqueJobs::Server.death_handler if config.respond_to?(:death_handlers)
end

Sidekiq.configure_client do |config|
  config.client_middleware do |chain|
    chain.add SidekiqUniqueJobs::Middleware::Client
  end
end
