require 'rails_helper'

RSpec.describe DisciplinesExpandingGrouperQuery, type: :query do
  let(:knowledge_area) { create(:knowledge_area, group_descriptors: true) }
  let(:grouper) do
    create(:discipline, knowledge_area: knowledge_area, grouper: true, descriptor: false,
                        api_code: "grouper:#{knowledge_area.id}")
  end
  let(:real_discipline) { create(:discipline, knowledge_area: knowledge_area, descriptor: true) }
  let(:other_real_discipline) { create(:discipline, knowledge_area: knowledge_area, descriptor: true) }
  let!(:discipline_of_another_area) { create(:discipline) }

  before do
    grouper
    real_discipline
    other_real_discipline
  end

  describe '#ids' do
    it 'expands the grouper id to the grouper and the real disciplines of the area' do
      expect(described_class.new(grouper.id).ids).to match_array(
        [grouper.id, real_discipline.id, other_real_discipline.id]
      )
      expect(described_class.new(grouper.id).ids).to_not include(discipline_of_another_area.id)
    end

    it 'does not expand the id of a real discipline' do
      expect(described_class.new(real_discipline.id).ids).to eq([real_discipline.id])
    end

    it 'is empty when the id is nil' do
      expect(described_class.new(nil).ids).to eq([])
    end
  end
end
