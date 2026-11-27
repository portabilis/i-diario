# frozen_string_literal: true

require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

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

  # A dispensa vem pelo id da requisição: sem o alcance da turma, o id trocado edita, apaga e lê
  # dispensa de turma de outro professor
  describe 'classroom reach of the avaliation exemption' do
    let!(:avaliation) { create(:avaliation, :with_teacher_discipline_classroom) }
    let!(:avaliation_exemption) do
      create(:classrooms_grade, classroom: avaliation.classroom)

      create(
        :avaliation_exemption,
        avaliation: Avaliation.find(avaliation.id),
        student: create(:student),
        teacher_id: avaliation.teacher_id
      )
    end

    before { allow(controller).to receive(:require_allow_to_modify_prev_years).and_return(true) }

    def teacher_user(teacher_record)
      create(
        :user,
        :with_user_role_teacher,
        admin: false,
        teacher: teacher_record,
        current_unity_id: avaliation.classroom.unity_id,
        current_school_year: avaliation.classroom.year,
        current_classroom_id: avaliation.classroom_id,
        current_discipline_id: avaliation.discipline_id
      ).tap do |created_user|
        create(
          :role_permission,
          role: created_user.user_roles.first.role,
          feature: 'avaliation_exemptions',
          permission: Permissions::CHANGE
        )
      end
    end

    def sign_in_teacher(teacher_record)
      allow(controller).to receive(:current_teacher).and_return(teacher_record)
      allow(controller).to receive(:current_teacher_id).and_return(teacher_record.id)

      sign_in(teacher_user(teacher_record))
    end

    context 'when the current teacher has no link to the classroom' do
      let(:teacher_without_link) { create(:teacher) }

      before { sign_in_teacher(teacher_without_link) }

      it 'denies reading the exemption' do
        get :edit, params: { locale: 'pt-BR', id: avaliation_exemption.id }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the history of the exemption' do
        get :history, params: { locale: 'pt-BR', id: avaliation_exemption.id }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the update and keeps the reason of the exemption' do
        expect do
          put :update, params: {
            locale: 'pt-BR',
            id: avaliation_exemption.id,
            avaliation_exemption: { reason: 'outro motivo' }
          }
        end.not_to change { avaliation_exemption.reload.reason }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the destruction of the exemption' do
        exemption_id = avaliation_exemption.id

        expect do
          delete :destroy, params: { locale: 'pt-BR', id: exemption_id }
        end.not_to change(AvaliationExemption, :count)

        expect(AvaliationExemption.exists?(exemption_id)).to eq(true)
        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end
    end

    context 'when the current teacher is linked to the classroom' do
      before { sign_in_teacher(Teacher.find(avaliation.teacher_id)) }

      it 'returns the history of the exemption' do
        get :history, params: { locale: 'pt-BR', id: avaliation_exemption.id }

        expect(response).to have_http_status(:ok)
      end
    end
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

  describe '#new' do
    before do
      sign_in(user)

      allow(controller).to receive(:authorize).and_return(true)
      allow(controller).to receive(:current_school_calendar).and_return(school_calendar)
      allow(controller).to receive(:current_user_classroom).and_return(nil)
    end

    context 'with a teacher without a classroom in the profile' do
      let(:user) { create(:user, :with_user_role_teacher) }

      it 'redirects to the root path asking for a classroom' do
        get :new, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_classroom'))
      end
    end

    context 'with an administrator without a classroom in the profile' do
      let(:user) { create(:user, :with_user_role_administrator) }

      it 'renders the form' do
        get :new, params: { locale: 'pt-BR' }

        expect(response).to have_http_status(:ok)
      end
    end
  end

  # Numa área do conhecimento que agrupa descritores, o professor tem o perfil na agrupadora e só
  # lança a dispensa na disciplina real da área. A agrupadora continua valendo como a área inteira
  # no filtro padrão, e a dispensa lançada na disciplina real continua alcançável.
  describe 'when the teacher profile is on the grouper of a knowledge area that groups descriptors' do
    include_context 'teacher profile on a knowledge area grouper'

    def build_exemption(discipline)
      avaliation = create(:avaliation, classroom: grouped_classroom, discipline: discipline,
                                       teacher_id: grouped_teacher.id)

      create(:avaliation_exemption, avaliation: avaliation, student: create(:student),
                                    teacher_id: grouped_teacher.id)
    end

    let!(:grouper_record) { build_exemption(grouper_discipline) }
    let!(:real_record) { build_exemption(real_discipline) }

    before do
      allow(controller).to receive(:current_school_calendar)
        .and_return(SchoolCalendarClassroom.by_classroom(grouped_classroom).first.school_calendar)
    end

    it 'lists the real disciplines of the area and leaves the discipline of the new record empty' do
      get :new, params: { locale: 'pt-BR' }

      expect(assigns(:avaliation_exemption).avaliation.discipline_id).to be_nil
      expect(assigns(:disciplines)).to include(real_discipline)
      expect(assigns(:disciplines)).not_to include(grouper_discipline, unlinked_real_discipline)
    end

    it 'lists the exemptions of the whole area with the grouper as the default filter' do
      get :index, params: { locale: 'pt-BR' }

      expect(assigns(:avaliation_exemptions)).to include(grouper_record, real_record)
      expect(assigns(:filter).by_discipline).to eq(grouper_discipline.id)
    end

    it 'lists only the exemptions of the discipline chosen in the filter' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline: real_discipline.id } }

      expect(assigns(:avaliation_exemptions)).to contain_exactly(real_record)
    end

    it 'fetches the avaliations of the real discipline of the exemption' do
      controller.instance_variable_set(:@avaliation_exemption, real_record)

      avaliations = controller.send(:fetch_avaliations)

      expect(avaliations).to contain_exactly(real_record.avaliation)
      expect(avaliations).not_to include(grouper_record.avaliation)
    end

    # A dependência do aluno é da disciplina real; com o id da agrupadora o aluno sai da lista
    it 'fetches the students in dependence of the real discipline of the exemption' do
      dependent_student = create(:student)
      enrollment = create(:student_enrollment, student: dependent_student, active: 1)
      create(:student_enrollment_classroom,
             student_enrollment: enrollment,
             classrooms_grade: grouped_classroom.classrooms_grades.first)
      create(:student_enrollment_dependence, student_enrollment: enrollment, discipline: real_discipline)

      controller.instance_variable_set(:@avaliation_exemption, real_record)
      controller.send(:fetch_students)

      expect(assigns(:students)).to include(dependent_student)
    end
  end
end
