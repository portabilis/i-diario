require 'rails_helper'

RSpec.describe CurrentSchoolCalendarFetcher, type: :service do
  let(:unity) { create(:unity) }
  let!(:calendar_2016) { create(:school_calendar, unity: unity, year: 2016) }
  let!(:calendar_2017) { create(:school_calendar, unity: unity, year: 2017) }

  before { create(:school_calendar, year: 2017) }

  describe '#fetch' do
    context 'when the classroom has its own calendar' do
      let(:classroom) { create(:classroom, unity: unity, year: 2016) }

      before do
        create(:school_calendar_classroom, classroom: classroom, school_calendar: calendar_2016)
      end

      it 'returns the unity calendar of the classroom year, ignoring the given year' do
        expect(described_class.new(unity, classroom, 2017).fetch).to eq(calendar_2016)
      end
    end

    context 'when the classroom has no calendar of its own' do
      let(:classroom) { create(:classroom, unity: unity, year: 2016) }

      it 'returns the unity calendar of the given year' do
        expect(described_class.new(unity, classroom, 2016).fetch).to eq(calendar_2016)
      end

      it 'returns the latest unity calendar when no year is given' do
        expect(described_class.new(unity, classroom).fetch).to eq(calendar_2017)
      end
    end

    context 'without a classroom' do
      it 'returns the unity calendar of the given year' do
        expect(described_class.new(unity, nil, 2016).fetch).to eq(calendar_2016)
      end
    end

    it 'returns nil when the unity has no calendar for the year' do
      expect(described_class.new(unity, nil, 2015).fetch).to be_nil
    end
  end
end
