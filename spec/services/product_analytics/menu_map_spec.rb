# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ProductAnalytics::MenuMap, type: :service do
  it 'maps the entry action of a menu item to its top level menu' do
    expect(described_class.module_for('daily_frequencies', 'new')).to eq('frequencies_menu')
    expect(described_class.module_for('discipline_lesson_plans', 'index')).to eq('lesson_plans_menu')
  end

  it 'maps an item whose entry action is edit' do
    expect(described_class.module_for('general_configurations', 'edit')).to eq('administrative')
  end

  it 'does not map the other actions of a menu item' do
    expect(described_class.module_for('daily_frequencies', 'edit_multiple')).to be_nil
    expect(described_class.module_for('discipline_lesson_plans', 'show')).to be_nil
  end

  it 'does not map a screen that is not in the menu' do
    expect(described_class.module_for('accounts', 'update')).to be_nil
  end

  context 'when a menu item has a path that is not a route' do
    let(:menu) do
      [
        { 'menu' => { 'type' => 'broken_menu', 'path' => 'route_that_does_not_exist_path' } },
        { 'menu' => { 'type' => 'frequencies_menu', 'path' => 'new_daily_frequency_path' } }
      ]
    end

    # O mapa é memoizado na classe: o do menu real volta depois do exemplo
    around do |example|
      memoized = described_class.instance_variable_get(:@entry_points)
      described_class.instance_variable_set(:@entry_points, nil)
      example.run
    ensure
      described_class.instance_variable_set(:@entry_points, memoized)
    end

    it 'leaves the item out, logs which one and keeps the others' do
      allow(described_class).to receive(:menu_in_use).and_return(menu)
      allow(Rails.logger).to receive(:warn)

      expect(described_class.module_for('daily_frequencies', 'new')).to eq('frequencies_menu')
      expect(described_class.entry_points.values).not_to include('broken_menu')
      expect(Rails.logger).to have_received(:warn).with(/route_that_does_not_exist_path/)
    end
  end
end
