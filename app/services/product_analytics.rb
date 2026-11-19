# frozen_string_literal: true

# Eventos de uso do produto enviados ao PostHog pelo servidor.
#
# Desligado por padrão: só envia com `posthog_api_key`, `posthog_host` e `posthog_identity_secret`
# preenchidos no config/secrets.yml do ambiente. Fora do RAILS_ENV production também precisa de
# `posthog_enabled: true`: produção e homologação mandam para o mesmo projeto do PostHog, e a
# homologação só envia quando alguém liga de propósito. `posthog_disabled_events` (lista) desliga
# eventos específicos sem mexer no código.
#
# O evento é montado no request (uuid, hora da ação e propriedades) e enviado por um job na fila
# `low`; o request nunca espera o PostHog nem falha por causa dele.
#
# Chamar só no ramo de sucesso do controller, nunca em callback de model: o mesmo model é salvo pela
# sincronização, e no callback não dá para saber quem agiu.
module ProductAnalytics
  # Alunos e responsáveis nunca são rastreados.
  TRACKED_ACCESS_LEVELS = [
    AccessLevel::ADMINISTRATOR,
    AccessLevel::EMPLOYEE,
    AccessLevel::TEACHER
  ].freeze

  UNTRACKED_ACCESS_LEVELS = [AccessLevel::STUDENT, AccessLevel::PARENT].freeze
  UNTRACKED_KINDS = [RoleKind::STUDENT, RoleKind::PARENT].freeze

  # Valor de `perfil_acesso` de quem ainda não tem perfil atual: o login (o perfil só é atribuído na
  # requisição seguinte) e o professor que lança pelo aplicativo sem nunca ter escolhido perfil na web.
  NO_ACCESS_LEVEL = 'sem_perfil'

  DISTINCT_ID_LENGTH = 32

  # Lista fechada: evento => propriedades aceitas além das comuns. Qualquer outra chave é descartada,
  # para que nunca saia texto digitado, nome de pessoa, nota ou falta por engano. Só entra o que o
  # request já tem em mãos (ids, datas, tipo, ação), nunca contagem ou dado que exija consulta extra.
  #
  # Evento sem ponto de disparo neste repositório é emitido por código carregado pelo Gemfile.plugins:
  # tirá-lo da lista faz o disparo de lá levantar ArgumentError depois de o registro ter sido gravado.
  EVENTS = {
    'login_realizado' => %w[metodo],
    'home_acessada' => %w[],
    'modulo_acessado' => %w[modulo tela acao_tela],
    'frequencia_registrada' => %w[turma_id disciplina_id tipo_frequencia data_aula],
    'frequencia_em_lote_registrada' => %w[turma_id disciplina_id tipo_frequencia data_inicial data_final],
    'publicacao_criada' => %w[acao agendada],
    'quadro_de_aulas_salvo' => %w[acao turma_id periodo],
    'plano_de_ensino_salvo' => %w[acao tipo ano],
    'plano_de_aula_salvo' => %w[acao tipo turma_id disciplina_id],
    'registro_de_conteudo_salvo' => %w[acao tipo turma_id disciplina_id data_aula],
    'diario_de_observacao_salvo' => %w[acao turma_id disciplina_id],
    'avaliacao_cadastrada' => %w[acao turma_id disciplina_id multiplas_turmas],
    'notas_lancadas' => %w[tipo acao turma_id disciplina_id etapa],
    'recuperacao_lancada' => %w[tipo acao turma_id disciplina_id],
    'relatorio_emitido' => %w[relatorio tela],
    'mensagem_enviada' => %w[tipo]
  }.freeze

  ORIGINS = { OriginTypes::API_V2 => 'api' }.freeze

  module_function

  # Ponto único de disparo: `ProductAnalytics.track('notas_lancadas', turma_id: 10)`.
  # `user` e `entity` vêm do contexto do request; o callback do Warden passa os dois e a API passa o
  # usuário de quem lançou (o `current_user` dela pode ser o usuário de fallback). `classroom` é a
  # turma do registro gravado, para quem dispara fora do perfil atual do usuário (a API): a escola e o
  # ano do evento passam a ser os dela. Evento fora de EVENTS é erro de programação e levanta
  # ArgumentError mesmo com o envio desligado.
  def track(event, user: User.current, entity: Entity.current, classroom: nil, **properties)
    event = event.to_s
    raise ArgumentError, "evento fora do plano de rastreamento: #{event}" unless EVENTS.key?(event)
    return unless enabled?(event)
    return if user.blank? || entity.blank?

    enqueue(Payload.new(event: event, properties: properties, user: user, entity: entity, classroom: classroom))
  end

  def enqueue(payload)
    return unless tracked_user?(payload.user)

    ProductAnalyticsWorker.perform_async(payload.build)
  rescue StandardError => e
    # Amplo de propósito: falha de analytics (Redis fora, perfil sem papel) não pode derrubar a ação
    # do usuário, que já foi gravada.
    report_enqueue_failure(payload, e)
    nil
  end

  # Redis fora do ar vira uma falha só no Honeybadger, agrupada pela classe do erro, e não uma por tela
  # aberta. Qualquer outro erro é bug e fica no agrupamento padrão, que separa um ponto do código do outro.
  def report_enqueue_failure(payload, error)
    Rails.logger.error(
      "ProductAnalytics: #{payload.event} não enfileirado (rede #{payload.entity.id}, usuário " \
      "#{payload.user.id}): #{error.class}: #{error.message}"
    )
    Honeybadger.notify(
      error,
      context: { product_analytics_event: payload.event },
      fingerprint: ("product_analytics/nao_enfileirado/#{error.class.name}" if error.is_a?(Redis::BaseConnectionError))
    )
  end

  # Sem perfil atual o evento sai com `perfil_acesso` = sem_perfil, menos para quem é aluno ou
  # responsável pelo tipo de usuário ou por algum dos perfis que tem.
  def tracked_user?(user)
    level = user.current_access_level
    return level.in?(TRACKED_ACCESS_LEVELS) if level
    return false if user.kind.in?(UNTRACKED_KINDS)

    !UserRole.joins(:role).where(user_id: user.id, roles: { access_level: UNTRACKED_ACCESS_LEVELS }).exists?
  end

  def enabled?(event)
    configured? && !disabled_events.include?(event)
  end

  def configured?
    environment_enabled? && api_key.present? && host.present? && identity_secret.present?
  end

  def environment_enabled?
    Rails.env.production? || Rails.application.secrets.posthog_enabled.to_s.strip == 'true'
  end

  # Vai em todo evento como `ambiente`, para separar produção de homologação no mesmo projeto.
  # `posthog_environment` no secrets.yml vence o RAILS_ENV.
  def environment
    secret(:posthog_environment) || Rails.env
  end

  def api_key
    secret(:posthog_api_key)
  end

  def host
    secret(:posthog_host)&.chomp('/')
  end

  def disabled_events
    value = Rails.application.secrets.posthog_disabled_events
    Array(value.is_a?(String) ? value.split(',') : value).map { |name| name.to_s.strip }.reject(&:blank?)
  end

  # O id de users se repete entre redes (cada rede tem o seu banco), por isso o hash leva a entidade.
  # A chave é dedicada: rotacionar o secret_key_base não pode trocar a identidade de todo mundo.
  def distinct_id(entity, user)
    OpenSSL::HMAC.hexdigest('SHA256', identity_secret, "#{entity.id}:#{user.id}")[0, DISTINCT_ID_LENGTH]
  end

  def identity_secret
    secret(:posthog_identity_secret)
  end

  def secret(name)
    Rails.application.secrets.public_send(name).to_s.strip.presence
  end
end
