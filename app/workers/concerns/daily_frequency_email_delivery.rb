# O servidor de e-mail pode não responder dentro do tempo limite: `deliver_now` estoura
# Net::OpenTimeout na abertura da conexão ou Net::ReadTimeout na leitura da resposta.
# O timeout é falha passageira: o job se reagenda sozinho, com espera crescente, e termina sem
# levantar a exceção, porque a exceção faria o error handler do Sidekiq alertar a cada tentativa.
# Quando as tentativas se esgotam, o alerta sai uma vez, com contexto sem o e-mail de quem lançou,
# e quem operou o lançamento é avisado pelo sino de notificações.
module DailyFrequencyEmailDelivery
  extend ActiveSupport::Concern

  TRANSIENT_DELIVERY_ERRORS = [Net::OpenTimeout, Net::ReadTimeout].freeze

  MAX_DELIVERY_RETRY_COUNT = 5
  DELIVERY_RETRY_INTERVAL = 5.minutes

  private

  def deliver_confirmation(job_args:, delivery_options:, classroom:, unity:, dates:)
    yield
  rescue *TRANSIENT_DELIVERY_ERRORS => error
    retry_count = delivery_options['retry_count'].to_i
    context = delivery_log_context(delivery_options, classroom: classroom, unity: unity, dates: dates)

    if retry_count < MAX_DELIVERY_RETRY_COUNT
      schedule_delivery_retry(error, retry_count, job_args, delivery_options, context)
    else
      report_undelivered_confirmation(error, delivery_options, context)
    end
  end

  def schedule_delivery_retry(error, retry_count, job_args, delivery_options, context)
    next_retry_count = retry_count + 1
    Rails.logger.warn(delivery_log_payload(error, 'confirmação por e-mail reagendada após timeout do SMTP', context))

    self.class.perform_in(
      next_retry_count * DELIVERY_RETRY_INTERVAL,
      *job_args,
      delivery_options.merge('retry_count' => next_retry_count)
    )
  end

  def report_undelivered_confirmation(error, delivery_options, context)
    Rails.logger.error(delivery_log_payload(error, 'confirmação por e-mail não enviada', context))

    Honeybadger.notify(error, context: context)
    notify_user_of_undelivered_confirmation(delivery_options, context)
  end

  def delivery_log_payload(error, message, context)
    {
      key: "#{self.class.name}#perform",
      message: message,
      error: error.class.name
    }.merge(context)
  end

  # Nunca leva o nome nem o e-mail de quem lançou: o e-mail é dado pessoal e não é necessário para
  # localizar o lançamento, que é identificado pela rede, pela turma e pela data.
  def delivery_log_context(delivery_options, classroom:, unity:, dates:)
    {
      worker: self.class.name,
      entity_id: delivery_options['entity_id'],
      user_id: delivery_options['user_id'],
      classroom_id: delivery_options['classroom_id'],
      classroom: classroom,
      unity: unity,
      dates: Array(dates),
      retry_count: delivery_options['retry_count'].to_i
    }
  end

  def notify_user_of_undelivered_confirmation(delivery_options, context)
    entity_id = delivery_options['entity_id']
    user_id = delivery_options['user_id']

    return if entity_id.blank? || user_id.blank?

    entity = Entity.find_by(id: entity_id)

    return if entity.nil?

    entity.using_connection do
      user = User.find_by(id: user_id)

      create_undelivered_notification(user, context) if user.present?
    end
  end

  def create_undelivered_notification(user, context)
    SystemNotificationCreator.create!(
      generic: true,
      title: I18n.t('daily_frequency_email_delivery.undelivered.title'),
      description: undelivered_description(context),
      users: [user]
    )
  end

  # A descrição é renderizada com html_safe no sino, e o nome da turma e da escola vêm da
  # sincronização: sem o escape, um nome com marcação quebraria a tela de quem recebe o aviso.
  def undelivered_description(context)
    I18n.t(
      'daily_frequency_email_delivery.undelivered.description',
      classroom: ERB::Util.html_escape(context[:classroom]),
      unity: ERB::Util.html_escape(context[:unity]),
      dates: ERB::Util.html_escape(context[:dates].join(', '))
    )
  end
end
