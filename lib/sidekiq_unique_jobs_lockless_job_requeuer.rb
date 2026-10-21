# Middleware de servidor que roda antes do SidekiqUniqueJobs::Middleware::Server.
# O servidor da gem só executa o job de `lock: :until_and_while_executing` depois de liberar a trava
# de fila que o middleware de cliente criou, e descarta sem rodar e sem erro o job que chega sem ela:
# - o que chegou à fila sem passar pelo cliente (empilhado antes de a trava ser ligada, ou pelo
#   processo web que ainda roda o código anterior durante o deploy), que não tem lock_digest;
# - o que o super_fetch recupera de um processo morto sem shutdown (OOM, SIGKILL), que tem
#   lock_digest mas já soltou a trava de fila ao começar a executar.
# Esse job volta à fila por Sidekiq::Client.push, que passa pelo middleware de cliente e retoma a
# trava com o mesmo jid; a trava de execução órfã do processo morto tem esse jid e não o bloqueia.
# O retry e o job interrompido pelo shutdown chegam com a trava, porque a gem a retoma na exceção.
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
    return false unless SidekiqUniqueJobs.enabled?

    lock = worker.class.get_sidekiq_options['lock']
    return false if lock.blank?
    return true if job['lock_digest'].blank?

    # O until_executing roda mesmo sem a trava de fila
    lock.to_s == 'until_and_while_executing' && !SidekiqUniqueJobs::Locksmith.new(job).locked?
  end
end
