require 'rails_helper'

RSpec.describe DefaultScopeOverridePreset do
  # O valor é atributo de classe do processo: restaurar o original impede que o exemplo
  # deixe um model em estado diferente do que o boot gravou para os specs seguintes.
  around do |example|
    original = DailyFrequencyStudent.default_scope_override
    example.run
    DailyFrequencyStudent.default_scope_override = original
  end

  it 'presets the override of a model that was not queried yet in the process' do
    DailyFrequencyStudent.default_scope_override = nil

    described_class.call

    expect(DailyFrequencyStudent.default_scope_override).to be(false)
  end

  it 'marks the model that redefines self.default_scope' do
    model = Class.new(ApplicationRecord) do
      self.table_name = 'unities'

      def self.default_scope
        where(nil)
      end
    end

    described_class.call

    expect(model.default_scope_override).to be(true)
  end

  it 'leaves abstract classes untouched' do
    expect { described_class.call }.not_to change(ApplicationRecord, :default_scope_override)
  end
end
