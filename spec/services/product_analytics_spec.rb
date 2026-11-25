# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ProductAnalytics, type: :service do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:secrets) { Rails.application.secrets }
  let(:api_key) { 'phc_test' }
  let(:host) { 'https://posthog.example.com/' }
  let(:identity_secret) { 'identity-secret' }
  let(:disabled_events) { nil }
  let(:posthog_enabled) { true }
  let(:posthog_environment) { nil }
  let(:metrics_api_key) { nil }
  let(:metrics_disabled_events) { nil }
  let(:user) { create(:user, :with_user_role_teacher, current_school_year: 2017) }

  around do |example|
    entity.using_connection { example.run }
  end

  before do
    Sidekiq::Worker.clear_all
    allow(secrets).to receive(:posthog_api_key).and_return(api_key)
    allow(secrets).to receive(:posthog_host).and_return(host)
    allow(secrets).to receive(:posthog_identity_secret).and_return(identity_secret)
    allow(secrets).to receive(:posthog_disabled_events).and_return(disabled_events)
    allow(secrets).to receive(:posthog_enabled).and_return(posthog_enabled)
    allow(secrets).to receive(:posthog_environment).and_return(posthog_environment)
    allow(secrets).to receive(:metrics_api_key).and_return(metrics_api_key)
    allow(secrets).to receive(:metrics_host).and_return('https://metrics.example.com/')
    allow(secrets).to receive(:metrics_disabled_events).and_return(metrics_disabled_events)
    allow(secrets).to receive(:metrics_enabled).and_return(true)
  end

  def track(event = 'notas_lancadas', **arguments)
    described_class.track(event, **{ user: user, entity: entity }.merge(arguments))
  end

  def user_with_access_level(access_level)
    user.tap { allow(user).to receive(:current_access_level).and_return(access_level) }
  end

  def enqueued_event
    expect(ProductAnalyticsWorker.jobs.size).to eq(1)

    ProductAnalyticsWorker.jobs.first['args'].first
  end

  def enqueued_destinations
    ProductAnalyticsWorker.jobs.map { |job| [job['args'].first['event'], job['args'].second || 'posthog'] }
  end

  describe '.track' do
    it 'enqueues the event on the low queue with uuid, action time and pseudonymous distinct_id' do
      track

      job = ProductAnalyticsWorker.jobs.first
      event = enqueued_event
      expected_id = OpenSSL::HMAC.hexdigest('SHA256', identity_secret, "#{entity.id}:#{user.id}")[0, 32]

      expect(job['queue']).to eq('low')
      expect(event['event']).to eq('notas_lancadas')
      expect(event['distinct_id']).to eq(expected_id)
      expect(event['uuid']).to match(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)
      expect(Time.iso8601(event['timestamp'])).to be_within(1.second).of(Time.current)
    end

    it 'sends the common properties of the request context' do
      track

      expect(enqueued_event['properties']).to eq(
        'ambiente' => 'test',
        'entidade_id' => entity.id,
        'entidade_nome' => entity.name,
        'escola_id' => user.current_unity.id,
        'escola_nome' => user.current_unity.name,
        'perfil_acesso' => AccessLevel::TEACHER,
        'ano_letivo' => 2017,
        'origem' => 'web',
        '$geoip_disable' => true
      )
    end

    # A API dispara fora do perfil atual do usuário: a escola e o ano vêm da turma do registro gravado,
    # e a escola do perfil nem é consultada.
    it 'sends the school and the year of the given classroom in place of the ones of the current profile' do
      classroom = create(:classroom, year: 2019)
      allow(user).to receive(:current_unity).and_call_original

      track(classroom: classroom)

      expect(enqueued_event['properties']).to include(
        'escola_id' => classroom.unity_id, 'escola_nome' => classroom.unity.name, 'ano_letivo' => 2019
      )
      expect(user).not_to have_received(:current_unity)
    end

    it 'keeps only the properties listed for the event and serializes dates' do
      track('frequencia_registrada', turma_id: 10, data_aula: Date.new(2017, 3, 1), observacao: 'texto livre',
                                     aluno_id: 7)

      properties = enqueued_event['properties']

      expect(properties).to include('turma_id' => 10, 'data_aula' => '2017-03-01')
      expect(properties).not_to include('observacao', 'aluno_id')
    end

    it 'drops a value that is not a scalar or a date and logs only its name' do
      allow(Rails.logger).to receive(:warn)

      track('frequencia_registrada', turma_id: user, disciplina_id: { 'id' => 3 }, data_aula: Date.new(2017, 3, 1))

      expect(enqueued_event['properties']).to include('data_aula' => '2017-03-01')
      expect(enqueued_event['properties']).not_to include('turma_id', 'disciplina_id')
      expect(Rails.logger).to have_received(:warn).with(/frequencia_registrada sem turma_id, disciplina_id/)
    end

    it 'logs the name of a property outside the list of the event' do
      allow(Rails.logger).to receive(:warn)

      track('notas_lancadas', turma: 10)

      expect(Rails.logger).to have_received(:warn).with(/notas_lancadas sem turma /)
    end

    # Mesmo que uma propriedade comum entre por engano na lista de um evento
    it 'does not let event properties override the common ones' do
      stub_const('ProductAnalytics::EVENTS', 'notas_lancadas' => %w[entidade_id perfil_acesso])

      track('notas_lancadas', entidade_id: 999, perfil_acesso: 'student')

      expect(enqueued_event['properties']).to include('entidade_id' => entity.id, 'perfil_acesso' => 'teacher')
    end

    it 'marks the origin as api inside the API thread context' do
      Thread.current[:origin_type] = OriginTypes::API_V2
      track
      expect(enqueued_event['properties']['origem']).to eq('api')
    ensure
      Thread.current[:origin_type] = nil
    end

    it 'sets the person profile only on login, without personal data' do
      track('login_realizado', metodo: 'senha')

      expect(enqueued_event['properties']['$set']).to eq(
        'perfil_acesso' => AccessLevel::TEACHER, 'entidade_id' => entity.id
      )
    end

    it 'uses the current thread user and entity by default' do
      User.current = user
      described_class.track('home_acessada')

      expect(enqueued_event['properties']['entidade_id']).to eq(entity.id)
      expect(enqueued_event['distinct_id']).to eq(described_class.distinct_id(entity, user))
    ensure
      User.current = nil
    end

    it 'raises for an event outside the tracking plan, even when disabled' do
      allow(secrets).to receive(:posthog_api_key).and_return(nil)

      expect { track('evento_inventado') }.to raise_error(ArgumentError, /evento_inventado/)
    end

    [AccessLevel::ADMINISTRATOR, AccessLevel::EMPLOYEE].each do |access_level|
      it "tracks the #{access_level} profile" do
        track('home_acessada', user: user_with_access_level(access_level))

        expect(ProductAnalyticsWorker.jobs.size).to eq(1)
      end
    end

    [AccessLevel::STUDENT, AccessLevel::PARENT].each do |access_level|
      it "does not track the #{access_level} profile" do
        track('home_acessada', user: user_with_access_level(access_level))

        expect(ProductAnalyticsWorker.jobs).to be_empty
      end
    end

    context 'when the user has no current profile' do
      let(:user) { create(:user, current_school_year: 2017) }

      it 'tracks the event as sem_perfil' do
        track('home_acessada')

        expect(enqueued_event['properties']).to include(
          'perfil_acesso' => 'sem_perfil', 'escola_id' => nil, 'escola_nome' => nil, 'ano_letivo' => 2017
        )
      end

      it 'keeps the person profile of an earlier login on the person' do
        track('login_realizado', metodo: 'senha')

        expect(enqueued_event['properties']['perfil_acesso']).to eq('sem_perfil')
        expect(enqueued_event['properties']['$set']).to eq('entidade_id' => entity.id)
      end

      [RoleKind::STUDENT, RoleKind::PARENT].each do |kind|
        it "does not track a #{kind} user" do
          user.update_column(:kind, kind)

          track('login_realizado', metodo: 'senha')

          expect(ProductAnalyticsWorker.jobs).to be_empty
        end
      end

      it 'does not track a user that has a student or parent role' do
        create(:user_role, user: user, role: create(:role, access_level: AccessLevel::PARENT))

        track('login_realizado', metodo: 'senha')

        expect(ProductAnalyticsWorker.jobs).to be_empty
      end

      it 'tracks a user whose roles are all tracked profiles' do
        create(:user_role, user: user, role: create(:role, access_level: AccessLevel::TEACHER))

        track('login_realizado', metodo: 'senha')

        expect(enqueued_event['properties']['perfil_acesso']).to eq('sem_perfil')
      end
    end

    # Perfil parcial: o evento sai com o que houver, sem descartar
    it 'tracks a current profile without school, with the school left empty' do
      user.update_columns(current_unity_id: nil)
      user.current_user_role.update_column(:unity_id, nil)
      user.reload

      track('home_acessada')

      expect(enqueued_event['properties']).to include(
        'perfil_acesso' => AccessLevel::TEACHER, 'escola_id' => nil, 'escola_nome' => nil
      )
    end

    it 'does not track without a user or an entity' do
      track('home_acessada', user: nil)
      track('home_acessada', entity: nil)

      expect(ProductAnalyticsWorker.jobs).to be_empty
    end

    [
      [:posthog_api_key, nil],
      [:posthog_host, '  '],
      [:posthog_identity_secret, '']
    ].each do |key, value|
      it "sends nothing when #{key} is missing" do
        allow(secrets).to receive(key).and_return(value)

        track

        expect(ProductAnalyticsWorker.jobs).to be_empty
      end
    end

    # Produção e homologação mandam para o mesmo projeto do PostHog
    context 'with the environment of the event' do
      it 'sends the environment set in posthog_environment in place of the Rails one' do
        allow(secrets).to receive(:posthog_environment).and_return('staging')

        track

        expect(enqueued_event['properties']['ambiente']).to eq('staging')
      end

      it 'sends the environment in every event of the tracking plan' do
        allow(secrets).to receive(:posthog_environment).and_return('production')
        allow(secrets).to receive(:metrics_api_key).and_return('metrics_test')

        described_class::EVENTS.each_key { |event| track(event) }

        events = ProductAnalyticsWorker.jobs.map { |job| job['args'].first }
        expect(events.map { |event| event['event'] }.uniq).to match_array(described_class::EVENTS.keys)
        expect(events.map { |event| event['properties']['ambiente'] }.uniq).to eq(['production'])
      end
    end

    context 'when sending outside production is not turned on' do
      let(:posthog_enabled) { nil }

      it 'sends nothing by default' do
        track

        expect(described_class.configured?).to be(false)
        expect(ProductAnalyticsWorker.jobs).to be_empty
      end

      it 'sends nothing when the flag is anything but true' do
        allow(secrets).to receive(:posthog_enabled).and_return('false')

        track

        expect(ProductAnalyticsWorker.jobs).to be_empty
      end

      it 'sends in production' do
        allow(Rails.env).to receive(:production?).and_return(true)

        track

        expect(enqueued_event['properties']['ambiente']).to eq('test')
      end
    end

    context 'when sending outside production is turned on in the secrets' do
      let(:posthog_enabled) { 'true' }

      it 'sends the event' do
        track

        expect(ProductAnalyticsWorker.jobs.size).to eq(1)
      end
    end

    context 'when the event is in posthog_disabled_events' do
      let(:disabled_events) { %w[modulo_acessado notas_lancadas] }

      it 'sends nothing for that event and keeps the others' do
        track('notas_lancadas')
        track('home_acessada')

        expect(ProductAnalyticsWorker.jobs.map { |job| job['args'].first['event'] }).to eq(['home_acessada'])
      end
    end

    context 'when posthog_disabled_events is a comma separated string' do
      let(:disabled_events) { 'modulo_acessado, notas_lancadas' }

      it 'disables each listed event' do
        track('notas_lancadas')

        expect(ProductAnalyticsWorker.jobs).to be_empty
      end
    end

    # O PostHog de hoje: só as chaves posthog_*, e o job sai com o evento como único argumento
    it 'enqueues one job with the event as the only argument when only PostHog is configured' do
      track

      expect(ProductAnalyticsWorker.jobs.size).to eq(1)
      expect(ProductAnalyticsWorker.jobs.first['args'].size).to eq(1)
    end

    context 'with Metrics configured' do
      let(:metrics_api_key) { 'metrics_test' }

      it 'enqueues one job per destination with the same event, uuid and timestamp' do
        track

        posthog_job, metrics_job = ProductAnalyticsWorker.jobs

        expect(posthog_job['args'].size).to eq(1)
        expect(metrics_job['args'].second).to eq('metrics')
        expect(metrics_job['args'].first).to eq(posthog_job['args'].first)
        expect(metrics_job['queue']).to eq('low')
      end

      it 'sends an event restricted to Metrics only to Metrics' do
        track('modulo_acessado', modulo: 'lessons_boards', tela: 'lessons_boards', acao_tela: 'index')

        expect(enqueued_destinations).to eq([%w[modulo_acessado metrics]])
      end

      it 'disables an event in one destination without touching the other' do
        allow(secrets).to receive(:posthog_disabled_events).and_return(%w[notas_lancadas])
        allow(secrets).to receive(:metrics_disabled_events).and_return('home_acessada')

        track('notas_lancadas')
        track('home_acessada')

        expect(enqueued_destinations).to eq([%w[notas_lancadas metrics], %w[home_acessada posthog]])
      end

      it 'sends to Metrics alone when PostHog has no key' do
        allow(secrets).to receive(:posthog_api_key).and_return(nil)

        track

        expect(described_class.configured?).to be(true)
        expect(enqueued_destinations).to eq([%w[notas_lancadas metrics]])
      end

      it 'sends nothing to Metrics outside production without metrics_enabled' do
        allow(secrets).to receive(:metrics_enabled).and_return(nil)

        track('modulo_acessado', modulo: 'lessons_boards')

        expect(ProductAnalyticsWorker.jobs).to be_empty
      end

      # O id do usuário é do evento: sem a chave de identidade nenhum destino recebe
      it 'sends nothing to any destination without the identity secret' do
        allow(secrets).to receive(:posthog_identity_secret).and_return(nil)

        track

        expect(described_class.configured?).to be(false)
        expect(ProductAnalyticsWorker.jobs).to be_empty
      end

      it 'still enqueues to PostHog when the enqueue to Metrics fails' do
        allow(ProductAnalyticsWorker).to receive(:perform_async).and_call_original
        allow(ProductAnalyticsWorker).to receive(:perform_async)
          .with(anything, 'metrics').and_raise(Redis::CannotConnectError)
        allow(Honeybadger).to receive(:notify)
        allow(Rails.logger).to receive(:error)

        expect(track).to be_nil
        expect(enqueued_destinations).to eq([%w[notas_lancadas posthog]])
        expect(Rails.logger).to have_received(:error).with(/notas_lancadas não enfileirado para metrics/)
        expect(Honeybadger).to have_received(:notify).with(
          an_instance_of(Redis::CannotConnectError),
          context: { product_analytics_event: 'notas_lancadas', product_analytics_destination: 'metrics' },
          fingerprint: 'product_analytics/nao_enfileirado/Redis::CannotConnectError'
        )
      end
    end

    it 'does not even build an event that no configured destination receives' do
      allow(ProductAnalytics::Payload).to receive(:new).and_call_original

      track('modulo_acessado', modulo: 'lessons_boards')

      expect(ProductAnalytics::Payload).not_to have_received(:new)
      expect(ProductAnalyticsWorker.jobs).to be_empty
    end

    it 'does not break the request when the enqueue fails' do
      allow(ProductAnalyticsWorker).to receive(:perform_async).and_raise(Redis::CannotConnectError)
      allow(Honeybadger).to receive(:notify)
      allow(Rails.logger).to receive(:error)

      expect(track).to be_nil
      expect(Rails.logger).to have_received(:error).with(/notas_lancadas.*rede #{entity.id}, usuário #{user.id}/)
      expect(Honeybadger).to have_received(:notify).with(
        an_instance_of(Redis::CannotConnectError),
        context: { product_analytics_event: 'notas_lancadas' },
        fingerprint: 'product_analytics/nao_enfileirado/Redis::CannotConnectError'
      )
    end

    it 'leaves a failure that is not a Redis outage in the default grouping' do
      allow(ProductAnalyticsWorker).to receive(:perform_async).and_raise(NoMethodError)
      allow(Honeybadger).to receive(:notify)

      track

      expect(Honeybadger).to have_received(:notify).with(an_instance_of(NoMethodError), hash_including(fingerprint: nil))
    end
  end

  # Os dois eventos abaixo não têm ponto de disparo neste repositório: são emitidos por código
  # carregado pelo Gemfile.plugins, e o disparo de lá levanta ArgumentError se o nome sair da lista.
  describe 'EVENTS' do
    it 'keeps the events emitted by plugin code, with their properties' do
      expect(described_class::EVENTS).to include(
        'publicacao_criada' => %w[acao agendada],
        'mensagem_enviada' => %w[tipo]
      )
    end

    it 'does not list a common property as a property of an event' do
      common = %w[ambiente entidade_id entidade_nome escola_id escola_nome perfil_acesso ano_letivo origem]

      expect(described_class::EVENTS.values.flatten & common).to be_empty
    end
  end

  describe 'destinations' do
    it 'reads the host of each destination without the trailing slash' do
      expect(described_class::Destination.all.map(&:host))
        .to eq(['https://posthog.example.com', 'https://metrics.example.com'])
    end

    it 'restricts only events of the tracking plan to known destinations' do
      known = described_class::Destination.all.map(&:name)

      expect(described_class::EVENT_DESTINATIONS.keys - described_class::EVENTS.keys).to be_empty
      expect(described_class::EVENT_DESTINATIONS.values.flatten - known).to be_empty
    end
  end
end
