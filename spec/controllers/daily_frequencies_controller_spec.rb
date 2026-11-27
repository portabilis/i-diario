require 'rails_helper'

RSpec.describe DailyFrequenciesController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) do
    create(
      :user_with_user_role,
      admin: false,
      teacher_id: current_teacher.id,
      current_unity_id: unity.id,
      current_school_year: classroom.year,
      current_classroom_id: classroom.id,
      current_discipline_id: discipline.id
    )
  end
  let(:user_role) { user.user_roles.first }
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity, opened_year: true) }
  let(:current_teacher) { create(:teacher) }
  let(:other_teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:grade) { create(:grade) }
  let(:classroom) {
    create(
      :classroom,
      :with_teacher_discipline_classroom,
      :with_classroom_trimester_steps,
      :score_type_numeric,
      unity: unity,
      teacher: current_teacher,
      grade: grade,
      discipline: discipline,
      school_calendar: school_calendar
    )
  }

  let(:classrooms_grade) { create(:classrooms_grade, classroom: classroom, grade: grade) }

  let(:params) {
    {
      locale: 'pt-BR',
      class_numbers: '1, 2',
      daily_frequency: {
        classroom_id: classroom.id,
        unity_id: unity.id,
        discipline_id: discipline.id,
        frequency_date: '2017-02-28',
        period: 1
      }
    }
  }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    user_role.unity = unity
    user_role.save!

    user.current_user_role = user_role
    user.save!

    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_user_is_employee_or_administrator?).and_return(false)
    allow(controller).to receive(:can_change_school_year?).and_return(true)
    allow(controller).to receive(:current_classroom).and_return(classroom)
    allow(controller).to receive(:current_teacher).and_return(current_teacher)
    allow(controller).to receive(:current_school_calendar).and_return(school_calendar)
    allow(controller).to receive(:current_teacher_id).and_return(current_teacher.id)
    request.env['REQUEST_PATH'] = ''
  end

  describe 'POST #create' do
    context 'without success' do
      it 'fails to create and renders the new template' do
        allow(school_calendar).to receive(:day_allows_entry?).and_return(false)
        post :create, params: params
        expect(response).to render_template(:new)
      end
    end

    context 'with success' do
      it 'creates and redirects to daily frequency edit page' do
        post :create, params: params
        expect(response).to redirect_to /#{edit_multiple_daily_frequencies_path}/
      end
    end
  end

  describe 'POST #create_or_update_multiple' do
    let(:frequency_date) do
      step_start = StepsFetcher.new(classroom).steps.first.start_at.to_date
      step_start += 1 until (1..5).cover?(step_start.wday)
      step_start
    end
    # O nome com metaractere HTML é o que dá poder de falhar à asserção de escape do aviso
    # (o BootstrapFlashHelper injeta a mensagem com raw).
    let(:justified_student) { create(:student, name: 'Ana & <Bia>') }
    let(:other_student) { create(:student) }
    let(:missing_absence_justification_student_id) do
      AbsenceJustificationsStudent.unscoped.maximum(:id).to_i + 1
    end

    before do
      allow(UniqueDailyFrequencyStudentsCreator).to receive(:call_worker)
      allow(AutomaticAbsencePostingEnqueuer).to receive(:call)
    end

    def post_frequency(absence_justification_student_id)
      post :create_or_update_multiple, params: {
        locale: 'pt-BR',
        daily_frequency: {
          unity_id: unity.id,
          classroom_id: classroom.id,
          discipline_id: discipline.id,
          frequency_date: frequency_date,
          period: Periods::MATUTINAL,
          daily_frequencies: {
            '0' => {
              class_number: '1',
              students_attributes: {
                '0' => {
                  id: '', daily_frequency_id: '', student_id: justified_student.id, active: true,
                  absence_justification_student_id: absence_justification_student_id
                },
                '1' => {
                  id: '', daily_frequency_id: '', student_id: other_student.id, present: '1', active: true,
                  absence_justification_student_id: ''
                }
              }
            }
          }
        }
      }
    end

    context 'without a school calendar for the profile' do
      it 'redirects to the root path asking for a school calendar' do
        allow(controller).to receive(:current_school_calendar).and_return(nil)

        post_frequency('')

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.daily_frequencies.require_school_calendar'))
      end
    end

    context 'when no absence justification is sent' do
      it 'saves the frequency of the whole classroom' do
        post_frequency('')

        expect(flash[:success]).to be_present
        expect(flash[:alert]).to be_nil
        expect(DailyFrequencyStudent.where(student_id: [justified_student.id, other_student.id]).count).to eq(2)
      end
    end

    context 'when the absence justification was deleted before saving' do
      it 'saves the frequency of the whole classroom' do
        expect(Honeybadger).not_to receive(:notify)

        post_frequency(missing_absence_justification_student_id)

        expect(flash[:success]).to be_present
        expect(flash[:alert]).to be_nil
      end

      it 'stores the affected student as an unjustified absence' do
        post_frequency(missing_absence_justification_student_id)

        daily_frequency_student = DailyFrequencyStudent.find_by(student_id: justified_student.id)
        expect(daily_frequency_student.absence_justification_student_id).to be_nil
        expect(daily_frequency_student.present).to be false
      end

      it 'keeps the other students as sent' do
        post_frequency(missing_absence_justification_student_id)

        expect(DailyFrequencyStudent.find_by(student_id: other_student.id).present).to be true
      end

      it 'warns which students lost the justification' do
        post_frequency(missing_absence_justification_student_id)

        expect(flash[:warning]).to include(ERB::Util.html_escape(justified_student.to_s))
        expect(flash[:warning]).not_to include(justified_student.to_s)
        expect(flash[:warning]).not_to include(ERB::Util.html_escape(other_student.to_s))
      end
    end

    context 'when the affected student has a social name' do
      let(:justified_student) { create(:student, name: 'Registro da Bia', social_name: 'Bia') }

      it 'names the student in a single line with both names' do
        post_frequency(missing_absence_justification_student_id)

        expect(flash[:warning]).to include('Bia (Registro da Bia)')
        expect(flash[:warning]).not_to include('Nome de registro')
      end
    end
  end

  describe 'POST #create_or_update_multiple' do
    let(:student) { create(:student) }
    let!(:student_enrollment_classroom) do
      create(:student_enrollment_classroom, classrooms_grade: classrooms_grade, student_enrollment: create(:student_enrollment, student: student))
    end

    def multiple_params(target_classroom)
      {
        locale: 'pt-BR',
        daily_frequency: {
          classroom_id: target_classroom.id,
          unity_id: unity.id,
          discipline_id: discipline.id,
          frequency_date: Date.current.to_s,
          period: 1,
          daily_frequencies: {
            '0' => {
              class_number: '1',
              students_attributes: {
                '0' => { student_id: student.id, present: '1' }
              }
            }
          }
        }
      }
    end

    before do
      allow(UniqueDailyFrequencyStudentsCreator).to receive(:call_worker)
      allow(AutomaticAbsencePostingEnqueuer).to receive(:call)
      # O stub de `authorize` do arquivo deixaria a policy da tela de fora deste describe
      allow(controller).to receive(:authorize).and_call_original
      create(:role_permission, role: user_role.role, feature: 'daily_frequencies', permission: Permissions::CHANGE)
    end

    context 'when the current teacher is linked to the classroom' do
      it 'writes the daily frequency and redirects to the edit page' do
        expect do
          post :create_or_update_multiple, params: multiple_params(classroom)
        end.to change { DailyFrequency.where(classroom_id: classroom.id).count }.by(1)

        expect(response).to redirect_to /#{edit_multiple_daily_frequencies_path}/
      end

      it 'tracks the saved daily frequency' do
        allow(ProductAnalytics).to receive(:track)

        post :create_or_update_multiple, params: multiple_params(classroom)

        expect(ProductAnalytics).to have_received(:track).with(
          'frequencia_registrada',
          turma_id: classroom.id, disciplina_id: discipline.id, tipo_frequencia: 'por_disciplina',
          data_aula: Date.current
        )
      end
    end

    # A turma vem da requisição: sem o alcance, o professor grava frequência em qualquer turma
    context 'when the current teacher has no link to the classroom' do
      let(:other_classroom) do
        create(:classroom, :with_classroom_trimester_steps, unity: unity, school_calendar: school_calendar)
      end

      it 'does not track a denied write' do
        allow(ProductAnalytics).to receive(:track)

        post :create_or_update_multiple, params: multiple_params(other_classroom)

        expect(ProductAnalytics).not_to have_received(:track).with('frequencia_registrada', any_args)
      end

      it 'denies the write and redirects to the home page' do
        expect do
          post :create_or_update_multiple, params: multiple_params(other_classroom)
        end.not_to change { DailyFrequency.where(classroom_id: other_classroom.id).count }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end
    end
    # A policy da tela é conferida de verdade aqui: alcançar a turma não basta sem a permissão
    context 'when the role has no permission on daily frequencies' do
      it 'denies the write and redirects to the home page' do
        user_role.role.permissions.where(feature: 'daily_frequencies').delete_all

        expect do
          post :create_or_update_multiple, params: multiple_params(classroom)
        end.not_to change { DailyFrequency.where(classroom_id: classroom.id).count }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.default'))
      end
    end
  end

  describe 'GET #edit_multiple' do
    before do
      allow(controller).to receive(:discipline_classroom_grade_ids).and_return([1, 2, classrooms_grade.grade_id])
    end

    def stub_view_assets
      allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
      allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
    end

    # A impressão só aparece para chamada já gravada, e a data gravada tem que ser a da requisição
    def record_frequency_on(frequency_date)
      create(:student_enrollment_classroom, classrooms_grade: classrooms_grade)
      params[:class_numbers] = [1, 2]
      params[:daily_frequency][:frequency_date] = frequency_date
      create(:daily_frequency, classroom: classroom, unity: unity, school_calendar: school_calendar,
                               discipline: discipline, frequency_date: frequency_date, class_number: 1,
                               period: params[:daily_frequency][:period])
    end

    def by_step_print_item
      Nokogiri::HTML(response.body).css('.dropdown-menu li').find { |item|
        item.text.strip.start_with?('Por etapa')
      }
    end

    def classroom_steps
      SchoolCalendar.find_by(unity_id: unity.id, year: classroom.year)
                    .classrooms.find_by(classroom_id: classroom.id)
                    .classroom_steps
    end

    context 'without success' do
      it 'returns not found status' do
        get :edit_multiple, params: params
        expect(response).to have_http_status(302)
      end
    end

    context 'with success' do
      it 'returns success status' do
        create(:student_enrollment_classroom, classrooms_grade: classrooms_grade)
        params[:class_numbers] = [1, 2, classrooms_grade.grade_id]
        get :edit_multiple, params: params
        expect(response).to have_http_status(200)
      end
    end

    context 'when the student is in active search' do
      render_views

      before do
        stub_view_assets
        record_frequency_on('2017-02-28')
        create(:active_search, student_enrollment: StudentEnrollmentClassroom.last.student_enrollment,
                               start_date: '2017-02-01')
      end

      def ignore_student_attribute
        Nokogiri::HTML(response.body).at_css('tr.nested-fields')['data-ignore-student']
      end

      # O aluno em busca ativa só continua lançável com o parâmetro ligado; quem recebe "true"
      # tem o checkbox travado pela tela, e a frequência dele não é enviada.
      it 'renders the row as not ignored when the configuration allows active search frequency' do
        GeneralConfiguration.current.update!(allow_active_search_frequency: true)

        get :edit_multiple, params: params

        expect(ignore_student_attribute).to eq('false')
      end

      it 'renders the row as ignored when the configuration does not allow active search frequency' do
        GeneralConfiguration.current.update!(allow_active_search_frequency: false)

        get :edit_multiple, params: params

        expect(ignore_student_attribute).to eq('true')
      end
    end

    context 'when the student is exempted from the discipline' do
      render_views

      before do
        stub_view_assets
        record_frequency_on('2017-02-28')
        exempted_enrollment = StudentEnrollmentClassroom.last.student_enrollment
        create(:student_enrollment_classroom, classrooms_grade: classrooms_grade)
        GeneralConfiguration.current.update!(type_of_teaching: true)
        create(:student_enrollment_exempted_discipline,
               student_enrollment: exempted_enrollment, discipline: discipline, steps: '1')
      end

      # A linha travada não envia a modalidade das aulas seguintes: o select de uma aula extra sem
      # o student_id faz a validação do aluno falhar e desfaz o lançamento da turma inteira.
      it 'does not render the type of teaching of the extra classes on the ignored row' do
        get :edit_multiple, params: params

        page = Nokogiri::HTML(response.body)
        ignored_row = page.at_css('tr.nested-fields[data-ignore-student="true"]')
        launchable_row = page.at_css('tr.nested-fields[data-ignore-student="false"]')

        expect(ignored_row).to be_present
        expect(launchable_row).to be_present
        expect(ignored_row.at_css('[data-id="type_of_teaching"]')).to be_present
        expect(ignored_row.at_css('[data-id="type_of_teaching_input"]')).to be_nil
        expect(launchable_row.at_css('[data-id="type_of_teaching_input"]')).to be_present
      end
    end

    context 'when the frequency date belongs to a step of the classroom calendar' do
      render_views

      before do
        stub_view_assets
        record_frequency_on('2017-02-28')
      end

      it 'renders the by-step print link with the period of the step' do
        get :edit_multiple, params: params

        expect(response).to have_http_status(200)

        step = StepsFetcher.new(classroom).step_by_date(Date.parse('2017-02-28'))
        by_step_link = by_step_print_item.at_css('a')

        expect(by_step_link).to be_present
        expect(URI.decode_www_form_component(by_step_link['href'])).to include(
          "start_at]=#{step.start_at.strftime('%d/%m/%Y')}",
          "end_at]=#{step.end_at.strftime('%d/%m/%Y')}"
        )
        expect(by_step_print_item['class']).to be_blank
      end
    end

    context 'when the frequency date does not belong to any step of the classroom calendar' do
      render_views

      before do
        stub_view_assets
        record_frequency_on('2017-02-28')

        # A etapa foi redefinida depois do lançamento e deixou de cobrir a data gravada
        classroom_steps.update_all(
          start_at: Date.new(classroom.year, 7, 10),
          end_at: Date.new(classroom.year, 9, 20)
        )
      end

      it 'renders the page with the by-step print disabled' do
        get :edit_multiple, params: params

        expect(response).to have_http_status(200)
        expect(by_step_print_item.text.strip).to eq(
          'Por etapa (a data não pertence a nenhuma etapa do calendário)'
        )
        expect(by_step_print_item['class']).to eq('disabled')
        expect(by_step_print_item.at_css('a')['href']).to be_blank
      end
    end

    context 'when the classroom unity has no school calendar for the year' do
      render_views

      before do
        stub_view_assets
        record_frequency_on('2017-02-28')

        # A turma ficou sem calendário no ano: nenhuma data da chamada resolve etapa
        school_calendar.update_column(:year, classroom.year + 1)
      end

      it 'renders the page with the by-step print disabled' do
        get :edit_multiple, params: params

        expect(response).to have_http_status(200)
        expect(by_step_print_item.text.strip).to eq(
          'Por etapa (a data não pertence a nenhuma etapa do calendário)'
        )
        expect(by_step_print_item['class']).to eq('disabled')
      end
    end
  end

  describe 'GET #new' do
    context 'without a unity in the profile' do
      it 'redirects to the root path asking for a unity' do
        allow(controller).to receive(:current_unity).and_return(nil)

        get :new, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_unity'))
      end
    end

    context 'without a school calendar for the profile' do
      it 'redirects to the root path asking for a school calendar' do
        allow(controller).to receive(:current_school_calendar).and_return(nil)

        get :new, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.daily_frequencies.require_school_calendar'))
      end
    end

    context 'with a unity discarded after it was chosen in the profile' do
      it 'redirects to the root path asking for a unity' do
        unity.discard

        expect(user.reload.current_unity).to be_nil

        get :new, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_unity'))
      end
    end
  end

  describe 'DELETE #destroy_multiple' do
    let!(:daily_frequency_1) {
      create(
        :daily_frequency,
        :with_students,
        students_count: 3
      )
    }
    let!(:daily_frequency_2) {
      create(
        :daily_frequency,
        :with_students,
        students_count: 3
      )
    }
    let!(:daily_frequency_3) {
      create(
        :daily_frequency,
        :with_students,
        students_count: 3
      )
    }

    before do
      # O alcance da turma tem describe próprio: aqui as frequências nascem em turmas sem vínculo
      allow(controller).to receive(:authorize_classroom_reach)
    end

    shared_examples 'delete_all_frequencies' do
      it 'deletes all daily_frequencies and daily_frequency_students' do
        daily_frequencies_ids = [daily_frequency_1.id, daily_frequency_2.id]

        expect {
          delete :destroy_multiple, params: { locale: 'pt-BR', daily_frequencies_ids: daily_frequencies_ids }
        }.to change(DailyFrequency, :count).by(-2)
      end
    end

    context 'when just has daily_frequencies and daily_frequency_students' do
      it_behaves_like 'delete_all_frequencies'
    end

    context 'when has discarded daily_frequency_students' do
      before do
        daily_frequency_1.students.last.discard
      end

      it_behaves_like 'delete_all_frequencies'
    end

    it 'enqueues the automatic absence posting of the classroom forcing the resend' do
      expect(AutomaticAbsencePostingEnqueuer).to receive(:call).with(
        entity_id: entity.id,
        classroom_id: daily_frequency_1.classroom_id,
        frequency_dates: [daily_frequency_1.frequency_date],
        teacher_id: current_teacher.id,
        force_posting: true
      )

      delete :destroy_multiple, params: { locale: 'pt-BR', daily_frequencies_ids: [daily_frequency_1.id] }
    end

    it 'covers every classroom and date of the deleted frequencies' do
      allow(UniqueDailyFrequencyStudentsCreator).to receive(:call_worker)

      expect(AutomaticAbsencePostingEnqueuer).to receive(:call).with(
        hash_including(
          classroom_id: daily_frequency_1.classroom_id,
          frequency_dates: [daily_frequency_1.frequency_date],
          force_posting: true
        )
      )
      expect(AutomaticAbsencePostingEnqueuer).to receive(:call).with(
        hash_including(
          classroom_id: daily_frequency_2.classroom_id,
          frequency_dates: [daily_frequency_2.frequency_date],
          force_posting: true
        )
      )

      delete :destroy_multiple, params: {
        locale: 'pt-BR',
        daily_frequencies_ids: [daily_frequency_1.id, daily_frequency_2.id]
      }
    end

    context 'when the posting period of the step is over' do
      # A turma nasce com duas etapas semestrais; a data congelada cai na segunda, então a janela
      # de lançamento da primeira já venceu.
      let(:current_date) { Date.new(Date.current.year, 8, 15) }
      let(:blocked_classroom) { create(:classroom, :with_classroom_semester_steps) }
      let!(:blocked_daily_frequency) do
        create(
          :daily_frequency,
          :with_students,
          students_count: 2,
          classroom: blocked_classroom,
          frequency_date: Date.new(current_date.year, 5, 15)
        )
      end

      around do |example|
        Timecop.freeze(current_date) { example.run }
      end

      it 'keeps the daily frequency, skips the workers and warns the user' do
        expect(UniqueDailyFrequencyStudentsCreator).to_not receive(:call_worker)
        expect(AutomaticAbsencePostingEnqueuer).to_not receive(:call)

        expect {
          delete :destroy_multiple, params: {
            locale: 'pt-BR',
            daily_frequencies_ids: [blocked_daily_frequency.id]
          }
        }.to_not change(DailyFrequency, :count)

        expect(
          DailyFrequencyStudent.with_discarded.by_daily_frequency_id(blocked_daily_frequency.id).count
        ).to eq(2)
        expect(response).to redirect_to(new_daily_frequency_path)
        expect(flash[:alert]).to eq('Não é possível apagar registros fora das datas de lançamento da etapa.')
      end
    end
  end

  # O lote chega inteiro na requisição: sem o alcance de cada turma do conjunto, o id trocado
  # apaga e lê frequência de turma de outro professor
  describe 'classroom reach of the frequency batch' do
    let!(:linked_frequency) { create(:daily_frequency, :with_students, students_count: 1) }
    let!(:other_frequency) { create(:daily_frequency, :with_students, students_count: 1) }

    before do
      # O stub de `authorize` do arquivo deixaria a policy da tela de fora deste describe
      allow(controller).to receive(:authorize).and_call_original
      allow(UniqueDailyFrequencyStudentsCreator).to receive(:call_worker)
      allow(AutomaticAbsencePostingEnqueuer).to receive(:call)

      create(:role_permission, role: user_role.role, feature: 'daily_frequencies', permission: Permissions::CHANGE)
      create(
        :teacher_discipline_classroom,
        classroom: linked_frequency.classroom,
        discipline: linked_frequency.discipline,
        teacher: current_teacher
      )
    end

    it 'deletes the frequency of the classroom of the teacher' do
      expect do
        delete :destroy_multiple, params: { locale: 'pt-BR', daily_frequencies_ids: [linked_frequency.id] }
      end.to change(DailyFrequency, :count).by(-1)
    end

    it 'denies the batch that mixes a classroom without link and deletes nothing' do
      expect do
        delete :destroy_multiple, params: {
          locale: 'pt-BR', daily_frequencies_ids: [linked_frequency.id, other_frequency.id]
        }
      end.not_to change(DailyFrequency, :count)

      expect(response).to redirect_to(root_path)
      expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
    end

    it 'denies the history of the frequency of a classroom without link' do
      get :history_multiple, params: { locale: 'pt-BR', daily_frequencies_ids: [other_frequency.id] }

      expect(response).to redirect_to(root_path)
      expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
    end

    it 'returns the history of the frequency of the classroom of the teacher' do
      get :history_multiple, params: { locale: 'pt-BR', daily_frequencies_ids: [linked_frequency.id] }

      expect(response).to have_http_status(:ok)
    end

    it 'denies the history when the role has no permission on daily frequencies' do
      user_role.role.permissions.where(feature: 'daily_frequencies').delete_all

      get :history_multiple, params: { locale: 'pt-BR', daily_frequencies_ids: [linked_frequency.id] }

      expect(response).to redirect_to(root_path)
      expect(flash[:error]).to eq(I18n.t('pundit.default'))
    end

    it 'denies the history of a frequency of a classroom without link' do
      get :history, params: { locale: 'pt-BR', id: other_frequency.id }

      expect(response).to redirect_to(root_path)
      expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
    end

    it 'returns the history of a frequency of the classroom of the teacher' do
      get :history, params: { locale: 'pt-BR', id: linked_frequency.id }

      expect(response).to have_http_status(:ok)
    end
  end

  describe '#remove_missing_absence_justifications' do
    let(:student) { create(:student) }
    let(:other_student) { create(:student) }

    def students_params(justification_id)
      ActionController::Parameters.new(
        students_attributes: {
          '0' => { student_id: student.id, absence_justification_student_id: justification_id },
          '1' => { student_id: other_student.id, absence_justification_student_id: '' }
        }
      )
    end

    it 'keeps a link of a kept absence justification' do
      justification_id = create(:absence_justifications_student).id
      daily_frequency_students_params = students_params(justification_id)

      result = controller.send(:remove_missing_absence_justifications, daily_frequency_students_params)

      expect(result).to eq([])
      expect(daily_frequency_students_params[:students_attributes]['0'][:absence_justification_student_id])
        .to eq(justification_id)
    end

    it 'nullifies the missing link and returns the affected student' do
      daily_frequency_students_params = students_params(AbsenceJustificationsStudent.unscoped.maximum(:id).to_i + 1)

      result = controller.send(:remove_missing_absence_justifications, daily_frequency_students_params)

      expect(result).to eq([student.id])
      expect(daily_frequency_students_params[:students_attributes]['0'][:absence_justification_student_id])
        .to be_nil
    end

    it 'ignores blank and -1 markers' do
      daily_frequency_students_params = ActionController::Parameters.new(
        students_attributes: {
          '0' => { student_id: student.id, absence_justification_student_id: '' },
          '1' => { student_id: other_student.id, absence_justification_student_id: '-1' }
        }
      )

      result = controller.send(:remove_missing_absence_justifications, daily_frequency_students_params)

      expect(result).to eq([])
      expect(daily_frequency_students_params[:students_attributes]['0'][:absence_justification_student_id])
        .to eq('')
      expect(daily_frequency_students_params[:students_attributes]['1'][:absence_justification_student_id])
        .to eq('-1')
    end
  end

  describe '#warn_students_without_absence_justification' do
    let(:student) { create(:student) }

    it 'names a discarded student' do
      student.discard

      controller.send(:warn_students_without_absence_justification, [student.id], classroom.id)

      expect(flash[:warning]).to include(student.name)
    end
  end

  describe '#check_and_preserve_existing_justifications' do
    # Esse teste verifica que o controller chama o AbsenceJustificationPreserver corretamente
    let(:frequency_date) { school_calendar.steps.first.start_at }
    let(:student) { create(:student) }
    let(:student_enrollment) { create(:student_enrollment, student: student) }
    let!(:student_enrollment_classroom) do
      create(
        :student_enrollment_classroom,
        student_enrollment: student_enrollment,
        classrooms_grade: classrooms_grade
      )
    end

    let(:daily_frequency_students_params) do
      {
        class_number: 1,
        students_attributes: {
          '0' => {
            student_id: student.id,
            present: true,
            absence_justification_student_id: nil
          }
        }
      }
    end

    let(:daily_frequency_attributes) do
      {
        frequency_date: frequency_date,
        classroom_id: classroom.id,
        period: Periods::MATUTINAL
      }
    end

    it 'calls AbsenceJustificationPreserver with correct parameters' do
      expect(AbsenceJustificationPreserver).to receive(:call).with(
        frequency_date: frequency_date,
        classroom_id: classroom.id,
        period: Periods::MATUTINAL,
        class_number: 1,
        student_ids: [student.id]
      ).and_return({})

      controller.send(
        :check_and_preserve_existing_justifications,
        daily_frequency_students_params,
        daily_frequency_attributes
      )
    end

    it 'applies justifications returned by the service' do
      justification_id = 999

      allow(AbsenceJustificationPreserver).to receive(:call).and_return(
        student.id => justification_id
      )

      controller.send(
        :check_and_preserve_existing_justifications,
        daily_frequency_students_params,
        daily_frequency_attributes
      )

      student_data = daily_frequency_students_params[:students_attributes]['0']
      expect(student_data[:present]).to be false
      expect(student_data[:absence_justification_student_id]).to eq(justification_id)
    end
  end
end
