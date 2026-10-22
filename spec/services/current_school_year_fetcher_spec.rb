require 'rails_helper'

RSpec.describe CurrentSchoolYearFetcher, type: :service do
  let(:unity) { create(:unity) }

  describe '#fetch' do
    it 'returns the year of the latest unity calendar' do
      create(:school_calendar, unity: unity, year: 2016)
      create(:school_calendar, unity: unity, year: 2017)
      create(:school_calendar, year: 2018)

      expect(described_class.new(unity).fetch).to eq(2017)
    end

    it 'returns the year of the classroom calendar' do
      calendar = create(:school_calendar, unity: unity, year: 2016)
      create(:school_calendar, unity: unity, year: 2017)
      classroom = create(:classroom, unity: unity, year: 2016)
      create(:school_calendar_classroom, classroom: classroom, school_calendar: calendar)

      expect(described_class.new(unity, classroom).fetch).to eq(2016)
    end

    it 'returns nil when the unity has no calendar' do
      create(:school_calendar, year: 2017)

      expect(described_class.new(unity).fetch).to be_nil
    end
  end
end
