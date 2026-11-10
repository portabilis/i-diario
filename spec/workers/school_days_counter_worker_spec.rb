# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SchoolDaysCounterWorker, type: :worker do
  let(:entity) { Entity.find_by_domain('test.host') }
  let(:year) { Date.current.year }
  let(:no_school_date) { Date.new(year, 3, 1).next_week(:monday) }
  let(:unity) { create(:unity) }
  let(:other_unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity, year: year) }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    create(
      :school_calendar_event,
      school_calendar: school_calendar,
      event_type: EventTypes::NO_SCHOOL,
      coverage: EventCoverageType::BY_UNITY,
      start_date: no_school_date,
      end_date: no_school_date
    )

    create(:unity_school_day, unity: unity, school_day: no_school_date)
    create(:unity_school_day, unity: other_unity, school_day: no_school_date)
  end

  describe '#perform' do
    it 'removes the date that is no longer a school day from the recalculated unity' do
      described_class.new.perform(entity.id, school_calendar.id)

      expect(UnitySchoolDay.by_unity_id(unity.id).where(school_day: no_school_date)).not_to exist
    end

    it 'keeps the school day of the same date in other unities' do
      described_class.new.perform(entity.id, school_calendar.id)

      expect(UnitySchoolDay.by_unity_id(other_unity.id).where(school_day: no_school_date)).to exist
    end

    it 'creates the school days of the recalculated unity' do
      described_class.new.perform(entity.id, school_calendar.id)

      expect(UnitySchoolDay.by_unity_id(unity.id).where(school_day: no_school_date + 1)).to exist
    end
  end
end
