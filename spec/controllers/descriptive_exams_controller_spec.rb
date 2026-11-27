require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

RSpec.describe DescriptiveExamsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }
  let(:user_role) { user.user_roles.first }
  let(:unity) { user_role.unity }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity, opened_year: true) }
  let(:step) { school_calendar.steps.first }
  let(:current_teacher) { create(:teacher) }
  let(:exam_rule) { create(:exam_rule, opinion_type: OpinionTypes::BY_STEP_AND_DISCIPLINE) }
  let(:classroom) {
    create(
      :classroom,
      :with_teacher_discipline_classroom,
      :with_classroom_semester_steps,
      unity: unity,
      school_calendar: school_calendar,
      teacher: current_teacher,
      discipline: discipline,
      exam_rule: exam_rule
    )
  }

  let(:classrooms_grade) { create(:classrooms_grade, classroom: classroom, exam_rule: exam_rule) }
  let(:student_enrollment_classroom) { create(:student_enrollment_classroom, classrooms_grade: classrooms_grade) }
  let(:student_enrollment) { student_enrollment_classroom.student_enrollment }
  let(:student) { student_enrollment.student }
  let(:discipline) { create(:discipline) }

  let(:params) {
    {
      locale: 'pt-BR',
      descriptive_exam: {
        classroom_id: classroom.id,
        discipline_id: discipline.id,
        recorded_at:  '2017-03-01',
        opinion_type: classrooms_grade.exam_rule.opinion_type,
        step_id: step.id,
        students: [
          { id: student.id, student_id: student.id, dependence: false }
        ]
      }
    }
  }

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
    request.env['REQUEST_PATH'] = ''
  end

  describe "GET #new" do
    let!(:descriptive_exam) {
      create(
        :descriptive_exam,
        :with_teacher_discipline_classroom,
        discipline_id: discipline.id,
        classroom: classroom
      )
    }
    let!(:step) { descriptive_exam.step }

    before do
      get :new, params: { locale: 'pt-BR' }
    end

    context "when user is authorized" do
      it "assigns a new descriptive exam to @descriptive_exam" do
        expect(assigns(:descriptive_exam)).to be_a_new(DescriptiveExam)
      end

      it "sets @descriptive_exam classroom_id to current user's classroom" do
        expect(descriptive_exam.classroom_id).to eq(classroom.id)
      end

      it "sets @descriptive_exam discipline_id if opinion type is not 'Avaliação padrão (regular)'" do
        allow_any_instance_of(DescriptiveExam).to receive(:opinion_types).and_return([OpenStruct.new(text: "Avaliação inclusiva")])
        expect(descriptive_exam.discipline_id).to eq(discipline.id)
      end
    end

    context "when user is not authorized" do
      before {
        allow(controller).to receive(:authorize).and_raise(Pundit::NotAuthorizedError)
        get :new, params: { locale: 'pt-BR' }
      }

      it "redirects to root path with an alert message" do
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe 'GET #new when the classroom exam rule does not allow descriptive exam' do
    let(:teacher_user) { create(:user, :with_user_role_teacher) }
    let(:exam_rule_no_descriptive) { create(:exam_rule, opinion_type: OpinionTypes::DONT_USE) }
    let(:classroom_no_descriptive) do
      create(
        :classroom,
        unity: unity,
        exam_rule: exam_rule_no_descriptive
      )
    end
    let!(:classrooms_grade_no_descriptive) do
      create(:classrooms_grade, classroom: classroom_no_descriptive, exam_rule: exam_rule_no_descriptive)
    end

    before do
      sign_in(teacher_user)
      allow(controller).to receive(:current_user_classroom).and_return(classroom_no_descriptive)
      allow(controller).to receive(:current_unity).and_return(unity)
      allow(controller).to receive(:current_school_year).and_return(classroom_no_descriptive.year)
    end

    it 'redirects to root with the exam rule alert when authorization is denied' do
      allow(controller).to receive(:authorize).and_raise(Pundit::NotAuthorizedError)

      expect { get :new, params: { locale: 'pt-BR' } }.not_to raise_error

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq(I18n.t('descriptive_exams.new.exam_rule_not_allow_descriptive_exam'))
    end

    it 'does not authorize after redirecting' do
      get :new, params: { locale: 'pt-BR' }

      expect(controller).not_to have_received(:authorize)
    end
  end

  describe "POST #create" do
    let(:valid_params) do
      {
        descriptive_exam: {
          classroom_id: classroom.id,
          discipline_id: discipline.id,
          recorded_at:  '2017-03-01',
          opinion_type: classrooms_grade.exam_rule.opinion_type,
          step_id: SchoolCalendarClassroomStep.first.id,
          students: [
            { id: student.id, student_id: student.id, dependence: false }
          ]
        },
        locale: 'pt-BR'
      }
    end
    let(:other_classroom_exam_rule) { exam_rule }
    let(:other_classroom) do
      create(
        :classroom,
        :with_teacher_discipline_classroom,
        :with_classroom_semester_steps,
        unity: unity,
        school_calendar: school_calendar,
        teacher: current_teacher,
        discipline: discipline,
        exam_rule: other_classroom_exam_rule
      ).tap { |other| create(:classrooms_grade, classroom: other, exam_rule: other_classroom_exam_rule) }
    end

    context 'without success' do
      it 'fails to create and renders the new template' do
        post :create, params: params
        expect(response).to render_template(:new)
      end
    end

    context "with valid params" do
      it "creates a new descriptive exam" do
        expect {
          post :create, params: valid_params
        }.to change(DescriptiveExam, :count).by(1)
      end

      it "redirects to the edit path for the created exam" do
        post :create, params: valid_params
        expect(response).to redirect_to(edit_descriptive_exam_path(DescriptiveExam.last))
      end

      it 'records the current date while the step is in progress' do
        post :create, params: valid_params

        expect(DescriptiveExam.last.recorded_at).to eq(Date.current)
      end

      it 'records the last day of the step when it has already ended' do
        step_end = SchoolCalendarClassroomStep.first.end_at

        Timecop.travel(step_end + 10.days) { post :create, params: valid_params }

        expect(DescriptiveExam.last.recorded_at).to eq(step_end)
      end
    end

    context 'when the step does not belong to the selected classroom' do
      let(:step_of_current_classroom) { classroom.calendar.classroom_steps.first }
      let(:foreign_step_params) do
        {
          locale: 'pt-BR',
          descriptive_exam: {
            classroom_id: other_classroom.id,
            discipline_id: discipline.id,
            opinion_type: classrooms_grade.exam_rule.opinion_type,
            step_id: step_of_current_classroom.id
          }
        }
      end

      it 're-renders the form with an error on the step and creates nothing' do
        expect { post :create, params: foreign_step_params }.not_to change(DescriptiveExam, :count)

        expect(response).to render_template(:new)
        expect(assigns(:descriptive_exam).errors[:step_id]).to include('não pertence à turma selecionada')
      end
    end

    context 'when a teacher fails to create for a classroom other than the profile one' do
      let(:teacher_user) { create(:user, :with_user_role_teacher) }
      let(:other_classroom_exam_rule) { create(:exam_rule, opinion_type: OpinionTypes::BY_STEP) }
      let(:params_without_step) do
        {
          locale: 'pt-BR',
          descriptive_exam: { classroom_id: other_classroom.id, opinion_type: OpinionTypes::BY_STEP, step_id: '' }
        }
      end

      before do
        classrooms_grade
        sign_in(teacher_user)
        allow(controller).to receive(:current_unity).and_return(unity)
        allow(controller).to receive(:current_school_year).and_return(classroom.year)
      end

      it 'offers the opinion type of the selected classroom' do
        post :create, params: params_without_step

        expect(response).to render_template(:new)
        expect(assigns(:opinion_types).map(&:id)).to eq([OpinionTypes::BY_STEP])
      end
    end

    context 'when the classroom exam rule does not allow descriptive exam' do
      let(:teacher_user) { create(:user, :with_user_role_teacher) }
      let(:exam_rule_no_descriptive) { create(:exam_rule, opinion_type: OpinionTypes::DONT_USE) }
      let(:classroom_no_descriptive) do
        create(
          :classroom,
          unity: unity,
          exam_rule: exam_rule_no_descriptive
        )
      end
      let!(:classrooms_grade_no_descriptive) do
        create(:classrooms_grade, classroom: classroom_no_descriptive, exam_rule: exam_rule_no_descriptive)
      end
      let(:params_without_step) do
        {
          locale: 'pt-BR',
          descriptive_exam: {
            classroom_id: classroom_no_descriptive.id,
            opinion_type: OpinionTypes::BY_STEP,
            step_id: ''
          }
        }
      end

      before do
        sign_in(teacher_user)
        allow(controller).to receive(:current_user_classroom).and_return(classroom_no_descriptive)
        allow(controller).to receive(:current_unity).and_return(unity)
        allow(controller).to receive(:current_school_year).and_return(classroom_no_descriptive.year)
      end

      it 'redirects to root without rendering the new template' do
        expect { post :create, params: params_without_step }.not_to raise_error

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('descriptive_exams.new.exam_rule_not_allow_descriptive_exam'))
      end
    end

    context "with invalid params" do
      let(:invalid_params) do
        {
          descriptive_exam: {
            classroom_id: 50,
            discipline_id: 50,
            recorded_at: Date.current,
            opinion_type: 'regular',
            students_attributes: []
          },
          locale: 'pt-BR'
        }
      end

      it "does not create a new exam and re-renders the new template" do
        expect {
          post :create, params: invalid_params
        }.to_not change(DescriptiveExam, :count)
        expect(flash[:error]).to match("Não localizamos uma regra de avaliação para a turma informada. Entre em contato com o administrador do sistema.")
      end
    end
  end

  describe "PUT #update" do
    let!(:descriptive_exam) {
      create(
        :descriptive_exam,
        :with_teacher_discipline_classroom,
        discipline_id: discipline.id,
        classroom: classroom
      )
    }
    let!(:step) { descriptive_exam.step }

    context 'when recorded at has no a valid date in step' do
      before do
        descriptive_exam.recorded_at = step.end_at + 1.day
      end

      it 'updates the descriptive exam' do
        expect(descriptive_exam.save).to be true
      end
    end

    context "with valid params" do
      it "updates the requested descriptive exam" do
        put :update, params: { id: descriptive_exam.id, descriptive_exam: { recorded_at: Date.current }, locale: 'pt-BR' }
        descriptive_exam.reload
        expect(descriptive_exam.recorded_at).to eq(Date.current)
      end

      it "redirects to the new descriptive exam path" do
        put :update, params: { id: descriptive_exam.id, descriptive_exam: { recorded_at: Date.current }, locale: 'pt-BR' }
        expect(response).to redirect_to(new_descriptive_exam_path)
      end

      it 'tracks the saved descriptive exam' do
        allow(ProductAnalytics).to receive(:track)

        put :update, params: { id: descriptive_exam.id, descriptive_exam: { recorded_at: Date.current }, locale: 'pt-BR' }

        expect(ProductAnalytics).to have_received(:track).with(
          'notas_lancadas',
          tipo: 'descritiva', acao: 'atualizado', turma_id: classroom.id, disciplina_id: discipline.id,
          etapa: descriptive_exam.reload.step_number
        )
      end
    end

    context "with invalid params" do
      it "re-renders the edit template" do
        put :update, params: { id: descriptive_exam.id, descriptive_exam: { discipline_id: nil }, locale: 'pt-BR' }
        expect(response).to render_template(:edit)
      end

      it 'does not track the descriptive exam that was not saved' do
        allow(ProductAnalytics).to receive(:track)

        put :update, params: { id: descriptive_exam.id, descriptive_exam: { discipline_id: nil }, locale: 'pt-BR' }

        expect(ProductAnalytics).not_to have_received(:track).with('notas_lancadas', any_args)
      end
    end

    context 'when the classroom exam rule does not allow descriptive exam' do
      let(:teacher_user) { create(:user, :with_user_role_teacher) }
      let(:exam_rule_no_descriptive) { create(:exam_rule, opinion_type: OpinionTypes::DONT_USE) }
      let(:classroom_no_descriptive) do
        create(
          :classroom,
          unity: unity,
          exam_rule: exam_rule_no_descriptive
        )
      end
      let!(:classrooms_grade_no_descriptive) do
        create(:classrooms_grade, classroom: classroom_no_descriptive, exam_rule: exam_rule_no_descriptive)
      end
      let!(:descriptive_exam_no_descriptive) do
        create(
          :descriptive_exam,
          :with_teacher_discipline_classroom,
          discipline_id: discipline.id,
          classroom: classroom_no_descriptive
        )
      end
      let(:invalid_params) do
        {
          id: descriptive_exam_no_descriptive.id,
          descriptive_exam: { discipline_id: nil },
          locale: 'pt-BR'
        }
      end

      before do
        sign_in(teacher_user)
        allow(controller).to receive(:current_user_classroom).and_return(classroom_no_descriptive)
      end

      it 'redirects to root without rendering the edit template' do
        expect { put :update, params: invalid_params }.not_to raise_error

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('descriptive_exams.new.exam_rule_not_allow_descriptive_exam'))
      end
    end
  end

  describe 'GET #opinion_types' do
    context 'when teacher accesses opinion_types for a classroom without exam rules' do
      let(:teacher_user) { create(:user, :with_user_role_teacher) }
      let(:classroom_without_grades) {
        create(
          :classroom,
          unity: unity
        )
      }

      before do
        sign_in(teacher_user)
        allow(controller).to receive(:current_user_classroom).and_return(classroom_without_grades)
        allow(controller).to receive(:current_teacher).and_return(current_teacher)
        allow(controller).to receive(:current_teacher_id).and_return(current_teacher.id)
      end

      it 'does not raise an error' do
        expect {
          get :opinion_types, params: { classroom_id: classroom_without_grades.id, format: :json, locale: 'pt-BR' }
        }.not_to raise_error
      end
    end

    context 'when teacher accesses opinion_types for a classroom with exam rules that do not allow descriptive exam' do
      let(:teacher_user) { create(:user, :with_user_role_teacher) }
      let(:exam_rule_no_descriptive) { create(:exam_rule, opinion_type: OpinionTypes::DONT_USE) }
      let(:classroom_no_descriptive) {
        create(
          :classroom,
          unity: unity,
          exam_rule: exam_rule_no_descriptive
        )
      }
      let!(:classrooms_grade_no_descriptive) {
        create(:classrooms_grade, classroom: classroom_no_descriptive, exam_rule: exam_rule_no_descriptive)
      }

      before do
        sign_in(teacher_user)
        allow(controller).to receive(:current_user_classroom).and_return(classroom_no_descriptive)
        allow(controller).to receive(:current_teacher).and_return(current_teacher)
        allow(controller).to receive(:current_teacher_id).and_return(current_teacher.id)
      end

      it 'does not raise AbstractController::DoubleRenderError' do
        expect {
          get :opinion_types, params: { classroom_id: classroom_no_descriptive.id, format: :json, locale: 'pt-BR' }
        }.not_to raise_error
      end
    end
  end

  describe "GET #find" do
    context "when valid params are provided" do

      it "returns the descriptive exam id as JSON" do
        descriptive_exam = create(
          :descriptive_exam,
          :with_teacher_discipline_classroom,
          discipline_id: discipline.id,
          classroom: classroom
        )
        get :find, params: { classroom_id: classroom.id, discipline_id: discipline.id, opinion_type: 'regular', locale: 'pt-BR' }
        expect(response.status).to eq(200)
      end
    end

    context "when invalid params are provided" do
      it "returns null as JSON" do
        get :find, params: { classroom_id: nil, opinion_type: 'regular', locale: 'pt-BR' }
        expect(response.body).to eq("null")
      end
    end
  end

  # Numa área do conhecimento que agrupa descritores, o professor tem o perfil na agrupadora e só
  # lança o parecer na disciplina real da área: a agrupadora some do formulário e não vem escolhida.
  describe 'when the teacher profile is on the grouper of a knowledge area that groups descriptors' do
    include_context 'teacher profile on a knowledge area grouper'

    let(:exam_rule) { create(:exam_rule, opinion_type: OpinionTypes::BY_STEP_AND_DISCIPLINE) }
    let(:grouped_classroom) do
      create(:classroom, :score_type_numeric_and_concept, :with_classroom_semester_steps, exam_rule: exam_rule)
    end

    describe '#new' do
      it 'lists the real disciplines of the area and not the grouper' do
        get :new, params: { locale: 'pt-BR' }

        expect(assigns(:disciplines)).to include(real_discipline)
        expect(assigns(:disciplines)).not_to include(grouper_discipline)
      end

      it 'leaves the discipline of the new descriptive exam empty' do
        get :new, params: { locale: 'pt-BR' }

        expect(assigns(:descriptive_exam).discipline_id).to be_nil
      end
    end
  end
end
