# frozen_string_literal: true

# Eventos de uso do produto enviados pelo servidor a cada destino ligado (ProductAnalytics::Destination):
# o PostHog e o Metrics.
#
# Desligado por padrão: um destino só recebe com `<destino>_api_key` e `<destino>_host` preenchidos no
# config/secrets.yml do ambiente, além de `posthog_identity_secret`, que gera o id do usuário em todos
# eles. Fora do RAILS_ENV production também precisa de `<destino>_enabled: true`: produção e
# homologação mandam para o mesmo projeto, e a homologação só envia quando alguém liga de propósito.
# `<destino>_disabled_events` (lista) desliga eventos específicos naquele destino sem mexer no código.
#
# O evento é montado uma vez no request (uuid, hora da ação e propriedades) e enviado por um job por
# destino, na fila `low`: os destinos recebem o mesmo corpo, e a falha de um não reenvia ao outro. O
# request nunca espera um destino nem falha por causa dele.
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

  # Evento => destinos que o recebem. Evento fora desta lista vai a todos os destinos ligados; evento
  # sem nenhum destino ligado nem chega a ser montado.
  EVENT_DESTINATIONS = {
    'modulo_acessado' => %w[metrics]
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

    destinations = Destination.enabled_for(event)
    return if destinations.empty?
    return if user.blank? || entity.blank?

    enqueue(Payload.new(event: event, properties: properties, user: user, entity: entity, classroom: classroom),
            destinations)
  end

  # O uuid e a hora saem do build, uma vez só, e vão iguais a todos os destinos.
  def enqueue(payload, destinations)
    return unless tracked_user?(payload.user)

    event = payload.build
    destinations.each { |destination| enqueue_to(destination, payload, event) }
    nil
  rescue StandardError => e
    # Amplo de propósito: falha de analytics (perfil sem papel) não pode derrubar a ação do usuário,
    # que já foi gravada.
    report_enqueue_failure(payload, e)
    nil
  end

  # Cada destino tem o seu job: a falha ao enfileirar um não impede o do outro.
  def enqueue_to(destination, payload, event)
    ProductAnalyticsWorker.perform_async(*destination.job_arguments(event))
  rescue StandardError => e
    # Amplo de propósito: Redis fora do ar não pode derrubar a ação do usuário, que já foi gravada.
    # O destino padrão sai sem o nome dele no log e no Honeybadger.
    report_enqueue_failure(payload, e, destination: (destination.name unless destination.default?))
  end

  # Redis fora do ar vira uma falha só no Honeybadger, agrupada pela classe do erro, e não uma por tela
  # aberta. Qualquer outro erro é bug e fica no agrupamento padrão, que separa um ponto do código do outro.
  def report_enqueue_failure(payload, error, destination: nil)
    Rails.logger.error(
      "ProductAnalytics: #{payload.event} não enfileirado#{" para #{destination}" if destination} (rede " \
      "#{payload.entity.id}, usuário #{payload.user.id}): #{error.class}: #{error.message}"
    )
    Honeybadger.notify(
      error,
      context: { product_analytics_event: payload.event, product_analytics_destination: destination }.compact,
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

  # Algum destino recebe o evento
  def enabled?(event)
    Destination.enabled_for(event).any?
  end

  # Algum destino está ligado
  def configured?
    Destination.all.any?(&:configured?)
  end

  # Vai em todo evento como `ambiente`, para separar produção de homologação no mesmo projeto.
  # `posthog_environment` no secrets.yml vence o RAILS_ENV.
  def environment
    secret(:posthog_environment) || Rails.env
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
