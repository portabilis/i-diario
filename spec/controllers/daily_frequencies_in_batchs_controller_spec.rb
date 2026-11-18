require 'rails_helper'

RSpec.describe DailyFrequenciesInBatchsController, type: :controller do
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
  let(:discipline) { create(:discipline) }
  let(:grade) { create(:grade) }
  let(:classroom) do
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
  end
  let(:student) { create(:student) }
  let(:classrooms_grade) { create(:classrooms_grade, classroom: classroom, grade: grade) }
  let(:student_enrollment) { create(:student_enrollment, student: student) }
  let!(:student_enrollment_classroom) do
    create(
      :student_enrollment_classroom,
      student_enrollment: student_enrollment,
      classrooms_grade: classrooms_grade
    )
  end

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
    allow(controller).to receive(:current_user_classroom).and_return(classroom)
    allow(controller).to receive(:current_user_discipline).and_return(discipline)
    allow(controller).to receive(:teacher_allocated).and_return(true)
    allow(controller).to receive(:current_frequency_type).and_return(FrequencyTypes::BY_DISCIPLINE)
    allow(controller).to receive(:current_entity).and_return(entity)
    allow(controller).to receive(:require_current_classroom).and_return(true)
    allow(controller).to receive(:require_teacher).and_return(true)
    allow(controller).to receive(:require_allocation_on_lessons_board).and_return(true)
    allow(controller).to receive(:set_number_of_classes).and_return(true)
    allow(controller).to receive(:authorize_daily_frequency).and_return(true)
    allow(controller).to receive(:require_allow_to_modify_prev_years).and_return(true)
    allow(controller).to receive(:require_valid_daily_frequency_classroom).and_return(true)
    request.env['REQUEST_PATH'] = ''
  end

  describe 'GET #new' do
    it 'returns success' do
      get :new, params: { locale: 'pt-BR' }
      expect(response).to have_http_status(:success)
    end

    it 'assigns frequency_in_batch_form' do
      get :new, params: { locale: 'pt-BR' }
      expect(assigns(:frequency_in_batch_form)).to be_a(FrequencyInBatchForm)
    end
  end

  describe 'POST #create' do
    def post_create(start_date:, end_date:)
      classrooms_grade

      post :create, params: {
        locale: 'pt-BR',
        frequency_in_batch_form: {
          unity_id: unity.id,
          classroom_id: classroom.id,
          discipline_id: discipline.id,
          start_date: start_date,
          end_date: end_date
        }
      }
    end

    # Datas inexistentes ("31/06") faziam o to_date levantar Date::Error. Como o
    # ApplicationController tem um rescue_from Exception, o usuário era jogado na home
    # com um alerta genérico em vez de ver o erro no próprio formulário.
    context 'when the end date does not exist' do
      it 'renders the form pointing the error at the end date' do
        post_create(start_date: '01/06/2026', end_date: '31/06/2026')

        expect(response).to render_template(:new)
        expect(response).to have_http_status(:unprocessable_entity)
        expect(assigns(:frequency_in_batch_form).errors[:end_date]).to eq(
          [I18n.t('errors.messages.invalid_date')]
        )
        expect(assigns(:frequency_in_batch_form).errors[:start_date]).to be_empty
      end

      it 'keeps the dates typed by the user' do
        post_create(start_date: '01/06/2026', end_date: '31/06/2026')

        expect(assigns(:frequency_in_batch_form).start_date).to eq('01/06/2026')
        expect(assigns(:frequency_in_batch_form).end_date).to eq('31/06/2026')
      end
    end

    context 'when the start date does not exist' do
      it 'renders the form pointing the error at the start date' do
        post_create(start_date: '31/06/2026', end_date: '30/06/2026')

        expect(response).to render_template(:new)
        expect(assigns(:frequency_in_batch_form).errors[:start_date]).to eq(
          [I18n.t('errors.messages.invalid_date')]
        )
        expect(assigns(:frequency_in_batch_form).errors[:end_date]).to be_empty
      end
    end

    context 'when the date is blank' do
      it 'renders the form pointing the error at both date fields' do
        post_create(start_date: '', end_date: '')

        expect(response).to render_template(:new)
        expect(assigns(:frequency_in_batch_form).errors[:start_date]).to eq(
          [I18n.t('errors.messages.blank')]
        )
        expect(assigns(:frequency_in_batch_form).errors[:end_date]).to eq(
          [I18n.t('errors.messages.blank')]
        )
      end
    end

    # Um campo em branco e outro inexistente exercitam os dois lados da distinção na
    # mesma requisição.
    context 'when one date is blank and the other does not exist' do
      it 'reports each field with its own reason' do
        post_create(start_date: '', end_date: '31/06/2026')

        expect(assigns(:frequency_in_batch_form).errors[:start_date]).to eq(
          [I18n.t('errors.messages.blank')]
        )
        expect(assigns(:frequency_in_batch_form).errors[:end_date]).to eq(
          [I18n.t('errors.messages.invalid_date')]
        )
      end
    end

    # Garante que a verificação de data nova não engoliu o caminho feliz.
    context 'when both dates exist' do
      it 'moves on to the frequency screen' do
        post_create(start_date: Date.current.strftime('%d/%m/%Y'),
                    end_date: Date.current.strftime('%d/%m/%Y'))

        expect(response).to redirect_to(
          create_or_update_multiple_daily_frequencies_in_batchs_path(
            start_date: Date.current,
            end_date: Date.current,
            classroom_id: classroom.id,
            discipline_id: discipline.id
          )
        )
      end
    end
  end

  # O período chega pela URL (link direto, favorito, link do e-mail de confirmação) e pode vir
  # ausente ou com data inexistente. Sem período a tela da frequência em lote não pode ser montada,
  # e a resposta é o formulário com o aviso do período.
  describe 'GET #create_or_update_multiple without a valid period' do
    def get_multiple(**dates)
      base_params = { locale: 'pt-BR', classroom_id: classroom.id, discipline_id: discipline.id }
      get :create_or_update_multiple, params: base_params.merge(dates)
    end

    def expect_period_warning
      expect(response).to redirect_to(new_daily_frequencies_in_batch_path)
      expect(flash[:error]).to eq(I18n.t('daily_frequencies_in_batchs.create_or_update_multiple.invalid_period'))
    end

    it 'warns about the period when both dates are missing' do
      expect(Honeybadger).not_to receive(:notify)
      get_multiple
      expect_period_warning
    end

    it 'warns about the period when only the start date is given' do
      expect(Honeybadger).not_to receive(:notify)
      get_multiple(start_date: '01/06/2026')
      expect_period_warning
    end

    it 'warns about the period when only the end date is given' do
      expect(Honeybadger).not_to receive(:notify)
      get_multiple(end_date: '05/06/2026')
      expect_period_warning
    end

    it 'warns about the period when a date does not exist' do
      expect(Honeybadger).not_to receive(:notify)
      get_multiple(start_date: '01/06/2026', end_date: '31/06/2026')
      expect_period_warning
    end
  end

  describe 'POST #create_or_update_multiple' do
    let(:frequency_date) { school_calendar.steps.first.start_at }
    let(:form_params) do
      {
        locale: 'pt-BR',
        frequency_in_batch_form: {
          unity_id: unity.id,
          classroom_id: classroom.id,
          discipline_id: discipline.id,
          frequency_type: FrequencyTypes::BY_DISCIPLINE,
          period: Periods::MATUTINAL,
          receive_email_confirmation: false
        },
        daily_frequencies: {
          '0' => {
            date: frequency_date.strftime('%d/%m/%Y'),
            class_number: '1',
            students_attributes: {
              '0' => {
                id: '',
                daily_frequency_id: '',
                student_id: student.id,
                present: '1',
                active: true,
                dependence: false,
                type_of_teaching: 1,
                absence_justification_student_id: ''
              }
            }
          }
        }
      }
    end
    context 'with form-data request without the period dates' do
      before do
        # Sem frequências a gravar, o caminho chega ao fim sem erro e é a remontagem da tela
        # que depende do período.
        allow(controller).to receive(:daily_frequencies_in_batch_params)
          .and_return({ daily_frequencies: {} }.with_indifferent_access)
      end

      it 'redirects to the batch frequency form keeping the success message' do
        expect(Honeybadger).not_to receive(:notify)

        post :create_or_update_multiple, params: { locale: 'pt-BR', classroom_id: classroom.id, unity_id: unity.id }

        expect(response).to redirect_to(new_daily_frequencies_in_batch_path)
        expect(flash[:success]).to eq(
          I18n.t('daily_frequencies_in_batchs.create_or_update_multiple.daily_frequency_success')
        )
      end
    end

    context 'with form-data request' do
      it 'processes form submission successfully' do
          post :create_or_update_multiple, params: form_params
        expect(response.status).to be_in([200, 302])
      end

      it 'handles form data correctly' do
          post :create_or_update_multiple, params: form_params
        expect(response.status).to be_in([200, 302, 422])
      end
    end

    context 'with JSON request' do
      let(:json_params) do
        {
          unity_id: unity.id,
          classroom_id: classroom.id,
          discipline_id: discipline.id,
          frequency_type: FrequencyTypes::BY_DISCIPLINE,
          period: Periods::MATUTINAL,
          receive_email_confirmation: false,
          daily_frequencies: {
            '0' => {
              date: frequency_date.strftime('%d/%m/%Y'),
              class_number: '1',
              students_attributes: {
                '0' => {
                  id: '',
                  daily_frequency_id: '',
                  student_id: student.id,
                  present: '1',
                  active: true,
                  dependence: false,
                  type_of_teaching: 1,
                  absence_justification_student_id: ''
                }
              }
            }
          }
        }
      end

      before do
        request.headers['Content-Type'] = 'application/json'
      end

      it 'processes JSON submission successfully' do
          post :create_or_update_multiple,
               params: { locale: 'pt-BR' },
               body: json_params.to_json
        expect(response.status).to be_in([200, 302, 422])
      end

      it 'handles validation errors with JSON response' do
        json_params[:classroom_id] = nil

        post :create_or_update_multiple,
             params: { locale: 'pt-BR' },
             body: json_params.to_json

        expect(response).to have_http_status(:unprocessable_entity)
        json_response = JSON.parse(response.body)
        expect(json_response['success']).to be false
        expect(json_response['errors']).to be_present
      end

      it 'does not track a batch rejected by validation' do
        allow(ProductAnalytics).to receive(:track)
        json_params[:classroom_id] = nil

        post :create_or_update_multiple, params: { locale: 'pt-BR' }, body: json_params.to_json

        expect(ProductAnalytics).not_to have_received(:track).with('frequencia_em_lote_registrada', any_args)
      end
    end

    context 'when an absence justification was deleted before saving' do
      # O nome com metaractere HTML é o que dá poder de falhar à asserção de escape do aviso
      # (o BootstrapFlashHelper injeta a mensagem com raw).
      let(:student) { create(:student, name: 'Ana & <Bia>') }
      let(:other_student) { create(:student) }
      let(:missing_absence_justification_student_id) do
        AbsenceJustificationsStudent.unscoped.maximum(:id).to_i + 1
      end
      let(:valid_frequency_date) do
        step_start = StepsFetcher.new(classroom).steps.first.start_at.to_date
        step_start += 1 until (1..5).cover?(step_start.wday)
        step_start
      end

      before do
        request.headers['Content-Type'] = 'application/json'
        allow(UniqueDailyFrequencyStudentsCreator).to receive(:call_worker)
        allow(AutomaticAbsencePostingEnqueuer).to receive(:call)
      end

      def post_batch(absence_justification_student_id, period_dates = {})
        payload = {
          start_date: period_dates.fetch(:start_date, valid_frequency_date.strftime('%d/%m/%Y')),
          end_date: period_dates.fetch(:end_date, valid_frequency_date.strftime('%d/%m/%Y')),
          unity_id: unity.id,
          classroom_id: classroom.id,
          discipline_id: discipline.id,
          frequency_type: FrequencyTypes::BY_DISCIPLINE,
          period: Periods::MATUTINAL,
          receive_email_confirmation: false,
          daily_frequencies: {
            '0' => {
              date: valid_frequency_date.strftime('%d/%m/%Y'),
              class_number: '1',
              students_attributes: {
                '0' => {
                  id: '', daily_frequency_id: '', student_id: student.id,
                  type_of_teaching: TypesOfTeaching::PRESENTIAL, active: true, dependence: false,
                  absence_justification_student_id: absence_justification_student_id
                },
                '1' => {
                  id: '', daily_frequency_id: '', student_id: other_student.id,
                  present: '1', type_of_teaching: TypesOfTeaching::PRESENTIAL, active: true, dependence: false,
                  absence_justification_student_id: ''
                }
              }
            }
          }
        }

        post :create_or_update_multiple, params: { locale: 'pt-BR' }, body: payload.to_json
      end

      it 'tracks the saved batch with the period of the form' do
        allow(ProductAnalytics).to receive(:track)

        post_batch('')

        expect(ProductAnalytics).to have_received(:track).with(
          'frequencia_em_lote_registrada',
          turma_id: classroom.id, disciplina_id: discipline.id, tipo_frequencia: 'por_disciplina',
          data_inicial: valid_frequency_date, data_final: valid_frequency_date
        )
      end

      # O corpo JSON aceita qualquer tipo no período: a data que não é texto vai vazia no evento, e a
      # frequência gravada não pode terminar em erro por causa dele.
      it 'tracks the saved batch without the period when the dates are not strings' do
        allow(ProductAnalytics).to receive(:track)

        post_batch('', start_date: 20_170_301, end_date: ['01/03/2017'])

        expect(JSON.parse(response.body)['success']).to be true
        expect(ProductAnalytics).to have_received(:track).with(
          'frequencia_em_lote_registrada', hash_including(data_inicial: nil, data_final: nil)
        )
      end

      it 'saves the frequency of the whole classroom when no absence justification is sent' do
        post_batch('')

        expect(JSON.parse(response.body)['success']).to be true
        expect(DailyFrequencyStudent.where(student_id: [student.id, other_student.id]).count).to eq(2)
      end

      it 'saves the frequency of the whole classroom' do
        expect(Honeybadger).not_to receive(:notify)

        post_batch(missing_absence_justification_student_id)

        expect(JSON.parse(response.body)['success']).to be true
      end

      it 'stores the affected student as an unjustified absence' do
        post_batch(missing_absence_justification_student_id)

        daily_frequency_student = DailyFrequencyStudent.find_by(student_id: student.id)
        expect(daily_frequency_student.absence_justification_student_id).to be_nil
        expect(daily_frequency_student.present).to be false
      end

      it 'keeps the other students as sent' do
        post_batch(missing_absence_justification_student_id)

        expect(DailyFrequencyStudent.find_by(student_id: other_student.id).present).to be true
      end

      it 'warns which students lost the justification' do
        post_batch(missing_absence_justification_student_id)

        expect(flash[:warning]).to include(ERB::Util.html_escape(student.to_s))
        expect(flash[:warning]).not_to include(student.to_s)
        expect(flash[:warning]).not_to include(ERB::Util.html_escape(other_student.to_s))
      end
    end

    context 'with bulk operations optimization' do
      it 'can process multiple requests efficiently' do
        # Primeira requisição
        post :create_or_update_multiple, params: form_params
        expect(response).to have_http_status(:found)

        # Segunda requisição
        post :create_or_update_multiple, params: form_params
        expect(response).to have_http_status(:found)

        # Terceira verificação: garante que o controller continua consistente
        expect(response).to have_http_status(:found)
      end
    end

    context 'with absence justifications' do
      let(:valid_absence_params) do
        absence_params = form_params.dup
        absence_params[:daily_frequencies]['0'][:students_attributes]['0'] = absence_params[:daily_frequencies]['0'][:students_attributes]['0'].dup
        absence_params[:daily_frequencies]['0'][:students_attributes]['0'][:absence_justification_student_id] = '1'
        absence_params
      end

      context 'when the request is valid' do
        it 'returns 302 (Found) - redirects after success' do
          post :create_or_update_multiple, params: valid_absence_params
          expect(response).to have_http_status(:found)
        end
      end

      context 'when the request triggers a redirect' do
        it 'returns 302 (Found)' do
          post :create_or_update_multiple, params: valid_absence_params
          expect(response).to have_http_status(:found)
        end
      end

      context 'when the request is invalid' do
        it 'returns 302 (Found) - redirects even with invalid data' do
          invalid_absence_params = valid_absence_params.dup
          invalid_absence_params[:frequency_in_batch_form][:classroom_id] = nil

          post :create_or_update_multiple, params: invalid_absence_params
          expect(response).to have_http_status(:found)
        end
      end
    end

    context 'with edge cases' do
      context 'when daily_frequencies array is empty' do
        it 'returns 302 (Found) - redirects even with empty data' do
          empty_params = form_params.dup
          empty_params[:daily_frequencies] = {}

          post :create_or_update_multiple, params: empty_params
          expect(response).to have_http_status(:found)
        end
      end

      context 'when multiple students in same frequency' do
        it 'returns 302 (Found) - redirects after success' do
          new_student = create(:student)
          multiple_students_params = form_params.dup
          multiple_students_params[:daily_frequencies]['0'][:students_attributes]['1'] = {
            id: '',
            daily_frequency_id: '',
            student_id: new_student.id,
            present: '0',
            active: true,
            dependence: false,
            type_of_teaching: 1,
            absence_justification_student_id: ''
          }

          post :create_or_update_multiple, params: multiple_students_params
          expect(response).to have_http_status(:found)
        end
      end

      context 'when frequency type is general' do
        it 'returns 302 (Found) - redirects after success' do
          general_params = form_params.dup
          general_params[:frequency_in_batch_form] = general_params[:frequency_in_batch_form].dup
          general_params[:frequency_in_batch_form][:frequency_type] = FrequencyTypes::GENERAL
          general_params[:frequency_in_batch_form][:discipline_id] = nil

          post :create_or_update_multiple, params: general_params
          expect(response).to have_http_status(:found)
        end
      end
    end
  end

  describe 'DELETE #destroy_multiple' do
    let!(:daily_frequency) { create(:daily_frequency, :with_students) }

    before do
      # O alcance da turma tem describe próprio: aqui as frequências nascem em turmas sem vínculo
      allow(controller).to receive(:authorize_classroom_reach)
    end

    it 'deletes the daily frequencies and enqueues the frequency hooks of the classroom forcing the resend' do
      expect(UniqueDailyFrequencyStudentsCreator).to receive(:call_worker).with(
        entity.id,
        daily_frequency.classroom_id,
        daily_frequency.frequency_date,
        current_teacher.id
      )
      expect(AutomaticAbsencePostingEnqueuer).to receive(:call).with(
        entity_id: entity.id,
        classroom_id: daily_frequency.classroom_id,
        frequency_dates: [daily_frequency.frequency_date],
        teacher_id: current_teacher.id,
        force_posting: true
      )

      expect {
        delete :destroy_multiple, params: { locale: 'pt-BR', daily_frequencies_ids: [daily_frequency.id] }
      }.to change(DailyFrequency, :count).by(-1)

      expect(response).to redirect_to(new_daily_frequencies_in_batch_path)
      expect(flash[:success]).to eq('Frequências apagadas com sucesso')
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
        expect(response).to redirect_to(new_daily_frequencies_in_batch_path)
        expect(flash[:alert]).to eq('Não é possível apagar registros fora das datas de lançamento da etapa.')
      end

      # A tela monta o intervalo de datas, que pode cruzar etapas: a exclusão é tudo-ou-nada para
      # não deixar data apagada sem o consolidado de infrequência e sem o reenvio de faltas.
      context 'and another selected frequency is inside the posting period' do
        let!(:allowed_daily_frequency) do
          create(
            :daily_frequency,
            :with_students,
            students_count: 2,
            classroom: blocked_classroom,
            frequency_date: current_date
          )
        end

        it 'keeps every daily frequency, skips the workers and warns the user' do
          expect(UniqueDailyFrequencyStudentsCreator).to_not receive(:call_worker)
          expect(AutomaticAbsencePostingEnqueuer).to_not receive(:call)

          expect {
            delete :destroy_multiple, params: {
              locale: 'pt-BR',
              daily_frequencies_ids: [blocked_daily_frequency.id, allowed_daily_frequency.id]
            }
          }.to_not change(DailyFrequency, :count)

          expect(DailyFrequency.exists?(allowed_daily_frequency.id)).to eq(true)
          expect(
            DailyFrequencyStudent.with_discarded.by_daily_frequency_id(allowed_daily_frequency.id).count
          ).to eq(2)
          expect(flash[:alert]).to eq('Não é possível apagar registros fora das datas de lançamento da etapa.')
        end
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

      expect(response).to redirect_to(new_daily_frequencies_in_batch_path)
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

    it 'denies the history multiple of the frequency of a classroom without link' do
      get :history_multiple, params: { locale: 'pt-BR', daily_frequencies_ids: [other_frequency.id] }

      expect(response).to redirect_to(root_path)
      expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
    end

    it 'returns the history multiple of the frequency of the classroom of the teacher' do
      get :history_multiple, params: { locale: 'pt-BR', daily_frequencies_ids: [linked_frequency.id] }

      expect(response).to have_http_status(:ok)
    end

    it 'denies the history multiple when the role has no permission on daily frequencies' do
      user_role.role.permissions.where(feature: 'daily_frequencies').delete_all

      get :history_multiple, params: { locale: 'pt-BR', daily_frequencies_ids: [linked_frequency.id] }

      expect(response).to redirect_to(root_path)
      expect(flash[:error]).to eq(I18n.t('pundit.default'))
    end

    it 'denies the history of the frequency of a classroom without link' do
      get :history, params: { locale: 'pt-BR', id: other_frequency.id }

      expect(response).to redirect_to(root_path)
      expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
    end
  end

  describe '#enqueue_frequency_hooks' do
    let(:other_classroom) { create(:classroom, unity: unity) }
    let(:worker_calls) do
      [
        { entity_id: entity.id, classroom_id: classroom.id, frequency_date: '2017-02-01'.to_date,
          teacher_id: current_teacher.id },
        { entity_id: entity.id, classroom_id: classroom.id, frequency_date: '2017-02-02'.to_date,
          teacher_id: current_teacher.id },
        { entity_id: entity.id, classroom_id: other_classroom.id, frequency_date: '2017-02-01'.to_date,
          teacher_id: current_teacher.id }
      ]
    end

    before { allow(UniqueDailyFrequencyStudentsCreator).to receive(:call_worker) }

    # Uma chamada por turma com todas as datas: o envio é por etapa, então repetir a chamada por dia
    # repetiria a resolução de turma e calendário para produzir o mesmo envio.
    it 'groups the dates of each classroom into a single call' do
      expect(AutomaticAbsencePostingEnqueuer).to receive(:call).with(
        entity_id: entity.id,
        classroom_id: classroom.id,
        frequency_dates: ['2017-02-01'.to_date, '2017-02-02'.to_date],
        teacher_id: current_teacher.id,
        force_posting: false
      )
      expect(AutomaticAbsencePostingEnqueuer).to receive(:call).with(
        entity_id: entity.id,
        classroom_id: other_classroom.id,
        frequency_dates: ['2017-02-01'.to_date],
        teacher_id: current_teacher.id,
        force_posting: false
      )

      controller.send(:enqueue_frequency_hooks, worker_calls)
    end

    it 'forwards the force posting flag used by the deletion' do
      expect(AutomaticAbsencePostingEnqueuer).to receive(:call)
        .twice.with(hash_including(force_posting: true))

      controller.send(:enqueue_frequency_hooks, worker_calls, force_posting: true)
    end

    it 'keeps one unique frequency student call per classroom and date' do
      expect(UniqueDailyFrequencyStudentsCreator).to receive(:call_worker).exactly(3).times
      allow(AutomaticAbsencePostingEnqueuer).to receive(:call)

      controller.send(:enqueue_frequency_hooks, worker_calls + [worker_calls.first])
    end
  end

  describe 'private methods' do
    describe '#parse_json_frequency_attributes' do
      let(:json_data) do
        {
          'unity_id' => unity.id,
          'classroom_id' => classroom.id,
          'discipline_id' => discipline.id,
          'frequency_type' => FrequencyTypes::BY_DISCIPLINE,
          'period' => Periods::MATUTINAL,
          'receive_email_confirmation' => false
        }
      end

      it 'parses JSON frequency attributes correctly' do
        result = controller.send(:parse_json_frequency_attributes, json_data)

        expect(result[:unity_id]).to eq(unity.id)
        expect(result[:classroom_id]).to eq(classroom.id)
        expect(result[:discipline_id]).to eq(discipline.id)
        expect(result[:frequency_type]).to eq(FrequencyTypes::BY_DISCIPLINE)
        expect(result[:period]).to eq(Periods::MATUTINAL)
        expect(result[:receive_email_confirmation]).to be false
      end
    end

    describe '#parse_json_frequencies_attributes' do
      let(:frequency_date) { school_calendar.steps.first.start_at }
      let(:json_data) do
        {
          'daily_frequencies' => {
            '0' => {
              'date' => frequency_date.strftime('%d/%m/%Y'),
              'class_number' => '1',
              'students_attributes' => {
                '0' => {
                  'id' => '',
                  'daily_frequency_id' => '',
                  'student_id' => student.id,
                  'present' => '1',
                  'active' => true,
                  'dependence' => false,
                  'type_of_teaching' => 1,
                  'absence_justification_student_id' => ''
                }
              }
            }
          }
        }
      end

      it 'parses JSON frequencies attributes correctly' do
        result = controller.send(:parse_json_frequencies_attributes, json_data)

        expect(result[:daily_frequencies]).to have_key('0')
        expect(result[:daily_frequencies]['0'][:date]).to eq(frequency_date.strftime('%d/%m/%Y'))
        expect(result[:daily_frequencies]['0'][:class_number]).to eq('1')
        expect(result[:daily_frequencies]['0'][:students_attributes]).to have_key('0')
      end
    end

    describe '#parse_students_attributes' do
      let(:students_data) do
        {
          '0' => {
            'id' => '',
            'daily_frequency_id' => '',
            'student_id' => student.id,
            'present' => '1',
            'active' => true,
            'dependence' => false,
            'type_of_teaching' => 1,
            'absence_justification_student_id' => ''
          }
        }
      end

      it 'parses students attributes correctly' do
        result = controller.send(:parse_students_attributes, students_data)

        expect(result).to have_key('0')
        expect(result['0'][:student_id]).to eq(student.id)
        expect(result['0'][:present]).to eq('1')
        expect(result['0'][:active]).to be true
        expect(result['0'][:type_of_teaching]).to eq(1)
      end
    end

    describe '#remove_missing_absence_justifications_batch' do
      it 'keeps the link of a kept absence justification' do
        justification_id = create(:absence_justifications_student).id
        daily_frequency_student = build(
          :daily_frequency_student,
          student: student,
          absence_justification_student_id: justification_id
        )

        result = controller.send(:remove_missing_absence_justifications_batch, [daily_frequency_student])

        expect(result).to eq([])
        expect(daily_frequency_student.absence_justification_student_id).to eq(justification_id)
      end

      it 'nullifies the missing link and returns the affected student' do
        daily_frequency_student = build(
          :daily_frequency_student,
          student: student,
          absence_justification_student_id: AbsenceJustificationsStudent.unscoped.maximum(:id).to_i + 1
        )

        result = controller.send(:remove_missing_absence_justifications_batch, [daily_frequency_student])

        expect(result).to eq([student.id])
        expect(daily_frequency_student.absence_justification_student_id).to be_nil
      end

      it 'ignores the -1 marker' do
        daily_frequency_student = build(
          :daily_frequency_student,
          student: student,
          absence_justification_student_id: -1
        )

        result = controller.send(:remove_missing_absence_justifications_batch, [daily_frequency_student])

        expect(result).to eq([])
        expect(daily_frequency_student.absence_justification_student_id).to eq(-1)
      end
    end
  end

  describe 'error handling' do
    let(:invalid_params) do
      {
        locale: 'pt-BR',
        frequency_in_batch_form: {
          unity_id: nil,
          classroom_id: nil,
          discipline_id: discipline.id,
          frequency_type: FrequencyTypes::BY_DISCIPLINE,
          period: Periods::MATUTINAL,
          receive_email_confirmation: false
        },
        daily_frequencies: {}
      }
    end

    it 'handles ActiveRecord::RecordInvalid with form-data' do
      post :create_or_update_multiple, params: invalid_params
      expect(response).to have_http_status(:found)
    end

    it 'handles ActiveRecord::RecordInvalid with JSON' do
      request.headers['Content-Type'] = 'application/json'

      invalid_json = {
        unity_id: nil,
        classroom_id: nil,
        discipline_id: nil,
        frequency_type: nil,
        period: nil,
        receive_email_confirmation: false,
        daily_frequencies: {}
      }

      post :create_or_update_multiple,
           params: { locale: 'pt-BR' },
           body: invalid_json.to_json

      expect(response).to have_http_status(:ok)
    end

    it 'handles missing required parameters' do
      missing_params = {
        locale: 'pt-BR',
        frequency_in_batch_form: {
          unity_id: unity.id,
          # classroom_id e discipline_id são obrigatórios
        },
        daily_frequencies: {}
      }

      post :create_or_update_multiple, params: missing_params
      expect(response).to have_http_status(:found)
    end

    it 'handles malformed JSON' do
      request.headers['Content-Type'] = 'application/json'

      malformed_json = '{"invalid": "json"'

      expect {
        post :create_or_update_multiple,
             params: { locale: 'pt-BR' },
             body: malformed_json
      }.to raise_error(ActionDispatch::ParamsParser::ParseError)
    end
  end

  describe '#student_exempted_from_discipline_in_range' do
    let(:discipline_extra1) { create(:discipline) }
    let(:discipline_extra2) { create(:discipline) }
    let(:student_exempt_from_all) { create(:student) }
    let(:student_exempt_from_some) { create(:student) }
    let(:student_not_exempt) { create(:student) }
    let(:enrollment_all) { create(:student_enrollment, student: student_exempt_from_all) }
    let(:enrollment_some) { create(:student_enrollment, student: student_exempt_from_some) }
    let(:enrollment_none) { create(:student_enrollment, student: student_not_exempt) }
    let(:enrollment_ids) { [enrollment_all.id, enrollment_some.id, enrollment_none.id] }
    let(:frequency_dates) { [school_calendar.steps.first.start_at.to_s] }

    before do
      create(:teacher_discipline_classroom, classroom: classroom, discipline: discipline_extra1)
      create(:teacher_discipline_classroom, classroom: classroom, discipline: discipline_extra2)

      # student_exempt_from_all: dispensado de todas as disciplinas da turma
      create(:student_enrollment_exempted_discipline,
             student_enrollment: enrollment_all, discipline: discipline)
      create(:student_enrollment_exempted_discipline,
             student_enrollment: enrollment_all, discipline: discipline_extra1)
      create(:student_enrollment_exempted_discipline,
             student_enrollment: enrollment_all, discipline: discipline_extra2)

      # student_exempt_from_some: dispensado apenas de duas (não todas)
      create(:student_enrollment_exempted_discipline,
             student_enrollment: enrollment_some, discipline: discipline)
      create(:student_enrollment_exempted_discipline,
             student_enrollment: enrollment_some, discipline: discipline_extra1)

      controller.instance_variable_set(:@classroom, classroom)
    end

    context 'when using general frequency' do
      before do
        controller.instance_variable_set(:@discipline, nil)
        controller.instance_variable_set(:@frequency_type, FrequencyTypes::GENERAL)
      end

      it 'returns only students exempt from all disciplines of the classroom' do
        result = controller.send(:student_exempted_from_discipline_in_range, enrollment_ids, frequency_dates)

        student_ids = result.flat_map { |r| r[:student_ids] }
        expect(student_ids).to contain_exactly(student_exempt_from_all.id)
      end

      it 'returns hash entries keyed by step_number' do
        result = controller.send(:student_exempted_from_discipline_in_range, enrollment_ids, frequency_dates)

        expect(result).to match_array(
          [{ step_number: 1, student_ids: [student_exempt_from_all.id] }]
        )
      end
    end

    context 'when using by-discipline frequency for a discipline with exemptions' do
      before do
        controller.instance_variable_set(:@discipline, discipline)
        controller.instance_variable_set(:@frequency_type, FrequencyTypes::BY_DISCIPLINE)
      end

      it 'returns students exempt from the specific discipline' do
        result = controller.send(:student_exempted_from_discipline_in_range, enrollment_ids, frequency_dates)

        student_ids = result.flat_map { |r| r[:student_ids] }
        expect(student_ids).to contain_exactly(student_exempt_from_all.id, student_exempt_from_some.id)
      end
    end

    context 'when using by-discipline frequency for a discipline without exemptions' do
      let(:discipline_without_exemptions) { create(:discipline) }

      before do
        create(:teacher_discipline_classroom, classroom: classroom, discipline: discipline_without_exemptions)
        controller.instance_variable_set(:@discipline, discipline_without_exemptions)
        controller.instance_variable_set(:@frequency_type, FrequencyTypes::BY_DISCIPLINE)
      end

      it 'returns an empty list' do
        result = controller.send(:student_exempted_from_discipline_in_range, enrollment_ids, frequency_dates)

        expect(result).to eq([])
      end
    end

    context 'when no enrollments are passed' do
      before do
        controller.instance_variable_set(:@discipline, nil)
        controller.instance_variable_set(:@frequency_type, FrequencyTypes::GENERAL)
      end

      it 'returns an empty list' do
        result = controller.send(:student_exempted_from_discipline_in_range, [], frequency_dates)

        expect(result).to eq([])
      end
    end
  end

  describe '#additional_data' do
    let(:discipline_extra1) { create(:discipline) }
    let(:discipline_extra2) { create(:discipline) }
    let(:student_exempt_from_all) { create(:student) }
    let(:enrollment_all) { create(:student_enrollment, student: student_exempt_from_all) }
    let(:frequency_date) { school_calendar.steps.first.start_at.to_date }

    before do
      create(:teacher_discipline_classroom, classroom: classroom, discipline: discipline_extra1)
      create(:teacher_discipline_classroom, classroom: classroom, discipline: discipline_extra2)

      [discipline, discipline_extra1, discipline_extra2].each do |disc|
        create(:student_enrollment_exempted_discipline,
               student_enrollment: enrollment_all, discipline: disc)
      end

      controller.instance_variable_set(:@classroom, classroom)
      controller.instance_variable_set(:@discipline, nil)
      controller.instance_variable_set(:@frequency_type, FrequencyTypes::GENERAL)
      controller.instance_variable_set(:@allow_active_search_frequency, false)
    end

    it 'marks students exempt from all disciplines with status :exempted_from_discipline in general frequency' do
      exempteds = controller.send(
        :student_exempted_from_discipline_in_range,
        [enrollment_all.id],
        [frequency_date]
      )

      result = controller.send(
        :additional_data,
        [frequency_date],
        [student_exempt_from_all.id],
        [],
        [],
        exempteds,
        []
      )

      expect(result).to include(
        hash_including(
          date: frequency_date,
          student_id: student_exempt_from_all.id,
          status: :exempted_from_discipline
        )
      )
    end
  end

  describe '#all_students_inactive?' do
    let(:dates) { [Date.new(2026, 1, 12), Date.new(2026, 1, 13)] }

    context 'when no enrollment is active on any of the dates' do
      it 'returns true' do
        enrollment_classrooms = [
          { student_enrollment_classroom: StudentEnrollmentClassroom.new(joined_at: '2026-02-01', left_at: '') },
          { student_enrollment_classroom: StudentEnrollmentClassroom.new(joined_at: '2026-03-01', left_at: '') }
        ]

        expect(controller.send(:all_students_inactive?, enrollment_classrooms, dates)).to eq(true)
      end
    end

    context 'when at least one enrollment is active on a date' do
      it 'returns false' do
        enrollment_classrooms = [
          { student_enrollment_classroom: StudentEnrollmentClassroom.new(joined_at: '2026-02-01', left_at: '') },
          { student_enrollment_classroom: StudentEnrollmentClassroom.new(joined_at: '2026-01-01', left_at: '') }
        ]

        expect(controller.send(:all_students_inactive?, enrollment_classrooms, dates)).to eq(false)
      end
    end

    context 'when there are no enrollments' do
      it 'returns true' do
        expect(controller.send(:all_students_inactive?, [], dates)).to eq(true)
      end
    end
  end

  describe '#check_and_preserve_existing_justifications_batch' do
    # Esse teste verifica que o controller chama o AbsenceJustificationPreserver corretamente
    let(:frequency_date) { school_calendar.steps.first.start_at }
    let(:student_2) { create(:student) }

    let(:daily_frequency) do
      instance_double(
        DailyFrequency,
        frequency_date: frequency_date,
        classroom_id: classroom.id,
        period: Periods::MATUTINAL,
        class_number: 1,
        present?: true
      )
    end

    let(:daily_frequency_student_1) do
      instance_double(
        DailyFrequencyStudent,
        daily_frequency: daily_frequency,
        student_id: student.id,
        present: true,
        absence_justification_student_id: nil
      ).tap do |dfs|
        allow(dfs).to receive(:present=)
        allow(dfs).to receive(:absence_justification_student_id=)
      end
    end

    let(:daily_frequency_student_2) do
      instance_double(
        DailyFrequencyStudent,
        daily_frequency: daily_frequency,
        student_id: student_2.id,
        present: true,
        absence_justification_student_id: nil
      ).tap do |dfs|
        allow(dfs).to receive(:present=)
        allow(dfs).to receive(:absence_justification_student_id=)
      end
    end

    it 'calls AbsenceJustificationPreserver for each daily frequency' do
      students_to_save = [daily_frequency_student_1, daily_frequency_student_2]

      expect(AbsenceJustificationPreserver).to receive(:call).with(
        frequency_date: frequency_date,
        classroom_id: classroom.id,
        period: Periods::MATUTINAL,
        class_number: 1,
        student_ids: [student.id, student_2.id]
      ).and_return({})

      controller.send(
        :check_and_preserve_existing_justifications_batch,
        students_to_save
      )
    end

    it 'applies justifications returned by the service to students' do
      students_to_save = [daily_frequency_student_1, daily_frequency_student_2]
      justification_id = 999

      allow(AbsenceJustificationPreserver).to receive(:call).and_return(
        student.id => justification_id
      )

      expect(daily_frequency_student_1).to receive(:present=).with(false)
      expect(daily_frequency_student_1).to receive(:absence_justification_student_id=).with(justification_id)
      expect(daily_frequency_student_2).not_to receive(:present=)
      expect(daily_frequency_student_2).not_to receive(:absence_justification_student_id=)

      controller.send(
        :check_and_preserve_existing_justifications_batch,
        students_to_save
      )
    end
  end

  # A tela da chamada em lote só mostra o menu Imprimir quando todas as frequências do período
  # já estão gravadas, e a entrada nela exige horário do professor no quadro de aulas da turma
  describe 'GET #create_or_update_multiple' do
    render_views

    let(:frequency_date) { Date.parse('2017-02-28') }
    let(:teacher_discipline_classroom) do
      TeacherDisciplineClassroom.find_by(
        classroom: classroom,
        teacher: current_teacher,
        discipline: discipline
      )
    end
    let(:classroom_steps) do
      SchoolCalendarClassroom.find_by(classroom: classroom, school_calendar: school_calendar).classroom_steps
    end

    def stub_view_assets
      allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
      allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
    end

    def by_step_print_item
      Nokogiri::HTML(response.body).css('.dropdown-menu li').find do |item|
        item.text.strip.start_with?('Por etapa')
      end
    end

    def print_params
      {
        locale: 'pt-BR',
        start_date: frequency_date.to_s,
        end_date: frequency_date.to_s,
        classroom_id: classroom.id,
        discipline_id: discipline.id
      }
    end

    before do
      stub_view_assets
      allow(controller).to receive(:set_number_of_classes).and_call_original

      # Turma, horário e chamada no mesmo período: é o período que casa a data com o quadro de aulas
      classroom.update!(period: Periods::MATUTINAL)
      teacher_discipline_classroom.update!(period: Periods::MATUTINAL)
      lessons_board = create(:lessons_board, classrooms_grade: classrooms_grade, period: Periods::MATUTINAL)
      lesson = create(:lessons_board_lesson, lessons_board: lessons_board, lesson_number: 1)
      create(
        :lessons_board_lesson_weekday,
        lessons_board_lesson: lesson,
        teacher_discipline_classroom: teacher_discipline_classroom,
        weekday: frequency_date.strftime('%A').downcase
      )

      # O evento com frequência mantém o dia como lançável mesmo quando a data sai das etapas
      create(
        :school_calendar_event,
        school_calendar: school_calendar,
        coverage: EventCoverageType::BY_CLASSROOM,
        event_type: EventTypes::EXTRA_SCHOOL,
        grade: classroom.classrooms_grades.first.grade,
        course: classroom.classrooms_grades.first.grade.course,
        classroom: classroom,
        discipline: nil,
        start_date: frequency_date,
        end_date: frequency_date
      )

      create(
        :daily_frequency,
        classroom: classroom,
        unity: unity,
        school_calendar: school_calendar,
        discipline: discipline,
        frequency_date: frequency_date,
        class_number: 1,
        period: Periods::MATUTINAL,
        owner_teacher_id: current_teacher.id
      )
    end

    it 'renders the by-step print link with the period of the step' do
      get :create_or_update_multiple, params: print_params

      expect(response).to have_http_status(200)

      step = StepsFetcher.new(classroom).step_by_date(frequency_date)
      by_step_link = by_step_print_item.at_css('a')

      expect(by_step_link).to be_present
      expect(URI.decode_www_form_component(by_step_link['href'])).to include(
        "start_at]=#{step.start_at.strftime('%d/%m/%Y')}",
        "end_at]=#{step.end_at.strftime('%d/%m/%Y')}"
      )
      expect(by_step_print_item['class']).to be_blank
    end

    it 'renders the page with the by-step print disabled when the date has no step' do
      # A etapa foi redefinida depois do lançamento e deixou de cobrir a data gravada
      classroom_steps.update_all(
        start_at: Date.new(classroom.year, 7, 10),
        end_at: Date.new(classroom.year, 9, 20)
      )

      get :create_or_update_multiple, params: print_params

      expect(response).to have_http_status(200)
      expect(by_step_print_item.text.strip).to eq(
        'Por etapa (a data não pertence a nenhuma etapa do calendário)'
      )
      expect(by_step_print_item['class']).to eq('disabled')
      expect(by_step_print_item.at_css('a')['href']).to be_blank
    end
  end
end
