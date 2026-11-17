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
end
