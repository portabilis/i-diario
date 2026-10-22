require 'rails_helper'
require 'enumerate_it'

RSpec.describe ScoreRounder, type: :service do
  let(:unity) { create(:unity) }
  let(:grade) { create(:grade) }
  let(:classroom) { create(:classroom, year: 2017, unity: unity, grades: [grade]) }
  let(:exact_decimal_place) { nil }
  let(:action) { RoundingTableAction::NONE }

  subject do
    ScoreRounder.new(classroom, RoundedAvaliations::NUMERICAL_EXAM)
  end

  # A tabela só é válida com as dez casas decimais na mesma ação ou todas sem ação (NONE).
  def create_custom_rounding_table(year: 2017, unities: [unity], grades: [grade],
                                   rounded_avaliations: '{numerical_exam}')
    table = build(
      :custom_rounding_table,
      year: year,
      unities: unities,
      grades: grades,
      rounded_avaliations: rounded_avaliations
    )

    ('0'..'9').each do |label|
      table.custom_rounding_table_values.build(
        label: label,
        action: action,
        exact_decimal_place: exact_decimal_place
      )
    end

    table.save!
    table
  end

  describe '#round' do
    context 'when the classroom has a custom rounding table' do
      before { create_custom_rounding_table }

      context 'when there is no rounding action' do
        it 'returns the score truncated' do
          expect(subject.round(8.555)).to be(8.5)
        end

        it 'returns zero for zero' do
          expect(subject.round(0.0)).to be(0.0)
        end
      end

      context 'when rounding is below' do
        let(:action) { RoundingTableAction::BELOW }

        it 'rounds to below' do
          expect(subject.round(5.912)).to be(5.0)
        end
      end

      context 'when rounding is above' do
        let(:action) { RoundingTableAction::ABOVE }

        it 'rounds to above' do
          expect(subject.round(9.8)).to be(10.0)
        end

        it 'rounds a number with a zero first decimal' do
          expect(subject.round(2.08)).to be(3.0)
        end

        it 'does not round an integer score' do
          expect(subject.round(10.0)).to be(10.0)
        end

        it 'rounds a score greater than 10' do
          expect(subject.round(12.3)).to be(13.0)
        end
      end

      context 'when rounding is specific' do
        let(:action) { RoundingTableAction::SPECIFIC }
        let(:exact_decimal_place) { 5 }

        it 'rounds to the exact decimal place' do
          expect(subject.round(2.9999)).to be(2.5)
        end
      end

      it 'returns nil for a nil score' do
        expect(subject.round(nil)).to be_nil
      end
    end

    context 'when the custom rounding table does not apply to the classroom' do
      let(:action) { RoundingTableAction::ABOVE }

      it 'ignores a table of another year' do
        create_custom_rounding_table(year: 2016)

        expect(subject.round(9.8)).to be(9.8)
      end

      it 'ignores a table of another unity' do
        create_custom_rounding_table(unities: [create(:unity)])

        expect(subject.round(9.8)).to be(9.8)
      end

      it 'ignores a table of another grade' do
        create_custom_rounding_table(grades: [create(:grade)])

        expect(subject.round(9.8)).to be(9.8)
      end

      it 'ignores a table of another kind of avaliation' do
        create_custom_rounding_table(rounded_avaliations: '{school_term_recovery}')

        expect(subject.round(9.8)).to be(9.8)
      end
    end

    context 'when there is no custom rounding table' do
      it 'returns the same score truncated' do
        expect(subject.round(2.008)).to be(2.0)
        expect(subject.round(12.3)).to be(12.3)
        expect(subject.round(8.555)).to be(8.5)
        expect(subject.round(5.912)).to be(5.9)
        expect(subject.round(9.8)).to be(9.8)
      end
    end
  end
end
