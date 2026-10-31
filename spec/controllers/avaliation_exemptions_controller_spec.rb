# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AvaliationExemptionsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity) }
  let(:classroom) { create(:classroom, :score_type_numeric, unity: unity, school_calendar: school_calendar) }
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
      let(:other_teacher) { create(:teacher) }
      let(:other_classroom) { create(:classroom, :score_type_numeric, unity: unity) }

      # O vínculo vem antes das avaliações: a avaliação só aceita turma e disciplina do professor
      # que vai lançar nela.
      before do
        create(:teacher_discipline_classroom, teacher: teacher, discipline: discipline, classroom: classroom)
        create(:teacher_discipline_classroom,
               teacher: other_teacher, discipline: discipline, classroom: other_classroom)
      end

      let!(:linked_exemption) do
        avaliation = create(:avaliation,
                            classroom: classroom, discipline: discipline, teacher_id: teacher.id)
        create(:avaliation_exemption, avaliation: avaliation, teacher_id: teacher.id)
      end
      let!(:unlinked_exemption) do
        avaliation = create(:avaliation,
                            classroom: other_classroom, discipline: discipline, teacher_id: other_teacher.id)
        create(:avaliation_exemption, avaliation: avaliation, teacher_id: other_teacher.id)
      end

      it 'renders only the exemptions of the classrooms linked to the teacher' do
        get :index, params: { locale: 'pt-BR' }

        expect(response).to have_http_status(:ok)
        expect(assigns(:avaliation_exemptions)).to contain_exactly(linked_exemption)
      end
    end
  end
end
