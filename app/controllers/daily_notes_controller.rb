class DailyNotesController < ApplicationController
  include ClassroomReach
  include GrouperAreaDisciplines

  has_scope :page, default: 1
  has_scope :per, default: 10

  before_action :require_current_classroom
  before_action :require_current_unity
  before_action :require_teacher
  before_action :require_allow_to_modify_prev_years, only: [:create, :update, :destroy]

  def index
    set_options_by_user
    set_filters
    fetch_daily_notes_and_avaliations

    authorize @daily_notes
  end

  def new
    @daily_note = DailyNote.new

    set_options_by_user
    filter_form_disciplines

    authorize @daily_note
  end

  def create
    @daily_note = DailyNote.find_or_initialize_by(resource_params)

    authorize @daily_note
    # Sem avaliação a validação recusa e nada é gravado: só há turma para alcançar quando ela veio
    authorize_classroom_reach(@daily_note.classroom_id) if @daily_note.avaliation

    @daily_note.save if @daily_note.new_record?

    if @daily_note.persisted?
      redirect_to edit_daily_note_path(@daily_note)
    else
      set_options_by_user
      filter_form_disciplines
      render :new
    end
  end

  def edit
    @daily_note = DailyNote.find(params[:id])

    authorize @daily_note
    authorize_classroom_reach(@daily_note.classroom_id)

    reload_students_list
    check_duplicate_enrolled_students
  end

  def update
    @daily_note = DailyNote.find(params[:id]).localized
    # A avaliação não é enviada pelo formulário de edição (só exibida), e aceitá-la move a nota
    # para a avaliação de outra turma
    @daily_note.assign_attributes(resource_params.to_h.except('avaliation_id'))

    authorize @daily_note
    authorize_classroom_reach(@daily_note.classroom_id)

    destroy_students_not_found
    check_duplicate_enrolled_students

    if flash[:error].present?
      render :edit
      return
    end

    begin
      if @daily_note.save
        create_recovery_if_needed
        ProductAnalytics.track(
          'notas_lancadas',
          tipo: 'numerica',
          acao: 'atualizado',
          turma_id: @daily_note.classroom_id,
          disciplina_id: @daily_note.discipline_id
        )
        respond_with @daily_note, location: daily_notes_path
      else
        reload_students_list
        render :edit
      end
    rescue ActiveRecord::RecordNotUnique => e
      if e.message.include?('idx_unique_daily_note_students_active_not_discarded')
        flash.now[:alert] = "Provavelmente os dados já foram salvos em outra aba. Verifique os valores e salve novamente."
        @daily_note.reload
        reload_students_list
        render :edit
      else
        Honeybadger.notify(e)
        flash.now[:alert] = "Houve um problema ao salvar. Por favor, tente novamente."
        reload_students_list
        render :edit
      end
    end
  end

  def destroy
    @daily_note = DailyNote.find(params[:id])
    authorize(@daily_note)
    authorize_classroom_reach(@daily_note.classroom_id)

    @daily_note.destroy

    respond_with @daily_note, location: daily_notes_path
  end

  def history
    @daily_note = DailyNote.find(params[:id])

    authorize @daily_note
    authorize_classroom_reach(@daily_note.classroom_id)

    respond_with @daily_note
  end

  def search
    normalize_filter_param

    authorize(DailyNote, :search?)
    # O filtro pode omitir a turma: com ela no parâmetro, a recusa diz por que não veio nota;
    # sem ela, o resultado já sai recortado pelo alcance do usuário. A opção em branco do select2
    # equivale a não filtrar, como no filtro genérico das listagens
    classroom_id = params[:filter][:by_classroom_id]
    no_classroom_filter = classroom_id.blank? || classroom_id == Select2Input::EMPTY_ELEMENT_ID

    authorize_classroom_reach(classroom_id) unless no_classroom_filter

    step_id = params[:filter].delete(:by_step_id)

    @daily_notes = daily_notes_within_reach(apply_scopes(DailyNote))

    if step_id.present?
      classroom = Classroom.find(params[:filter][:by_classroom_id])
      @daily_notes = @daily_notes.by_step_id(classroom, step_id)
    end

    render json: @daily_notes
  end

  def fetch_steps
    set_options_by_user
    classroom_id = params[:classroom_id]

    classrooms = if classroom_id.present? && classroom_id != 'empty'
                   classroom = @classrooms.find { |c| c.id == classroom_id.to_i }
                   classroom ? [classroom] : @classrooms
                 else
                   @classrooms
                 end

    steps = SchoolCalendarDecorator.current_steps_for_select2_by_classrooms(
      current_school_calendar,
      classrooms
    )

    render json: steps
  end

  def exempt_students
    @daily_note = DailyNote.find(params[:id])

    authorize(@daily_note, :update?)
    authorize_classroom_reach(@daily_note.classroom_id)

    @students_ids = params[:exemption_students_ids].split(',')
    @exemption_errors = []
    exempting_batch = @students_ids.many?

    # O laço remove da lista o aluno recusado: iterar a própria lista pularia o aluno seguinte
    @students_ids.dup.each do |student_id|
      avaliation_exemption = AvaliationExemption.find_or_initialize_by(
        student_id: student_id,
        avaliation_id: @daily_note.avaliation_id
      )
      avaliation_exemption.reason = params[:reason]
      avaliation_exemption.teacher_id = current_teacher_id
      avaliation_exemption.current_user = current_user

      # A dispensa só valida com a nota vazia (ensure_no_score_for_avaliation); a transação
      # devolve a nota quando a dispensa é recusada
      ActiveRecord::Base.transaction do
        delete_note(@daily_note.id, student_id)
        avaliation_exemption.save!
      end
    rescue ActiveRecord::RecordInvalid => e
      @exemption_errors |= exemption_messages(e.record.errors.full_messages, e.record,
                                              exempting_batch: exempting_batch)

      @students_ids.delete(student_id)
    rescue Exception => expection
      Honeybadger.notify(expection)

      @exemption_errors |= exemption_messages([t('.exemption_failure')], avaliation_exemption,
                                              exempting_batch: exempting_batch)

      @students_ids.delete(student_id)
    end

    @students_ids = @students_ids.to_json.html_safe
  end

  def undo_exemption
    @daily_note = DailyNote.find(params[:id])

    authorize(@daily_note, :update?)
    authorize_classroom_reach(@daily_note.classroom_id)

    @student_id = params[:student_id]
    # A avaliação da dispensa é a da nota: aceitar a do parâmetro desfaz a dispensa de outra turma
    exemption = AvaliationExemption.find_by(student_id: @student_id, avaliation_id: @daily_note.avaliation_id)

    @student_id = nil if exemption.blank?
    begin
      exemption&.destroy!
    rescue ActiveRecord::RecordNotDestroyed
      @student_id = nil
    end
  end

  def fetch_classrooms
    set_options_by_user

    render json: @classrooms
  end

  protected

  def set_enrollment_classrooms
    @student_enrollment_classrooms ||= StudentEnrollmentClassroomsRetriever.call(
      classrooms: @daily_note.classroom,
      grades: @daily_note.avaliation.grade_ids,
      disciplines: @daily_note.discipline,
      date: @daily_note.avaliation.test_date,
      score_type: StudentEnrollmentScoreTypeFilters::NUMERIC,
      search_type: :by_date
    )
  end

  def reload_students_list
    set_students_and_info
    set_student_enrollments_data

    existing_students_by_id = @daily_note.students.group_by(&:student_id)
    active_student_ids = set_enrollment_classrooms
                           .select { |ec| @active.include?(ec[:student_enrollment_classroom].id) }
                           .map { |ec| ec[:student].id }

    set_enrollment_classrooms.each do |enrollment_classroom|
      student = enrollment_classroom[:student]
      student_enrollment_id = enrollment_classroom[:student_enrollment].id
      active_on_test_date = @active.include?(enrollment_classroom[:student_enrollment_classroom].id)
      note_student = fetch_note_student(existing_students_by_id, student, active_on_test_date,
                                        active_student_ids.include?(student.id))
      note_student.active = active_on_test_date
      note_student.dependence = @dependencies[student_enrollment_id] ? true : false
      note_student.exempted = @exempted_from_avaliation.map(&:student_id).include?(student.id) ? true : false
      note_student.exempted_from_discipline = @exempted_from_discipline[student_enrollment_id] ? true : false
      note_student.in_active_search = @active_search[@daily_note.test_date]&.include?(student_enrollment_id)

      @normal_students << note_student if !note_student.dependence
      @dependence_students << note_student if note_student.dependence
      @students << note_student
    end

    @any_exempted_student = @students.select(&:exempted).any?
    @any_inactive_student = @students.reject(&:active).any?
    @any_student_exempted_from_discipline = @students.select(&:exempted_from_discipline).any?
    @any_in_active_search = @students.select(&:in_active_search).any?
  end

  # Retorna o DailyNoteStudent desta enturmação: reaproveita um registro salvo do aluno (consumindo no
  # máximo um por enturmação, priorizando o de mesmo status) ou constrói um novo. A enturmação inativa
  # de um aluno com enturmação ativa recebe sempre um registro novo, para o registro salvo (com a nota)
  # ficar na linha ativa.
  def fetch_note_student(existing_students_by_id, student, active_on_test_date, student_has_active_enrollment)
    return @daily_note.students.build(student_id: student.id) if !active_on_test_date && student_has_active_enrollment

    existing_note_students = (existing_students_by_id[student.id] ||= [])
    note_student = existing_note_students.find { |existing| existing.active == active_on_test_date } ||
                   existing_note_students.first

    if note_student
      existing_note_students.delete(note_student)
      note_student
    else
      @daily_note.students.build(student_id: student.id)
    end
  end

  def resource_params
    params.require(:daily_note).permit(
      :avaliation_id,
      students_attributes: [
        :id, :student_id, :note, :active, :_destroy
      ]
    )
  end

  def require_teacher
    unless current_teacher
      flash[:alert] = t('errors.daily_notes.require_teacher')
      redirect_to root_path
    end
  end

  private

  # A busca atende telas que não fixam a turma no papel do usuário: sem o recorte pelo alcance,
  # a requisição sem filtro de turma devolve nota de qualquer turma da rede
  def daily_notes_within_reach(scope)
    return scope if current_user.administrator?

    scope.by_classroom_ids(reachable_classrooms.select(:id))
  end

  def set_options_by_user
    @admin_or_teacher = current_user.current_role_is_admin_or_employee?

    return fetch_linked_by_teacher unless @admin_or_teacher

    @classrooms ||= [current_user_classroom]
    @disciplines ||= current_user_disciplines_expanding_grouper
  end

  # O formulário lança a nota na disciplina real da área; a agrupadora só vale nas listagens
  def filter_form_disciplines
    return if @admin_or_teacher || @disciplines.nil?

    @disciplines = @disciplines.not_grouper
  end

  def fetch_daily_notes_and_avaliations
    daily_notes = DailyNote
                  .eager_load(avaliation: :classroom)
                  .by_unity_id(current_unity)
                  .teacher_avaliations(
                    current_teacher.id,
                    @classrooms.map(&:id),
                    @disciplines.map(&:id)
                  )
                  .order_by_classroom
                  .order_by_avaliation_test_date_desc
                  .distinct

    @daily_notes = apply_scopes(daily_notes, filter_params_expanding_grouper)

    @avaliations = Avaliation.by_classroom_id(@classrooms.map(&:id)).by_discipline_id(@disciplines.map(&:id))
    @steps = SchoolCalendarDecorator.current_steps_for_select2_by_classrooms(
      current_school_calendar,
      classrooms_for_steps_filter
    )
  end

  def fetch_linked_by_teacher
    @fetch_linked_by_teacher ||= TeacherClassroomAndDisciplineFetcher.fetch!(current_teacher.id, current_unity,
current_school_year)
    @classrooms = @fetch_linked_by_teacher[:classrooms].by_score_type([ScoreTypes::NUMERIC,
                                                                       ScoreTypes::NUMERIC_AND_CONCEPT])
    @disciplines = @fetch_linked_by_teacher[:disciplines].by_score_type(ScoreTypes::NUMERIC)
  end

  def destroy_students_not_found
    student_params = resource_params[:students_attributes]&.to_h

    @daily_note.students.each do |student|
      student_exists = student_params.any? do |_, params|
        params[:student_id].to_i == student.student.id
      end

      student.destroy unless student_exists || student.transfer_note.present?
    end
  end

  # Numa dispensa em lote a recusa pode atingir só parte dos alunos: sem o nome, a mensagem não
  # diz de quem é a recusa
  def exemption_messages(messages, exemption, exempting_batch:)
    return messages unless exempting_batch

    student_name = exemption&.student&.name
    return messages if student_name.blank?

    messages.map { |message| "#{student_name}: #{message}" }
  end

  def delete_note(daily_note_id, student_id)
    return unless (student_note = DailyNoteStudent.find_by(daily_note_id: daily_note_id, student_id: student_id))

    student_note.update!(note: nil)
  end

  def set_students_and_info
    @students = []
    @normal_students = []
    @dependence_students = []

    @discipline = @daily_note.discipline
    @avaliation_id = @daily_note.avaliation_id
    @test_date = @daily_note.avaliation.test_date
    @step = StepsFetcher.new(@daily_note.classroom).step_by_date(@test_date)
  end

  def set_student_enrollments_data
    @student_enrollment_ids = set_enrollment_classrooms.map { |student_enrollment|
      student_enrollment[:student_enrollment].id
    }
    @student_ids = set_enrollment_classrooms.map { |student_enrollment|
      student_enrollment[:student].id
    }
    @dependencies = StudentsInDependency.call(student_enrollments: @student_enrollment_ids,
disciplines: @discipline)
    @exempted_from_discipline = StudentsExemptFromDiscipline.call(
      student_enrollments: @student_enrollment_ids, discipline: @discipline, step: @step.step_number
    )
    @exempted_from_avaliation = students_exempted_from_avaliations(@avaliation_id, @student_ids)
    @active = ActiveStudentsOnDate.call(student_enrollments: @student_enrollment_ids, date: @test_date)
    @active_search = in_active_searches
  end

  def in_active_searches
    @in_active_searches ||= ActiveSearch.new.enrollments_in_active_search?(@student_enrollment_ids, @test_date)
  end

  def students_exempted_from_avaliations(avaliation_id, student_ids)
    students_exempt_from_avaliation = {}

    exemptions = AvaliationExemption.by_student(student_ids).by_avaliation(avaliation_id)

    return {} unless exemptions

    exemptions.each do |exempt|
      students_exempt_from_avaliation[exempt.student_id] ||= []
      students_exempt_from_avaliation[exempt.student_id] << exempt.avaliation_id
    end
  end

  def set_filters
    normalize_filter_param
    set_default_filter_params

    @step_id = nil
    step_from_classroom_id = nil

    if params[:filter][:by_step_id].present?
      step_value = params[:filter].delete(:by_step_id)
      @step_id, step_from_classroom_id = step_value.split(':')
      params[:filter][:by_classroom_id] = step_from_classroom_id

      step_scope_key = school_calendar_step_for_classroom(step_from_classroom_id.to_i)
      params[:filter][step_scope_key] = @step_id
    end

    @filter = OpenStruct.new(params[:filter])
    @filter.by_step_id = @step_id.present? ? "#{@step_id}:#{step_from_classroom_id}" : nil
  end

  def set_default_filter_params
    return set_default_filter_for_admin_or_employee if current_user.current_role_is_admin_or_employee?

    classroom_id = current_user_classroom&.id
    discipline_id = current_user_discipline&.id
    classroom_in_list = @classrooms.any? { |c| c.id == classroom_id }
    discipline_in_list = @disciplines.any? { |d| d.id == discipline_id }

    if classroom_in_list && discipline_in_list
      params[:filter][:by_classroom_id] ||= classroom_id
      params[:filter][:by_discipline_id] ||= discipline_id
    else
      flash.now[:alert] = t('avaliation.grades_not_allow_numeric_exam') unless classroom_in_list
    end
  end

  def set_default_filter_for_admin_or_employee
    params[:filter][:by_classroom_id] ||= current_user_classroom.id
    params[:filter][:by_discipline_id] ||= current_user_discipline.id
  end

  def to_date_or_nil(value)
    value.present? ? value.to_date : nil
  end

  def check_duplicate_enrolled_students
    test_date = @daily_note.test_date

    enrolled_students = set_enrollment_classrooms
                          .select { |ec|
                            enrollment_classroom = ec[:student_enrollment_classroom]
                            joined_at_date = to_date_or_nil(enrollment_classroom.joined_at)
                            left_at_date = to_date_or_nil(enrollment_classroom.left_at)

                            ec[:student_enrollment].status == 3 &&
                              ec[:student_enrollment].active == 1 &&
                              (joined_at_date.nil? || joined_at_date <= test_date) &&
                              (left_at_date.nil? || left_at_date >= test_date)
                          }
                          .map { |ec| ec[:student] }

    duplicate_students = enrolled_students
                            .group_by(&:id)
                            .select { |_, group| group.size > 1 }
                            .values
                            .flatten
                            .uniq

    if duplicate_students.any?
      flash[:error] = t(
        'daily_notes.duplicate_students',
        students: duplicate_students.map(&:name).join(', ')
      )
    end
  end

  def school_calendar_step_for_classroom(classroom_id)
    if current_school_calendar.classrooms.exists?(classroom_id: classroom_id)
      :by_school_calendar_classroom_step_id
    else
      :by_school_calendar_step_id
    end
  end

  def classrooms_for_steps_filter
    filtered_classroom_id = params.dig(:filter, :by_classroom_id)
    classroom = @classrooms.find { |c| c.id == filtered_classroom_id.to_i }
    classroom ? [classroom] : @classrooms
  end

  def create_recovery_if_needed
    return unless @daily_note.avaliation.present?

    if CreateAvaliationRecoveryService.new(@daily_note.avaliation, teacher_id: current_teacher_id, daily_note: @daily_note).call
      flash[:warning] = t('daily_notes.recovery_created_notice')
    end
  end
end
