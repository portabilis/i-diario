# Middleware de servidor que roda antes do SidekiqUniqueJobs::Middleware::Server.
# O servidor da gem só executa o job de `lock: :until_and_while_executing` depois de liberar a trava
# que o middleware de cliente criou; o job que chegou à fila sem passar por ele (empilhado antes de a
# trava ser ligada, ou pelo processo web que ainda roda o código anterior durante o deploy) não tem
# essa trava e seria descartado sem rodar e sem erro.
# Esse job volta à fila por Sidekiq::Client.push, que passa pelo middleware de cliente e cria a trava.
# Os sets de agendados e de retry já voltam à fila por esse caminho, e por isso chegam com trava.
class SidekiqUniqueJobsLocklessJobRequeuer
  include Sidekiq::ServerMiddleware if defined?(Sidekiq::ServerMiddleware)

  def call(worker, job, _queue)
    return yield unless lockless?(worker, job)

    Sidekiq.logger.info(
      "[sidekiq-unique-jobs] #{job['class']} #{job['jid']} chegou sem trava de cliente e voltou à fila"
    )
    Sidekiq::Client.push(job)
  end

  private

  def lockless?(worker, job)
    SidekiqUniqueJobs.enabled? &&
      worker.class.get_sidekiq_options['lock'].present? &&
      job['lock_digest'].blank?
  end
end
