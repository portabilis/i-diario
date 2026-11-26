class ObservationDiaryRecordsController < ApplicationController
  # O adaptador do PostgreSQL embute o nome da constraint violada na mensagem do RecordNotUnique,
  # e é por ele que a violação do registro repetido se distingue de qualquer outra. O mesmo nome é
  # declarado literalmente na migration que cria o índice — migration não referencia constante de app/.
  UNIQUE_INDEX_NAME = 'idx_obs_diary_on_school_calen_teacher_classroom_discip_and_date'.freeze

  has_scope :page, default: 1
  has_scope :per, default: 10

  before_action :require_current_classroom
  before_action :require_current_teacher
  before_action :require_allow_to_modify_prev_years, only: [:create, :update, :destroy]

  def index
    set_options_by_user
    set_filters

    @observation_diary_records = apply_scopes(ObservationDiaryRecord, filter_params_with_grouped_area)
      .includes(:discipline, :students, classroom: :unity)
      .by_classroom(@classrooms.map(&:id))
      .by_discipline(Discipline.ids_with_grouped_area(@disciplines.map(&:id)).push(nil))
      .ordered

    @students = fetch_students_with_observation_diary_records
  end

  def show
    @observation_diary_record = ObservationDiaryRecord.find(params[:id]).localized

    @observation_record_report_form = ObservationRecordReportForm.new(
      teacher_id: @observation_diary_record.teacher.id,
      discipline_id: @observation_diary_record.discipline.id,
      unity_id: @observation_diary_record.unity_id,
      classroom_id: @observation_diary_record.classroom.id,
      start_at: @observation_diary_record.date,
      end_at: @observation_diary_record.date,
      current_user_id: current_user.id
    ).localized

    if @observation_record_report_form.valid?
      observation_record_report = ObservationRecordReport.new(
        current_entity_configuration,
        @observation_record_report_form
      ).build
      send_pdf(t("routes.observation_record"), observation_record_report.render)
    else
      render @observation_diary_records
    end
  end

  def new
    @observation_diary_record = ObservationDiaryRecord.new.localized
    @observation_diary_record.school_calendar_id = current_school_calendar.id
    @observation_diary_record.teacher = current_teacher
    @observation_diary_record.date = Time.zone.today
    @allow_discipline_edit = false
  end

  def create
    @observation_diary_record = ObservationDiaryRecord.new(resource_params.to_unsafe_h)
    @observation_diary_record.teacher = current_teacher

    authorize @observation_diary_record

    if @observation_diary_record.save
      ProductAnalytics.track(
        'diario_de_observacao_salvo',
        acao: 'criado',
        turma_id: @observation_diary_record.classroom_id,
        disciplina_id: @observation_diary_record.discipline_id
      )
      respond_with @observation_diary_record, location: observation_diary_records_path
    else
      begin
        resource_params[:date].to_date
      rescue ArgumentError
        @observation_diary_record.date = ''
      end
      render :new
    end
  rescue ActiveRecord::RecordNotUnique => e
    handle_duplicated_observation_diary_record(e)
  end

  def edit
    @observation_diary_record = ObservationDiaryRecord.find(params[:id]).localized
    @allow_discipline_edit = @observation_diary_record.discipline.blank?
    authorize @observation_diary_record
  end

  def update
    @observation_diary_record = ObservationDiaryRecord.find(params[:id])

    # A policy lê a turma e a disciplina gravadas: autorizar depois do assign_attributes deixaria
    # o alcance ser conferido sobre os valores vindos dos params
    authorize @observation_diary_record

    @observation_diary_record.current_user = current_user
    @observation_diary_record.assign_attributes(resource_params.to_unsafe_h)

    if @observation_diary_record.save
      ProductAnalytics.track(
        'diario_de_observacao_salvo',
        acao: 'atualizado',
        turma_id: @observation_diary_record.classroom_id,
        disciplina_id: @observation_diary_record.discipline_id
      )
      respond_with @observation_diary_record, location: observation_diary_records_path
    else
      has_discipline_error = @observation_diary_record.errors[:discipline_id].present?
      discipline_blank = @observation_diary_record.discipline.blank?
      @allow_discipline_edit = has_discipline_error || discipline_blank
      render :edit
    end
  end

  def destroy
    @observation_diary_record = ObservationDiaryRecord.find(params[:id])

    authorize @observation_diary_record

    @observation_diary_record.destroy

    respond_with @observation_diary_record, location: observation_diary_records_path
  end

  def history
    @observation_diary_record = ObservationDiaryRecord.find(params[:id]).localized

    authorize @observation_diary_record
  end

  def unities
    @unities ||= Unity.by_teacher(current_teacher.id).ordered
  end
  helper_method :unities

  def fetch_students_by_classroom
    students = Student.joins(observation_diary_record_note_students: :observation_diary_record_note)
                      .joins(
                        'INNER JOIN observation_diary_records ' \
                        'ON observation_diary_records.id = observation_diary_record_notes.observation_diary_record_id'
                      )
                      .where(observation_diary_records: { classroom_id: params[:classroom_id] })
                      .distinct
                      .ordered
                      .pluck(:id, :name)

    students_data = students.map { |id, name| { id: id, name: name } }

    render json: students_data.to_json
  end

  private

  def resource_params
    parse_params
    params.require(:observation_diary_record).permit(
      :school_calendar_id,
      :teacher_id,
      :unity_id,
      :classroom_id,
      :discipline_id,
      :date,
      observation_diary_record_attachments_attributes: [
        :id,
        :attachment,
        :_destroy
      ],
      notes_attributes: [
        :id,
        :description,
        :_destroy,
        student_ids: []
      ]
    )
  end

  def parse_params
    return unless params['observation_diary_record']['notes_attributes'].present?

    params['observation_diary_record']['notes_attributes'].each do |_, v|
      v['student_ids'] = v['student_ids'].split(',')
    end
  end

  # O índice único conta também os registros descartados, que a validação de unicidade ignora: a
  # gravação recusa um registro que a validação aprovou, e a tela devolve o formulário com a mesma
  # mensagem que a validação daria se o registro estivesse visível.
  def handle_duplicated_observation_diary_record(error)
    raise error unless error.message.include?(UNIQUE_INDEX_NAME)

    @observation_diary_record.errors.add(:date, :taken)
    render :new
  end

  def set_options_by_user
    if current_user.current_role_is_admin_or_employee?
      @classrooms ||= [current_user_classroom]
      @disciplines ||= [current_user_discipline]
    else
      fetch_linked_by_teacher
    end
  end

  def fetch_linked_by_teacher
    @fetch_linked_by_teacher ||= TeacherClassroomAndDisciplineFetcher.fetch!(
      current_teacher.id,
      current_unity,
      current_school_year
    )
    @classrooms ||= @fetch_linked_by_teacher[:classrooms]
    @disciplines ||= @fetch_linked_by_teacher[:disciplines]
  end

  def set_filters
    normalize_filter_param
    params[:filter][:by_classroom] ||= current_user_classroom.id
    params[:filter][:by_discipline] ||= current_user_discipline.id

    @filter = OpenStruct.new(params[:filter])
  end

  # O select do filtro mantém a disciplina escolhida; a consulta leva a área agrupada inteira
  def filter_params_with_grouped_area
    discipline_id = params[:filter][:by_discipline]
    return params if discipline_id.blank? || discipline_id == Select2Input::EMPTY_ELEMENT_ID

    discipline_ids = Discipline.ids_with_grouped_area(discipline_id)
    # Id que não resolve para disciplina nenhuma vai para o escopo como veio: o filtro não casa com
    # registro nenhum e a listagem sai vazia, em vez de cair no recorte do perfil
    return params if discipline_ids.empty?

    params.merge(filter: params[:filter].merge(by_discipline: discipline_ids))
  end

  def fetch_students_with_observation_diary_records
    Student.joins(observation_diary_record_note_students: :observation_diary_record_note)
           .where(observation_diary_record_notes: { observation_diary_record_id: @observation_diary_records })
           .distinct
           .ordered
  end
end
