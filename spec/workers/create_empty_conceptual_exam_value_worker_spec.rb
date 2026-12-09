require 'rails_helper'

RSpec.describe CreateEmptyConceptualExamValueWorker, type: :worker do
  describe '.lock_args' do
    it 'locks by entity, classroom, grade and discipline' do
      expect(described_class.lock_args([1, 2, 3, 4, 5])).to eq([1, 2, 4, 5])
    end

    it 'gives jobs of different teachers the same lock digest' do
      digests = [3, 30].map do |teacher_id|
        item = { 'class' => described_class.name, 'queue' => 'low', 'args' => [1, 2, teacher_id, 4, 5] }

        SidekiqUniqueJobs::Job.add_digest(item)['lock_digest']
      end

      expect(digests.uniq.size).to eq(1)
    end
  end
end
