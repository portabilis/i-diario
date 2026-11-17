# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AttendanceRecordReportController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity) }
  let(:teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:classroom) do
    create(
      :classroom,
      unity: unity,
      school_calendar: school_calendar,
      year: school_calendar.year
    )
  end

  let(:user) do
    create(
      :user,
      :with_user_role_administrator,
      admin: true,
      teacher_id: teacher.id,
      current_unity_id: unity.id,
      current_school_year: school_calendar.year,
      current_classroom_id: classroom.id,
      current_discipline_id: discipline.id
    )
  end

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    allow(controller).to receive(:current_teacher).and_return(teacher)
    allow(controller).to receive(:current_user_classroom).and_return(classroom)
    allow(controller).to receive(:current_unity).and_return(nil)
    request.env['REQUEST_PATH'] = ''
  end

  describe 'GET #form' do
    it 'redirects to the root path asking for a unity' do
      get :form, params: { locale: 'pt-BR' }

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_unity'))
    end
  end
end
