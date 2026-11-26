# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CurrentProfile, type: :service do
  describe '#last_allocation' do
    let(:memory_store) { ActiveSupport::Cache::MemoryStore.new }
    let(:entity) { build(:entity, id: 10) }
    let(:other_entity) { build(:entity, id: 11) }
    let(:user) { create(:user) }
    let!(:teacher_discipline_classroom) { create(:teacher_discipline_classroom) }
    let(:classroom) { teacher_discipline_classroom.classroom }
    let(:teacher) { teacher_discipline_classroom.teacher }

    subject(:current_profile) do
      described_class.new(
        user,
        classroom: classroom,
        teacher: teacher,
        school_year: teacher_discipline_classroom.year
      )
    end

    before { allow(Rails).to receive(:cache).and_return(memory_store) }

    it 'does not reuse the allocation cached by another entity for the same classroom and teacher ids' do
      Entity.current = other_entity
      current_profile.last_allocation

      newer_link = create(:teacher_discipline_classroom, classroom: classroom, teacher: teacher)
      Entity.current = entity

      expect(current_profile.last_allocation).to eq(newer_link.cache_key)
    end
  end

  describe '#unities' do
    let(:memory_store) { ActiveSupport::Cache::MemoryStore.new }
    let(:user) { create(:user) }
    let(:unity) { create(:unity) }
    let(:user_role) { create(:user_role, user: user, unity: unity) }

    subject(:current_profile) do
      described_class.new(user, user_role: user_role, unity: unity)
    end

    before do
      Entity.current = build(:entity, id: 10)
      allow(Rails).to receive(:cache).and_return(memory_store)
    end

    it 'returns the unity even when the instance holds state that cannot be serialized' do
      # a instância da escola é compartilhada com a requisição e pode carregar estado que o Marshal não serializa
      unity.instance_variable_set(:@request_state, Class.new.new)

      expect(current_profile.unities).to eq([unity])
    end
  end
end
