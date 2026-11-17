# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ProductAnalytics::LoginTracker, type: :service do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user) }

  around do |example|
    entity.using_connection { example.run }
  end

  before { allow(ProductAnalytics).to receive(:track) }

  def warden(strategy: nil, env: {})
    instance_double(Warden::Proxy, env: env, winning_strategy: strategy && double(key: strategy))
  end

  {
    database_authenticatable: 'senha',
    rememberable: 'lembrar_me',
    nil => 'senha'
  }.each do |strategy, login_method|
    it "tracks the login with the #{strategy.inspect} strategy as #{login_method}" do
      described_class.call(user, warden(strategy: strategy))

      expect(ProductAnalytics).to have_received(:track).with(
        'login_realizado', user: user, entity: entity, metodo: login_method
      )
    end
  end

  it 'tracks the OmniAuth callback as sso' do
    described_class.call(user, warden(env: { 'omniauth.auth' => { 'info' => {} } }))

    expect(ProductAnalytics).to have_received(:track).with(
      'login_realizado', user: user, entity: entity, metodo: 'sso'
    )
  end
end
