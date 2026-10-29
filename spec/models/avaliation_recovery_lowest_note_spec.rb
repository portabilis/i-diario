require 'rails_helper'

RSpec.describe AvaliationRecoveryLowestNote, type: :model do
  describe 'associations' do
    it { expect(subject).to belong_to(:recovery_diary_record) }
  end

  describe 'validations' do
    #
  end

  describe '.by_recorded_at' do
    let!(:lowest_note) { create(:avaliation_recovery_lowest_note) }

    it 'returns records recorded on the date sent by the filter form' do
      recorded_at = lowest_note.recorded_at.strftime('%d/%m/%Y')

      expect(described_class.by_recorded_at(recorded_at)).to include(lowest_note)
    end

    it 'does not return records recorded on another date' do
      other_date = (lowest_note.recorded_at + 1.day).strftime('%d/%m/%Y')

      expect(described_class.by_recorded_at(other_date)).not_to include(lowest_note)
    end

    it 'accepts a day greater than 12 in the filter format' do
      recorded_at = lowest_note.recorded_at.strftime('13/10/%Y')

      expect { described_class.by_recorded_at(recorded_at).to_a }.not_to raise_error
    end

    it 'returns no records when the date is invalid' do
      ['31/02/2026', 'abc'].each do |invalid_date|
        expect(described_class.by_recorded_at(invalid_date).to_a).to be_empty
      end
    end
  end
end
