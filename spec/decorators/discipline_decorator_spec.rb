require 'rails_helper'

RSpec.describe DisciplineDecorator, type: :decorator do
  # O exemplo de decorator instancia `described_class.new(component)`; este expõe só métodos de classe
  subject(:decorator) { described_class }

  describe '.data_for_select2' do
    let(:knowledge_area) { build_stubbed(:knowledge_area, group_descriptors: true) }
    let(:discipline) { build_stubbed(:discipline, knowledge_area: knowledge_area, description: 'Matemática') }

    it 'labels the discipline with its own description' do
      data = described_class.data_for_select2([discipline])

      expect(data.map(&:text)).to eq(['Matemática'])
      expect(data.first.id).to eq(discipline.id)
    end

    it 'appends the record discipline when it is not in the list' do
      other_discipline = build_stubbed(:discipline, description: 'Português')

      data = described_class.data_for_select2([discipline], other_discipline)

      expect(data.map(&:text)).to eq(%w[Matemática Português])
    end

    it 'does not duplicate the record discipline when it is already in the list' do
      data = described_class.data_for_select2([discipline], discipline)

      expect(data.map(&:id)).to eq([discipline.id])
    end
  end
end
