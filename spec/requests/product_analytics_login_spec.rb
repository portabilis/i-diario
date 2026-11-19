# frozen_string_literal: true

require 'rails_helper'

# Login de verdade, pela pilha inteira do Devise e do Warden: o callback de autenticação roda com a
# estratégia real e não pode atrapalhar a entrada do usuário.
RSpec.describe 'Login tracked by product analytics', type: :request do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:password) { '12345678' }
  let(:user) do
    create(:user, :with_user_role_teacher, admin: false, password: password, password_confirmation: password)
  end

  around do |example|
    entity.using_connection { example.run }
  end

  before do
    allow(ProductAnalytics).to receive(:track)
    host! 'test.host'
  end

  def log_in(with_password)
    post user_session_path(locale: 'pt-BR'), params: { user: { credentials: user.email, password: with_password } }
  end

  it 'signs the user in and tracks the password login' do
    log_in(password)

    expect(response).to redirect_to(root_path)
    expect(flash[:alert]).to be_nil
    expect(ProductAnalytics).to have_received(:track).with(
      'login_realizado', user: user, entity: entity, metodo: 'senha'
    )
  end

  it 'does not track a failed login' do
    log_in('senha-errada')

    expect(ProductAnalytics).not_to have_received(:track).with('login_realizado', any_args)
  end

  # A senha redefinida entra pelo sign_in direto do Devise, que não chama o callback de autenticação
  describe 'sign in after resetting the password' do
    let(:new_password) { 'NovaSenha@2026' }

    def reset_password(token)
      put user_password_path(locale: 'pt-BR'), params: {
        user: { reset_password_token: token, password: new_password, password_confirmation: new_password }
      }
    end

    it 'signs the user in and tracks the login once, as redefinicao_de_senha' do
      token = user.send(:set_reset_password_token)

      reset_password(token)

      expect(response).to redirect_to(root_path)
      expect(ProductAnalytics).to have_received(:track).once.with(
        'login_realizado', user: user, entity: entity, metodo: 'redefinicao_de_senha'
      )
    end

    it 'does not track a reset with an invalid token' do
      reset_password('token-invalido')

      expect(ProductAnalytics).not_to have_received(:track).with('login_realizado', any_args)
    end
  end
end
