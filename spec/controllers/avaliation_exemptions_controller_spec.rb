# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AvaliationExemptionsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity) }
  let(:classroom) { create(:classroom, unity: unity, school_calendar: school_calendar) }
  let(:discipline) { create(:discipline) }
  let(:teacher) { create(:teacher) }

  around(:each) do |example|
    entity.using_connection { example.run }
  end

  describe '#index' do
    before do
      sign_in(user)

      allow(controller).to receive(:authorize).and_return(true)
      allow(controller).to receive(:current_unity).and_return(unity)
      allow(controller).to receive(:current_school_year).and_return(classroom.year)
      allow(controller).to receive(:current_teacher).and_return(teacher)
      allow(controller).to receive(:current_teacher_id).and_return(teacher.id)
      allow(controller).to receive(:current_user_classroom).and_return(nil)
      allow(controller).to receive(:current_user_discipline).and_return(nil)
    end

    context 'with an administrator' do
      let(:user) { create(:user, :with_user_role_administrator) }

      it 'renders the listing empty' do
        get :index, params: { locale: 'pt-BR' }

        expect(response).to have_http_status(:ok)
        expect(assigns(:avaliation_exemptions)).to be_empty
      end
    end

    context 'with a teacher' do
      let(:user) { create(:user, :with_user_role_teacher) }

      before do
        create(:teacher_discipline_classroom,
               teacher: teacher,
               discipline: discipline,
               classroom: classroom)
      end

      it 'renders the exemptions of the classrooms linked to the teacher' do
        get :index, params: { locale: 'pt-BR' }

        expect(response).to have_http_status(:ok)
        expect(assigns(:avaliation_exemptions)).to be_empty
      end
    end
  end
end
