require 'rails_helper'

RSpec.describe StudentEnrollmentClassroom, type: :model do
  describe '#active_on_date?' do
    let(:date) { Date.new(2026, 6, 1) }

    context 'when joined on or before the date and has not left' do
      it 'returns true' do
        enrollment = described_class.new(joined_at: '2026-01-01', left_at: '')

        expect(enrollment.active_on_date?(date)).to eq(true)
      end
    end

    context 'when joined on or before the date and left after the date' do
      it 'returns true' do
        enrollment = described_class.new(joined_at: '2026-01-01', left_at: '2026-12-01')

        expect(enrollment.active_on_date?(date)).to eq(true)
      end
    end

    context 'when joined after the date' do
      it 'returns false' do
        enrollment = described_class.new(joined_at: '2026-07-01', left_at: '')

        expect(enrollment.active_on_date?(date)).to eq(false)
      end
    end

    context 'when left on or before the date' do
      it 'returns false' do
        enrollment = described_class.new(joined_at: '2026-01-01', left_at: '2026-03-01')

        expect(enrollment.active_on_date?(date)).to eq(false)
      end
    end

    context 'when left exactly on the date' do
      it 'returns false' do
        enrollment = described_class.new(joined_at: '2026-01-01', left_at: '2026-06-01')

        expect(enrollment.active_on_date?(date)).to eq(false)
      end
    end
  end

  describe 'api_code uniqueness' do
    # A sincronização busca a enturmação por api_code com with_discarded: uma linha descartada
    # também ocupa o código.
    it 'rejects a second row for the same api_code even when the first one is discarded' do
      create(:student_enrollment_classroom, api_code: '245671', discarded_at: Time.current)

      expect { create(:student_enrollment_classroom, api_code: '245671', left_at: '2025-03-24') }
        .to raise_error(ActiveRecord::RecordNotUnique, /index_student_enrollment_classrooms_on_api_code_unique/)
    end

    # A sincronização nunca grava api_code vazio: as linhas com código vazio não são cópias de uma
    # mesma enturmação e ficam fora do índice único.
    it 'accepts more than one row with a blank api_code' do
      first = create(:student_enrollment_classroom, api_code: '')
      second = create(:student_enrollment_classroom, api_code: '')
      third = create(:student_enrollment_classroom, api_code: '  ')
      fourth = create(:student_enrollment_classroom, api_code: '  ')

      expect(described_class.with_discarded.where(id: [first, second, third, fourth].map(&:id)).count).to eq(4)
      expect(first.student_enrollment.student_id).not_to eq(second.student_enrollment.student_id)
    end
  end
end
