# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ProductAnalytics::LoginTracker, type: :service do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user) }

  around do |example|
    entity.using_connection { example.run }
  end

  before { allow(ProductAnalytics).to receive(:track) }

  # Estratégias reais do Devise: a API do Warden não é imitada por double.
  def warden(strategy_class: nil, env: {})
    proxy = Warden::Proxy.new(env, Warden::Manager.new(nil))
    proxy.winning_strategy = strategy_class.new(env, :user) if strategy_class
    proxy
  end

  def expect_login_method(login_method)
    expect(ProductAnalytics).to have_received(:track).with(
      'login_realizado', user: user, entity: entity, metodo: login_method
    )
  end

  it 'tracks a password login as senha' do
    described_class.call(user, warden(strategy_class: Devise::Strategies::DatabaseAuthenticatable))

    expect_login_method('senha')
  end

  it 'tracks a remembered session as lembrar_me' do
    described_class.call(user, warden(strategy_class: Devise::Strategies::Rememberable))

    expect_login_method('lembrar_me')
  end

  it 'tracks the OmniAuth callback as sso' do
    described_class.call(user, warden(env: { 'omniauth.auth' => { 'info' => {} } }))

    expect_login_method('sso')
  end

  it 'tracks the given method of a sign in without strategy' do
    described_class.call(user, metodo: 'cadastro')

    expect_login_method('cadastro')
  end

  it 'never raises into the authentication' do
    allow(ProductAnalytics).to receive(:track).and_raise(Redis::CannotConnectError)
    allow(Honeybadger).to receive(:notify)

    expect(described_class.call(user, warden)).to be_nil
    expect(Honeybadger).to have_received(:notify).with(
      an_instance_of(Redis::CannotConnectError), context: { product_analytics_event: 'login_realizado' }
    )
  end
end
