# O Sidekiq dispara o evento :startup com reraise: uma exceção em qualquer hook aborta o boot do
# processo, e sem processo não há envio ao i-Educar, sincronização nem frequência.
# O sidekiq-unique-jobs converte as travas da versão 6 nesse hook, varrendo o Redis com SCAN e
# fazendo HGETALL em cada chave que encontra: a chave que expira entre as duas chamadas volta vazia,
# o HMSET sai sem campos e levanta Redis::CommandError.
# Os passos rodam isolados aqui para que essa falha fique registrada e o reaper de travas órfãs
# suba de qualquer forma; a conversão é tentada de novo no boot seguinte, porque a marca de
# versão convertida só é gravada quando ela termina.
module SidekiqUniqueJobsStartup
  def self.call
    # Os passos espelham SidekiqUniqueJobs::Server.start: passo novo da gem precisa entrar aqui
    # também, e o nome passado a `run` é o que identifica a falha no log e no Honeybadger.
    run('UpdateVersion') { SidekiqUniqueJobs::UpdateVersion.call }
    run('UpgradeLocks') { SidekiqUniqueJobs::UpgradeLocks.call }
    run('Orphans::Manager.start') { SidekiqUniqueJobs::Orphans::Manager.start }
    run('Orphans::ReaperResurrector.start') { SidekiqUniqueJobs::Orphans::ReaperResurrector.start }
  end

  def self.run(step)
    yield
  rescue StandardError => e
    Rails.logger.error("[sidekiq-unique-jobs] #{step} falhou no boot: #{e.class}: #{e.message}")
    Honeybadger.notify(e, context: { sidekiq_unique_jobs_startup_step: step })
  end
end
