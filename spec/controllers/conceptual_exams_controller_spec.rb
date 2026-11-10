require 'rails_helper'

RSpec.describe ConceptualExamsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }
  let(:user_role) { user.user_roles.first }
  let(:unity) { user_role.unity }
  let(:current_teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:school_calendar) { create(:school_calendar, unity: unity) }
  let(:classroom) do
    create(:classroom, :with_classroom_trimester_steps, unity: unity, school_calendar: school_calendar)
  end
  # Turma do lançamento, diferente da turma corrente da sessão. É o estado que o
  # redirect do "Salvar e ir para o próximo" produz ao repassar a turma por params.
  let(:other_classroom) do
    create(:classroom, :with_classroom_trimester_steps, unity: unity, school_calendar: school_calendar)
  end

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_user_classroom).and_return(classroom)
    allow(controller).to receive(:current_user_discipline).and_return(discipline)
    allow(controller).to receive(:current_teacher).and_return(current_teacher)
    allow(controller).to receive(:current_teacher_id).and_return(current_teacher.id)
    allow(controller).to receive(:current_unity).and_return(unity)
    # Pré-condição da action: sem disciplina conceitual o #new redireciona antes
    # de montar o registro, que é o objeto destes exemplos
    allow(controller).to receive(:teacher_discipline_score_types).and_return([ScoreTypes::CONCEPT])
    allow(controller).to receive(:teacher_differentiated_discipline_score_types).and_return([])
    request.env['REQUEST_PATH'] = ''
  end

  describe 'GET #new' do
    context 'when the classroom comes from params' do
      it 'keeps the classroom of the record instead of the current one' do
        get :new, params: {
          locale: 'pt-BR',
          conceptual_exam: { classroom_id: other_classroom.id }
        }

        expect(assigns(:conceptual_exam).classroom).to eq(other_classroom)
      end
    end

    context 'when there are no params' do
      it 'falls back to the current classroom' do
        get :new, params: { locale: 'pt-BR' }

        expect(assigns(:conceptual_exam).classroom).to eq(classroom)
      end
    end

    context 'when the classroom in params cannot be resolved' do
      # Turma inexistente ou descartada (Classroom tem default_scope kept):
      # sem a turma o restante do fluxo desreferencia a associação
      it 'falls back to the current classroom' do
        get :new, params: {
          locale: 'pt-BR',
          conceptual_exam: { classroom_id: 0 }
        }

        expect(assigns(:conceptual_exam).classroom).to eq(classroom)
      end
    end
  end

  describe 'GET #index' do
    context 'when the filter is a scalar value' do
      it 'renders the list without filter' do
        get :index, params: { locale: 'pt-BR', filter: 'abc' }

        expect(response).to have_http_status(:ok)
        expect(assigns(:conceptual_exams)).to be_a(ActiveRecord::Relation)
      end
    end
  end

  # O lançamento é um registro por aluno, turma e etapa, compartilhado pelos professores da
  # turma: os conceitos de cada disciplina são valores desse mesmo registro
  context 'with a record shared by two teachers' do
    let(:student) { create(:student) }
    let(:owner_teacher) { create(:teacher) }
    let(:owner_discipline) { create(:discipline) }
    let(:current_teacher_discipline) { create(:discipline) }
    let(:student_grade) { ClassroomsGrade.by_student_id(student.id).by_classroom_id(classroom.id).first.grade }

    let!(:owner_link) do
      create(:teacher_discipline_classroom, classroom: classroom, teacher: owner_teacher,
                                            discipline: owner_discipline)
    end
    let!(:current_teacher_link) do
      create(:teacher_discipline_classroom, classroom: classroom, teacher: current_teacher,
                                            discipline: current_teacher_discipline)
    end
    let!(:conceptual_exam) do
      exam = build(:conceptual_exam, :with_student_enrollment_classroom, classroom: classroom, student: student,
                                                                         teacher_id: owner_teacher.id)
      exam.conceptual_exam_values.build(discipline: owner_discipline, value: 8)
      exam.save!
      exam
    end
    let(:owner_value) { conceptual_exam.conceptual_exam_values.find_by!(discipline_id: owner_discipline.id) }

    before do
      # Libera a janela de lançamento, que não é o objeto destes exemplos
      allow(controller).to receive(:can_change_school_year?).and_return(true)
      # Administrador só altera lançamento da turma selecionada no perfil (ColumnsLockable)
      user.update!(current_classroom_id: classroom.id)
      create(:school_calendar_discipline_grade, school_calendar: conceptual_exam.school_calendar,
                                                grade: student_grade, discipline: owner_discipline)
    end

    def visible_discipline_ids
      assigns(:conceptual_exam).conceptual_exam_values
                               .reject(&:marked_for_destruction?)
                               .reject(&:marked_as_invisible?)
                               .map(&:discipline_id)
    end

    def update_values(values_attributes)
      patch :update, params: {
        locale: 'pt-BR',
        id: conceptual_exam.id,
        conceptual_exam: {
          unity_id: conceptual_exam.unity_id,
          classroom_id: conceptual_exam.classroom_id,
          student_id: conceptual_exam.student_id,
          step_id: conceptual_exam.step_id,
          recorded_at: conceptual_exam.recorded_at,
          conceptual_exam_values_attributes: values_attributes
        }
      }
    end

    context 'when the discipline of the current teacher is in the grade calendar' do
      before do
        create(:school_calendar_discipline_grade, school_calendar: conceptual_exam.school_calendar,
                                                  grade: student_grade, discipline: current_teacher_discipline)
      end

      it 'shows only the discipline of the current teacher on edit' do
        get :edit, params: { locale: 'pt-BR', id: conceptual_exam.id }

        expect(assigns(:disciplines)).to contain_exactly(current_teacher_discipline)
        expect(visible_discipline_ids).to contain_exactly(current_teacher_discipline.id)
      end

      it 'saves the value of the discipline of the current teacher' do
        update_values('0' => { discipline_id: current_teacher_discipline.id, value: '9' })

        expect(conceptual_exam.conceptual_exam_values.find_by(discipline_id: current_teacher_discipline.id).value)
          .to eq(9)
      end

      it 'keeps the value of the discipline of another teacher' do
        update_values('0' => { id: owner_value.id, discipline_id: owner_discipline.id, value: '3' })

        expect(owner_value.reload.value).to eq(8)
      end

      it 'keeps the discipline of a value of another teacher' do
        update_values('0' => { id: owner_value.id, discipline_id: current_teacher_discipline.id, value: '3' })

        expect(owner_value.reload).to have_attributes(discipline_id: owner_discipline.id, value: 8)
      end

      it 'keeps the value of another record' do
        other_exam = build(:conceptual_exam, :with_student_enrollment_classroom,
                           classroom: classroom, teacher_id: current_teacher.id)
        other_exam.conceptual_exam_values.build(discipline: current_teacher_discipline, value: 5)
        other_exam.save!
        other_value = other_exam.conceptual_exam_values.first

        update_values(
          '0' => { id: other_value.id, discipline_id: current_teacher_discipline.id, value: '3' },
          '1' => { discipline_id: current_teacher_discipline.id, value: '9' }
        )

        expect(other_value.reload.value).to eq(5)
        expect(conceptual_exam.conceptual_exam_values.find_by(discipline_id: current_teacher_discipline.id).value)
          .to eq(9)
      end

      # Calendário da turma trocado ou com menos etapas depois do lançamento
      context 'when the step of the record is no longer in the classroom calendar' do
        before { conceptual_exam.update_column(:step_number, 9) }

        it 'renders the edit form with the validation errors' do
          patch :update, params: {
            locale: 'pt-BR',
            id: conceptual_exam.id,
            conceptual_exam: {
              unity_id: conceptual_exam.unity_id,
              classroom_id: conceptual_exam.classroom_id,
              student_id: conceptual_exam.student_id,
              step_id: '',
              recorded_at: conceptual_exam.recorded_at,
              conceptual_exam_values_attributes: {
                '0' => { id: owner_value.id, discipline_id: owner_discipline.id, value: '3' }
              }
            }
          }

          expect(response).to render_template(:edit)
          expect(owner_value.reload.value).to eq(8)
        end
      end
    end

    # A disciplina do professor sai do conjunto quando não está no calendário da série; regra de
    # avaliação numérica e conceitual com vínculo de outro tipo de nota, etapas específicas sem a
    # etapa do lançamento e dependência do aluno em outra disciplina chegam ao mesmo conjunto vazio
    context 'when the disciplines of the current teacher resolve empty for the student' do
      it 'hides the disciplines of other teachers on edit' do
        get :edit, params: { locale: 'pt-BR', id: conceptual_exam.id }

        expect(assigns(:disciplines)).to be_empty
        expect(visible_discipline_ids).to be_empty
      end

      it 'hides the disciplines of other teachers on show' do
        get :show, params: { locale: 'pt-BR', id: conceptual_exam.id }

        expect(visible_discipline_ids).to be_empty
      end

      it 'keeps the value of the discipline of another teacher' do
        update_values('0' => { id: owner_value.id, discipline_id: owner_discipline.id, value: '3' })

        expect(owner_value.reload.value).to eq(8)
      end
    end

    # O alcance por turma é o do seletor de perfil: administrador escolhe qualquer unidade,
    # servidor fica na unidade do papel atual e professor nas turmas do vínculo. O rescue_from
    # Exception da ApplicationController também redireciona para a raiz, e sem flash[:error]: os
    # exemplos de negação conferem o flash para não passar quando a action estoura em vez de negar
    describe 'classroom reach' do
      def sign_in_as(other_user, teacher: nil)
        sign_out(user)
        sign_in(other_user)
        allow(controller).to receive(:current_teacher).and_return(teacher)
        allow(controller).to receive(:current_teacher_id).and_return(teacher&.id)
        allow(controller).to receive(:current_school_year).and_return(classroom.year)
      end

      def employee_user(unity)
        employee_role = create(:user_role, unity: unity, role: create(:role, access_level: AccessLevel::EMPLOYEE))

        create(:user, admin: false).tap do |employee|
          employee.user_roles << employee_role
          employee.current_user_role = employee_role
          employee.save!
        end
      end

      def expect_denied(message = I18n.t('pundit.default'))
        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(message)
      end

      context 'when the current teacher has no link to the classroom' do
        let(:unlinked_teacher) { create(:teacher) }

        before do
          # Professor com turma conceitual própria na mesma escola, abrindo o lançamento de outra turma
          create(:classrooms_grade, :score_type_concept, classroom: other_classroom)
          create(:teacher_discipline_classroom, classroom: other_classroom, teacher: unlinked_teacher)
          sign_in_as(create(:user, :with_user_role_teacher, admin: false, teacher: unlinked_teacher),
                     teacher: unlinked_teacher)
        end

        it 'denies edit' do
          get :edit, params: { locale: 'pt-BR', id: conceptual_exam.id }

          expect_denied(I18n.t('pundit.classroom_reach.teacher_without_link'))
        end

        it 'denies show' do
          get :show, params: { locale: 'pt-BR', id: conceptual_exam.id }

          expect_denied(I18n.t('pundit.classroom_reach.teacher_without_link'))
        end

        it 'denies history' do
          get :history, params: { locale: 'pt-BR', id: conceptual_exam.id }

          expect_denied(I18n.t('pundit.classroom_reach.teacher_without_link'))
        end

        it 'denies update and keeps the values' do
          update_values('0' => { id: owner_value.id, discipline_id: owner_discipline.id, value: '3' })

          expect_denied(I18n.t('pundit.classroom_reach.teacher_without_link'))
          expect(owner_value.reload.value).to eq(8)
        end

        it 'denies destroy and keeps the values' do
          delete :destroy, params: { locale: 'pt-BR', id: conceptual_exam.id }

          expect_denied(I18n.t('pundit.classroom_reach.teacher_without_link'))
          expect(owner_value.reload).to be_persisted
        end
      end

      context 'when the current teacher is linked to the classroom' do
        it 'shows the record' do
          sign_in_as(create(:user, :with_user_role_teacher, admin: false, teacher: owner_teacher),
                     teacher: owner_teacher)

          get :show, params: { locale: 'pt-BR', id: conceptual_exam.id }

          expect(response).to have_http_status(:ok)
        end

        # O vínculo do professor na unidade e no ano atuais pode não ter turma com nota
        # conceitual, e o lançamento continua alcançável pelo vínculo com a turma dele
        context 'when the conceptual classrooms of the current teacher resolve empty' do
          before do
            allow(TeacherClassroomAndDisciplineFetcher).to receive(:fetch!).and_return(
              classrooms: Classroom.none, disciplines: Discipline.none, classroom_grades: []
            )
            sign_in_as(create(:user, :with_user_role_teacher, admin: false, teacher: owner_teacher),
                       teacher: owner_teacher)
          end

          it 'renders the edit form' do
            get :edit, params: { locale: 'pt-BR', id: conceptual_exam.id }

            expect(response).to render_template(:edit)
          end
        end
      end

      context 'when the user is an employee of the classroom unity' do
        it 'shows the record' do
          sign_in_as(employee_user(classroom.unity), teacher: current_teacher)

          get :show, params: { locale: 'pt-BR', id: conceptual_exam.id }

          expect(response).to have_http_status(:ok)
        end
      end

      context 'when the user is an employee of another unity' do
        it 'denies show' do
          sign_in_as(employee_user(create(:unity)), teacher: current_teacher)

          get :show, params: { locale: 'pt-BR', id: conceptual_exam.id }

          expect_denied
        end
      end
    end
  end

  describe '#form_classroom' do
    it 'returns the classroom of the record' do
      controller.instance_variable_set(
        :@conceptual_exam,
        ConceptualExam.new(classroom: other_classroom)
      )

      expect(controller.send(:form_classroom)).to eq(other_classroom)
    end

    it 'falls back to the current classroom when the record has none' do
      controller.instance_variable_set(:@conceptual_exam, ConceptualExam.new)

      expect(controller.send(:form_classroom)).to eq(classroom)
    end
  end
end
