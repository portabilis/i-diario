require 'rails_helper'

# Defesa em profundidade: limita tentativas nos endpoints de autenticação.
# Login e recuperação de senha pela conta informada (evita bloquear a escola inteira, que
# costuma acessar por trás de um único IP); a recuperação de senha tem ainda um limite folgado por IP.
RSpec.describe 'rack-attack throttling', type: :request do
  # O contador do throttle é por janela do relógio (epoch / period): sem congelar o tempo, a virada
  # do minuto no meio das tentativas zera a contagem e o limite não é atingido.
  around { |example| Timecop.freeze { example.run } }

  before do
    @original_store = Rack::Attack.cache.store
    # O cache de teste é :null_store; usa memória para os contadores do throttle valerem.
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    host! 'test.host'
  end

  after do
    Rack::Attack.cache.store = @original_store
  end

  def request_password_reset(path, times, email: 'alvo@example.com')
    times.times { post path, params: { user: { email: email } } }
  end

  def attempt_login(path, times, credentials: 'alvo@example.com')
    times.times { post path, params: { user: { credentials: credentials, password: 'errada' } } }
  end

  def attempt_login_json(path, times, credentials: 'alvo@example.com')
    body = { user: { credentials: credentials, password: 'errada' } }.to_json
    times.times { post path, params: body, headers: { 'CONTENT_TYPE' => 'application/json' } }
  end

  context 'with password reset' do
    %w[/usuarios/senha /users/password /usuarios/senha.html].each do |path|
      it "throttles #{path} by email after 5 per minute" do
        request_password_reset(path, 6)

        expect(response).to have_http_status(:too_many_requests)
      end
    end

    it 'does not throttle under the limit' do
      request_password_reset('/usuarios/senha', 5)

      expect(response).not_to have_http_status(:too_many_requests)
    end

    it 'answers the throttled request with a page in Portuguese' do
      request_password_reset('/usuarios/senha', 6)

      expect(response.content_type).to eq('text/html')
      expect(response.body).to include(I18n.t('rack_attack.throttled'))
      expect(response.headers['Retry-After'].to_i).to be_between(1, 60)
    end
  end

  context 'with password reset from a shared IP' do
    it 'does not throttle many users of the same school asking once each' do
      30.times { |index| request_password_reset('/usuarios/senha', 1, email: "professor#{index}@example.com") }

      expect(response).not_to have_http_status(:too_many_requests)
    end

    it 'throttles by IP after 30 requests per minute' do
      31.times { |index| request_password_reset('/usuarios/senha', 1, email: "professor#{index}@example.com") }

      expect(response).to have_http_status(:too_many_requests)
    end

    it 'counts emails regardless of case and surrounding spaces' do
      request_password_reset('/usuarios/senha', 5, email: 'Alvo@Example.com ')
      request_password_reset('/usuarios/senha', 1)

      expect(response).to have_http_status(:too_many_requests)
    end
  end

  context 'with login' do
    %w[/usuarios/logar /users/sign_in /usuarios/logar.html].each do |path|
      it "throttles #{path} by credential after 10 per minute" do
        attempt_login(path, 11)

        expect(response).to have_http_status(:too_many_requests)
      end
    end

    it 'does not throttle under the limit' do
      attempt_login('/usuarios/logar', 10)

      expect(response).not_to have_http_status(:too_many_requests)
    end

    it 'counts credentials regardless of case and surrounding spaces' do
      attempt_login('/usuarios/logar', 10, credentials: 'Alvo@Example.com ')
      attempt_login('/usuarios/logar', 1)

      expect(response).to have_http_status(:too_many_requests)
    end

    it 'does not share the counter between credentials' do
      attempt_login('/usuarios/logar', 10)
      attempt_login('/usuarios/logar', 1, credentials: 'outro@example.com')

      expect(response).not_to have_http_status(:too_many_requests)
    end
  end

  context 'with login through a JSON body' do
    it 'throttles by credential after 10 per minute' do
      attempt_login_json('/usuarios/logar', 11)

      expect(response).to have_http_status(:too_many_requests)
    end

    it 'shares the counter with a form body of the same credential' do
      attempt_login('/usuarios/logar', 10)
      attempt_login_json('/usuarios/logar', 1)

      expect(response).to have_http_status(:too_many_requests)
    end
  end

  context 'with login in more than one entity' do
    it 'does not share the counter between entities with the same credential' do
      host! 'rede-a.host'
      attempt_login('/usuarios/logar', 10, credentials: 'admin')
      host! 'rede-b.host'
      attempt_login('/usuarios/logar', 1, credentials: 'admin')

      expect(response).not_to have_http_status(:too_many_requests)
    end
  end
end
