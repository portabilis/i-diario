require 'rails_helper'

RSpec.describe Avaliation, type: :model do
  let(:classroom) { create(:classroom, :with_classroom_semester_steps) }
  let(:step) { classroom.calendar.classroom_steps.first }

  subject do
    build(
      :avaliation,
      :with_teacher_discipline_classroom
    )
  end

  describe 'attributes' do
    it { expect(subject).to respond_to(:weight) }
    it { expect(subject).to respond_to(:observations) }
  end

  describe 'associations' do
    it { expect(subject).to belong_to(:classroom) }
    it { expect(subject).to belong_to(:discipline) }
    it { expect(subject).to belong_to(:school_calendar) }
    it { expect(subject).to belong_to(:test_setting) }
    it { expect(subject).to belong_to(:test_setting_test) }
  end

  describe 'validations' do
    it { expect(subject).to validate_presence_of(:classroom) }
    it { expect(subject).to validate_presence_of(:discipline) }
    it { expect(subject).to validate_presence_of(:school_calendar) }
    it { expect(subject).to validate_presence_of(:test_setting) }
    it { expect(subject).to validate_presence_of(:test_date) }
    it { expect(subject).to validate_school_calendar_day_of(:test_date) }

    # Configuração por etapa confere o dia letivo no calendário; sem calendário, quem acusa é a presença.
    it 'reports the missing school calendar when the test setting is by school term' do
      subject.test_setting = create(
        :test_setting,
        exam_setting_type: ExamSettingTypes::BY_SCHOOL_TERM,
        school_term_type_step: create(:school_term_type_step, school_term_type: create(:school_term_type),
                                                              step_number: 1)
      )
      subject.school_calendar = nil

      expect(subject).not_to be_valid
      expect(subject.errors[:school_calendar]).to eq(['não pode ficar em branco'])
    end

    context 'when classroom present' do
      let(:exam_rule) { create(:exam_rule, score_type: ScoreTypes::CONCEPT) }
      let(:classroom_with_concept_score_type) { build(:classroom, :score_type_concept, exam_rule: exam_rule) }

      subject do
        build(
          :avaliation,
          :with_teacher_discipline_classroom,
          classroom: classroom_with_concept_score_type
        )
      end

      it 'should validate that classroom score type is numeric' do
        expect(subject).to_not be_valid
        expect(subject.errors.messages[:classroom]).to include('o tipo de nota da regra de avaliação não é numérica')
      end
    end

    context 'when configuration with sum calculation type' do
      let(:test_setting_with_sum_calculation_type) { create(:test_setting_with_sum_calculation_type) }

      subject do
        build(
          :avaliation,
          :with_teacher_discipline_classroom,
          classroom: classroom,
          test_date: Date.current,
          test_setting: test_setting_with_sum_calculation_type
        )
      end

      it { expect(subject).to validate_presence_of(:test_setting_test) }

      it 'should validate that test_setting_test is unique per step/classroom/discipline' do
        another_avaliation = create(
          :avaliation,
          test_date: subject.test_date,
          discipline: subject.discipline,
          classroom: subject.classroom,
          test_setting: subject.test_setting,
          test_setting_test: subject.test_setting.tests.first,
          grade_ids: subject.grade_ids,
          teacher_id: subject.teacher_id
        )
        subject.test_setting_test = another_avaliation.test_setting_test

        expect(subject).to_not be_valid
        expect(subject.errors[:test_setting_test]).to include('deve ser única por etapa')
      end
    end

    context 'when configuration with sum calculation type that allow break up' do
      let(:test_setting_with_sum_calculation_type_that_allow_break_up) {
        create(:test_setting_with_sum_calculation_type_that_allow_break_up)
      }

      subject do
        build(
          :avaliation,
          :with_teacher_discipline_classroom,
          classroom: classroom,
          test_date: Date.current,
          test_setting: test_setting_with_sum_calculation_type_that_allow_break_up,
          test_setting_test: test_setting_with_sum_calculation_type_that_allow_break_up.tests.first
        )
      end

      it { expect(subject).to validate_presence_of(:description) }
      it { expect(subject).to validate_presence_of(:weight) }

      it 'should not validate that test_setting_test is unique per step/classroom/discipline' do
        another_avaliation = create(
          :avaliation,
          classroom: subject.classroom,
          discipline: subject.discipline,
          test_date: subject.test_date + 1,
          test_setting: subject.test_setting,
          test_setting_test: subject.test_setting.tests.first,
          teacher_id: subject.teacher_id,
          weight: 5
        )
        subject.weight = 5
        subject.test_setting_test = another_avaliation.test_setting_test

        expect(subject).to be_valid
        expect(subject.errors[:test_setting_test].any?).to be(false)
      end

      it 'should validate that weight is less than or equal to test_setting_test.weight' do
        subject.weight = subject.test_setting_test.weight + 1

        expect(subject).to_not be_valid
        expect(subject.errors[:weight]).to include("deve ser menor ou igual a #{subject.test_setting_test.weight}")
      end

      # Sem data não há etapa, e sem etapa não dá para somar o que já foi lançado; o teto do tipo
      # de avaliação continua valendo.
      it 'should validate that weight is less than or equal to test_setting_test.weight without test_date' do
        subject.test_date = nil
        subject.weight = subject.test_setting_test.weight + 1

        expect(subject).to_not be_valid
        expect(subject.errors[:weight]).to include("deve ser menor ou igual a #{subject.test_setting_test.weight}")
      end

      it 'should validate that weight is greater than zero without test_date' do
        subject.test_date = nil
        subject.weight = 0

        expect(subject).to_not be_valid
        expect(subject.errors[:weight]).to include('deve ser maior que 0.0')
      end

      it 'should validate that weight plus the weight of other avaliations with same test_setting_test is less than or equal to test_setting_test.weight' do
        another_avaliation = create(
          :avaliation,
          classroom: subject.classroom,
          discipline: subject.discipline,
          test_date: subject.test_date,
          test_setting: subject.test_setting,
          test_setting_test: subject.test_setting.tests.first,
          teacher_id: subject.teacher_id,
          grade_ids: subject.grade_ids,
          weight: subject.test_setting.tests.first.weight / 2
        )
        subject.test_setting_test = another_avaliation.test_setting_test
        subject.weight = another_avaliation.weight * 2

        expect(subject).to_not be_valid
        expect(subject.errors[:weight]).to include("deve ser menor ou igual a #{subject.test_setting_test.weight - another_avaliation.weight}")
      end

      it 'should validate that test_setting_test is still available' do
        another_avaliation = create(
          :avaliation,
          classroom: subject.classroom,
          discipline: subject.discipline,
          test_date: subject.test_date,
          test_setting: subject.test_setting,
          test_setting_test: subject.test_setting.tests.first,
          teacher_id: subject.teacher_id,
          grade_ids: subject.grade_ids,
          weight: subject.test_setting.tests.first.weight
        )
        subject.test_setting_test = another_avaliation.test_setting_test
        subject.weight = another_avaliation.weight

        expect(subject).to_not be_valid
        expect(subject.errors[:test_setting_test]).to include('já foram criadas avaliações que atingiram o peso limite para este tipo de avaliação')
        expect(subject.errors[:weight].any?).to be(false)
      end
    end

    context 'when configuration with arithmetic calculation type' do
      let(:test_setting_with_arithmetic_calculation_type) {
        create(:test_setting, average_calculation_type: AverageCalculationTypes::ARITHMETIC)
      }

      subject do
        build(
          :avaliation,
          :with_teacher_discipline_classroom,
          test_setting: test_setting_with_arithmetic_calculation_type
        )
      end

      it { expect(subject).to validate_presence_of(:description) }
    end

    # Criar a avaliação sem preencher a data quebrava com NoMethodError em vez de
    # apontar o campo obrigatório. Neste cenário é o tipo de cálculo por soma que aciona
    # a validação que consulta a etapa a partir da data.
    context 'when test_date is blank' do
      let(:test_setting_with_sum_calculation_type) { create(:test_setting_with_sum_calculation_type) }

      subject do
        build(
          :avaliation,
          :with_teacher_discipline_classroom,
          classroom: classroom,
          test_date: nil,
          test_setting: test_setting_with_sum_calculation_type
        )
      end

      it 'adds a validation error instead of raising NoMethodError' do
        expect { subject.valid? }.not_to raise_error

        expect(subject.errors[:test_date]).to include(I18n.t('errors.messages.blank'))
      end
    end

    # O limite vale para cadastro novo e para a descrição editada. A avaliação antiga com texto
    # longo continua salvando quando o professor mexe só em data, peso ou notas.
    describe 'description length' do
      let(:too_long_message) do
        'deve ter no máximo 80 caracteres. Use o campo Observações para textos longos'
      end

      it 'adds an error when a new avaliation exceeds the maximum length' do
        avaliation = build(:avaliation, :with_teacher_discipline_classroom, description: 'a' * 81)

        avaliation.valid?

        expect(avaliation.errors[:description]).to include(too_long_message)
      end

      it 'accepts a new avaliation with a description exactly on the maximum length' do
        avaliation = build(:avaliation, :with_teacher_discipline_classroom,
                           description: 'a' * Avaliation::DESCRIPTION_MAX_LENGTH)

        avaliation.valid?

        expect(avaliation.errors[:description]).to be_empty
      end

      it 'keeps a persisted avaliation over the limit valid when the description is not edited' do
        avaliation = create(:avaliation, :with_teacher_discipline_classroom)
        avaliation.update_column(:description, 'a' * 81)
        avaliation.not_validate_columns = true

        avaliation.observations = 'Observação nova'
        avaliation.valid?

        expect(avaliation.errors[:description]).to be_empty
      end

      it 'adds an error when the description of a persisted avaliation is edited beyond the limit' do
        avaliation = create(:avaliation, :with_teacher_discipline_classroom)
        avaliation.update_column(:description, 'a' * 81)
        avaliation.not_validate_columns = true

        avaliation.description = 'b' * 81
        avaliation.valid?

        expect(avaliation.errors[:description]).to include(too_long_message)
      end

      it 'does not enforce the limit when the description is not a field of the form' do
        # Soma sem desmembramento: a Descrição não é o título da coluna nem é exigida, e o campo
        # fica oculto no formulário. O valor escondido ainda vai no submit, então recusá-lo
        # devolveria a tela sem nenhuma mensagem visível.
        sum_test_setting = create(:test_setting_with_sum_calculation_type)
        avaliation = build(:avaliation, :with_teacher_discipline_classroom,
                           test_setting: sum_test_setting,
                           test_setting_test: sum_test_setting.tests.first,
                           description: 'a' * 81)

        avaliation.valid?

        expect(avaliation.errors[:description]).to be_empty
      end

      it 'enforces the limit when the sum calculation allows breaking up' do
        breakable_test_setting = create(:test_setting_with_sum_calculation_type_that_allow_break_up)
        avaliation = build(:avaliation, :with_teacher_discipline_classroom,
                           test_setting: breakable_test_setting,
                           test_setting_test: breakable_test_setting.tests.first,
                           description: 'a' * 81)

        avaliation.valid?

        expect(avaliation.errors[:description]).to include(too_long_message)
      end

      describe '#description_length_enforced?' do
        it 'is true for a new avaliation' do
          expect(build(:avaliation)).to be_description_length_enforced
        end

        it 'is true only after the description of a persisted avaliation changes' do
          avaliation = create(:avaliation, :with_teacher_discipline_classroom)

          expect(avaliation).not_to be_description_length_enforced

          avaliation.description = 'Descrição alterada'

          expect(avaliation).to be_description_length_enforced
        end
      end

      describe '#description_over_max_length?' do
        it 'is true only when the stored description exceeds the maximum length' do
          avaliation = build(:avaliation, :with_teacher_discipline_classroom,
                             description: 'a' * Avaliation::DESCRIPTION_MAX_LENGTH)

          expect(avaliation.description_over_max_length?).to be(false)

          avaliation.description = 'a' * (Avaliation::DESCRIPTION_MAX_LENGTH + 1)

          expect(avaliation.description_over_max_length?).to be(true)
        end
      end

      describe '#saved_description_over_limit_warning?' do
        let(:avaliation) { create(:avaliation, :with_teacher_discipline_classroom) }

        it 'is true for a persisted avaliation whose stored description exceeds the limit' do
          avaliation.update_column(:description, 'a' * 81)

          expect(avaliation).to be_saved_description_over_limit_warning
        end

        it 'is false when only the submitted description exceeds the limit' do
          avaliation.description = 'a' * 81

          expect(avaliation).not_to be_saved_description_over_limit_warning
        end

        it 'is false for a new avaliation' do
          expect(build(:avaliation, description: 'a' * 81)).not_to be_saved_description_over_limit_warning
        end

        it 'is false when the description is not a field of the form' do
          sum_test_setting = create(:test_setting_with_sum_calculation_type)
          avaliation.update_columns(test_setting_id: sum_test_setting.id,
                                    test_setting_test_id: sum_test_setting.tests.first.id,
                                    description: 'a' * 81)
          avaliation.reload

          expect(avaliation).not_to be_saved_description_over_limit_warning
        end
      end

      describe '#dismiss_description_length_error' do
        it 'removes the too_long message that the field counter already shows' do
          avaliation = build(:avaliation, :with_teacher_discipline_classroom, description: 'a' * 81)
          avaliation.valid?

          avaliation.dismiss_description_length_error

          expect(avaliation.errors[:description]).to be_empty
        end

        it 'keeps the blank description error on a record within the limit' do
          avaliation = build(:avaliation, :with_teacher_discipline_classroom, description: '')
          avaliation.valid?

          avaliation.dismiss_description_length_error

          expect(avaliation.errors[:description]).to include('não pode ficar em branco')
        end
      end
    end
  end
end
