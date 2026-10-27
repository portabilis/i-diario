require 'rails_helper'

RSpec.describe DailyFrequencyHelper, type: :helper do
  let!(:school_calendar) { create(:school_calendar, :with_one_step) }
  let!(:discipline) { create(:discipline) }
  let!(:teacher) { create(:teacher) }
  let!(:classroom) {
    create(
      :classroom,
      :with_classroom_trimester_steps,
      school_calendar: school_calendar,
      unity: school_calendar.unity
    )
  }
  let!(:teacher_discipline_classroom) {
    create(
      :teacher_discipline_classroom,
      classroom: classroom,
      discipline: discipline,
      teacher: teacher,
      )
  }

  let!(:daily_frequencies) {
    create_list(
      :daily_frequency,
      1,
      classroom: classroom,
      discipline: discipline
    )
  }

  describe '#params_for_print_month' do
    context '#when params are correct' do
      it 'returns hash with correct params' do
        daily_frequency = daily_frequencies[0]
        result = {
            unity_id: school_calendar.unity.id,
            classroom_id: classroom.id,
            discipline_id: discipline.id,
            class_numbers: '1,2',
            start_at: l(daily_frequency.frequency_date.at_beginning_of_month),
            end_at: l(daily_frequency.frequency_date.end_of_month),
            school_calendar_year: classroom.year,
            current_teacher_id: teacher.id,
            period: daily_frequency.period
        }
        helper.instance_variable_set(:@number_of_classes, 2)
        allow(helper).to receive(:current_teacher).and_return(teacher)
        expect(helper.params_for_print_month(daily_frequencies)).to eq(result)
      end
    end

  end

  describe '#params_for_print_step' do
    before do
      helper.instance_variable_set(:@number_of_classes, 2)
      allow(helper).to receive(:current_teacher).and_return(teacher)
    end

    context 'when the frequency date belongs to a step' do
      it 'returns hash with the step period' do
        daily_frequency = daily_frequencies[0]
        step = StepsFetcher.new(classroom).step_by_date(daily_frequency.frequency_date)
        result = {
          unity_id: school_calendar.unity.id,
          classroom_id: classroom.id,
          discipline_id: discipline.id,
          class_numbers: '1,2',
          start_at: l(step.start_at),
          end_at: l(step.end_at),
          school_calendar_year: classroom.year,
          current_teacher_id: teacher.id,
          period: daily_frequency.period
        }
        expect(helper.params_for_print_step(daily_frequencies)).to eq(result)
      end
    end

    context 'when the frequency date does not belong to any step' do
      it 'returns nil' do
        # 25/03 fica no vazio entre o primeiro trimestre (até 20/03) e o segundo (a partir de 10/04)
        daily_frequency = build(
          :daily_frequency,
          classroom: classroom,
          discipline: discipline,
          frequency_date: Date.new(classroom.year, 3, 25)
        )

        expect(helper.params_for_print_step([daily_frequency])).to be_nil
      end
    end

    context 'when the classroom unity has no school calendar for the year' do
      it 'returns nil' do
        classroom_without_calendar = create(:classroom)
        daily_frequency = build(
          :daily_frequency,
          classroom: classroom_without_calendar,
          discipline: discipline
        )

        expect(helper.params_for_print_step([daily_frequency])).to be_nil
      end
    end
  end

end
