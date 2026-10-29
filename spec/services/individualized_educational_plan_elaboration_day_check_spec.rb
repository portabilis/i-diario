require 'rails_helper'

RSpec.describe IndividualizedEducationalPlanElaborationDayCheck, type: :service do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around(:each) { |example| entity.using_connection { example.run } }

  let(:classroom) { create(:classroom) }
  # Relativa ao relógio da suíte (Timecop em config/environments/test.rb): uma data não futura,
  # para exercitar o calendário sem esbarrar na regra de data futura.
  let(:date) { Date.current - 1 }

  it 'returns nil when the date is blank' do
    expect(described_class.error_for(classroom, nil)).to be_nil
  end

  it 'returns nil when the classroom is blank' do
    expect(described_class.error_for(nil, date)).to be_nil
  end

  it 'returns nil when there is no calendar (does not block)' do
    expect(described_class.error_for(classroom, date)).to be_nil
  end

  # Barrada antes do calendário: o ano seguinte costuma não ter calendário, e era por aí que passava.
  it 'reports a future date without consulting the calendar' do
    expect(CurrentSchoolCalendarFetcher).not_to receive(:new)

    expect(described_class.error_for(classroom, Date.current + 1))
      .to eq(I18n.t('errors.messages.not_in_future'))
  end

  it 'reports a future date even without a classroom' do
    expect(described_class.error_for(nil, Date.current + 1)).to eq(I18n.t('errors.messages.not_in_future'))
  end

  it 'does not report today as a future date' do
    expect(described_class.error_for(classroom, Date.current)).to be_nil
  end

  # Sem isto, a data cairia no calendário daquele ano e voltaria "deve ser um dia letivo".
  it 'reports a past date from another school year without consulting the calendar' do
    expect(CurrentSchoolCalendarFetcher).not_to receive(:new)

    expect(described_class.error_for(classroom, Date.new(Date.current.year - 1, 6, 3), year: Date.current.year))
      .to eq(I18n.t(described_class::NOT_IN_PLAN_YEAR_KEY, year: Date.current.year))
  end

  it 'reports the future date first when the date is also from another year' do
    expect(described_class.error_for(classroom, Date.new(Date.current.year + 1, 1, 15), year: Date.current.year))
      .to eq(I18n.t('errors.messages.not_in_future'))
  end

  it 'skips the school year rule when no year is given' do
    expect(described_class.error_for(classroom, Date.new(Date.current.year - 1, 6, 3))).to be_nil
  end

  # Calendário real da unidade, exercitando o CurrentSchoolCalendarFetcher, o day_allows_entry? e a
  # busca da etapa pela data de lançamento de ponta a ponta.
  context 'with a calendar' do
    let(:classroom) { create(:classroom) }
    let(:blocked_day) { Date.current - 1 }
    let!(:classroom_grade) { create(:classrooms_grade, classroom: classroom) }
    let(:calendar_steps) { :with_one_step }
    let!(:calendar) do
      create(:school_calendar, calendar_steps, unity: classroom.unity, year: Date.current.year)
    end

    it 'returns nil when the date is a school day' do
      expect(described_class.error_for(classroom, date)).to be_nil
    end

    context 'when the date is before the first step' do
      let(:calendar_steps) { :with_trimester_steps }

      it 'reports "not between steps"' do
        expect(described_class.error_for(classroom, Date.new(Date.current.year, 1, 5)))
          .to eq(I18n.t('errors.messages.is_not_between_steps'))
      end
    end

    it 'reports the error for a day blocked by a non-school event' do
      create(:school_calendar_event, school_calendar: calendar,
                                     start_date: blocked_day, end_date: blocked_day,
                                     classroom: classroom, course: classroom_grade.grade.course,
                                     grade: classroom_grade.grade, coverage: 'by_classroom',
                                     event_type: EventTypes::NO_SCHOOL)

      expect(described_class.error_for(classroom, blocked_day))
        .to eq(I18n.t('errors.messages.not_school_calendar_day'))
    end
  end
end
