require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

RSpec.describe TransferNotesController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  # Verificação em tempo real usada na tela de novo lançamento para avisar (e linkar para a
  # edição) quando o aluno já possui uma nota de transferência para a mesma turma,
  # disciplina e etapa.
  describe '#existing_transfer_note' do
    let(:user) { create(:user, :with_user_role_administrator) }
    let!(:transfer_note) { create(:transfer_note, :with_teacher_discipline_classroom) }

    before do
      sign_in(user)
      allow(controller).to receive(:require_current_classroom).and_return(true)
      allow(controller).to receive(:require_current_teacher).and_return(true)
      allow(controller).to receive(:authorize).and_return(true)
    end

    def existing_request(student_id)
      get :existing_transfer_note, params: {
        locale: 'pt-BR',
        classroom_id: transfer_note.classroom_id,
        discipline_id: transfer_note.discipline_id,
        step_id: transfer_note.step_id,
        student_id: student_id,
        format: :json
      }

      JSON.parse(response.body)
    end

    it 'returns exists true with the existing record id when the student already has one' do
      body = existing_request(transfer_note.student_id)

      expect(body['exists']).to eq(true)
      expect(body['id']).to eq(transfer_note.id)
    end

    it 'returns exists false for a student without a transfer note in the scope' do
      other_student = create(:student)

      body = existing_request(other_student.id)

      expect(body['exists']).to eq(false)
    end

    it 'authorizes the request through the transfer_notes policy' do
      expect(controller).to receive(:authorize).with(TransferNote, :index?).and_return(true)

      existing_request(transfer_note.student_id)
    end
  end

  # current_notes cria a nota do aluno na avaliação da turma, a partir da turma e do aluno
  # enviados na requisição
  describe '#current_notes authorization' do
    let(:transfer_note) { create(:transfer_note, :with_teacher_discipline_classroom) }
    let(:steps) { transfer_note.classroom.calendar.classroom_steps }

    let!(:avaliation) do
      create(
        :avaliation,
        classroom: transfer_note.classroom,
        discipline: transfer_note.discipline,
        teacher_id: transfer_note.teacher_id,
        test_date: Date.current
      )
    end

    def teacher_user(teacher_record)
      create(:user, :with_user_role_teacher, admin: false, teacher: teacher_record).tap do |created_user|
        create(
          :role_permission,
          role: created_user.current_user_role.role,
          feature: 'transfer_notes',
          permission: Permissions::READ
        )
      end
    end

    def request_current_notes(teacher_record, step_id = steps.last.id)
      allow(controller).to receive(:require_current_classroom).and_return(true)
      allow(controller).to receive(:require_current_teacher).and_return(true)
      allow(controller).to receive(:current_teacher).and_return(teacher_record)
      allow(controller).to receive(:current_teacher_id).and_return(teacher_record.id)

      get :current_notes, params: {
        locale: 'pt-BR',
        classroom_id: transfer_note.classroom_id,
        discipline_id: transfer_note.discipline_id,
        student_id: transfer_note.student_id,
        step_id: step_id,
        recorded_at: Date.current,
        format: :json
      }
    end

    context 'when the current teacher is linked to the classroom' do
      it 'returns the notes of the student' do
        sign_in(teacher_user(transfer_note.teacher))

        request_current_notes(transfer_note.teacher)

        expect(response).to have_http_status(:ok)
        expect(DailyNote.count).to eq(1)
      end
    end

    context 'when the current teacher has no link to the classroom' do
      it 'denies the request and writes nothing' do
        other_teacher = create(:teacher)
        sign_in(teacher_user(other_teacher))

        expect { request_current_notes(other_teacher) }.not_to change(DailyNote, :count)

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end
    end

    context 'when the role has no permission on transfer notes' do
      it 'denies the request even for a teacher linked to the classroom' do
        sign_in(create(:user, :with_user_role_teacher, admin: false, teacher: transfer_note.teacher))

        request_current_notes(transfer_note.teacher)

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.default'))
      end
    end

    # Só a checagem da janela de lançamento é substituída: a etapa do cenário tem a janela aberta
    # na data do exemplo, então o stub é o que faz a validação da nota do dia reprovar
    context 'when the avaliation date is outside the posting window of the step' do
      it 'returns unprocessable entity with the validation message and writes nothing' do
        sign_in(teacher_user(transfer_note.teacher))
        allow_any_instance_of(PostingDateChecker).to receive(:check).and_return(false)

        expect do
          request_current_notes(transfer_note.teacher, steps.first.id)
        end.not_to change(DailyNote, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(JSON.parse(response.body)['error']).to eq(
          I18n.t('errors.messages.not_allowed_to_post_in_date')
        )
      end
    end
  end

  # A nota de transferência vem pelo id da requisição: sem o alcance da turma, o id trocado
  # edita, apaga e lê nota de turma de outro professor
  describe 'classroom reach of the transfer note' do
    let!(:transfer_note) { create(:transfer_note, :with_teacher_discipline_classroom) }

    before do
      allow(controller).to receive(:require_current_classroom).and_return(true)
      allow(controller).to receive(:require_current_teacher).and_return(true)
      allow(controller).to receive(:require_allow_to_modify_prev_years).and_return(true)
    end

    def teacher_user(teacher_record)
      create(
        :user,
        :with_user_role_teacher,
        admin: false,
        teacher: teacher_record,
        current_unity_id: transfer_note.classroom.unity_id,
        current_school_year: transfer_note.classroom.year,
        current_classroom_id: transfer_note.classroom_id,
        current_discipline_id: transfer_note.discipline_id
      ).tap do |created_user|
        create(
          :role_permission,
          role: created_user.user_roles.first.role,
          feature: 'transfer_notes',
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

      it 'denies reading the note' do
        get :edit, params: { locale: 'pt-BR', id: transfer_note.id }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the history of the note' do
        get :history, params: { locale: 'pt-BR', id: transfer_note.id }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the update and keeps the note of the student' do
        daily_note_student = transfer_note.daily_note_students.first

        put :update, params: {
          locale: 'pt-BR',
          id: transfer_note.id,
          transfer_note: {
            daily_note_students_attributes: { '0' => { id: daily_note_student.id, note: '9' } }
          }
        }

        expect(daily_note_student.reload.note).to eq(5)
        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the destruction of the note' do
        note_id = transfer_note.id

        expect do
          delete :destroy, params: { locale: 'pt-BR', id: note_id }
        end.not_to change(TransferNote, :count)

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end
    end

    context 'when the current teacher is linked to the classroom' do
      before { sign_in_teacher(transfer_note.teacher) }

      it 'returns the history of the note' do
        get :history, params: { locale: 'pt-BR', id: transfer_note.id }

        expect(response).to have_http_status(:ok)
      end
    end
  end

  describe '#current_notes' do
    let(:user) { create(:user, :with_user_role_administrator) }
    let!(:transfer_note) { create(:transfer_note, :with_teacher_discipline_classroom) }
    let(:other_classroom) { create(:classroom, :with_classroom_semester_steps) }

    before do
      sign_in(user)
      allow(controller).to receive(:require_current_classroom).and_return(true)
      allow(controller).to receive(:require_current_teacher).and_return(true)
      allow(controller).to receive(:authorize).and_return(true)
    end

    context 'when the step does not belong to the classroom calendar' do
      it 'returns unprocessable entity with a message' do
        get :current_notes, params: {
          locale: 'pt-BR',
          classroom_id: transfer_note.classroom_id,
          discipline_id: transfer_note.discipline_id,
          step_id: other_classroom.calendar.classroom_steps.first.id,
          student_id: transfer_note.student_id,
          recorded_at: Date.current,
          format: :json
        }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(JSON.parse(response.body)['error']).to eq(
          I18n.t('errors.general.step_not_in_classroom_calendar')
        )
      end
    end
  end

  describe '#edit' do
    let(:user) { create(:user, :with_user_role_administrator) }
    let!(:transfer_note) { create(:transfer_note, :with_teacher_discipline_classroom) }
    let(:profile_classroom) { create(:classroom, :with_classroom_semester_steps) }

    before do
      sign_in(user)
      allow(controller).to receive(:current_user_classroom).and_return(profile_classroom)
      allow(controller).to receive(:require_current_classroom).and_return(true)
      allow(controller).to receive(:require_current_teacher).and_return(true)
      allow(controller).to receive(:authorize).and_return(true)
    end

    context 'when the note belongs to a classroom other than the profile one' do
      it 'loads the step from the classroom of the note' do
        get :edit, params: { id: transfer_note.id, locale: 'pt-BR' }

        expect(response).to have_http_status(:ok)
        expect(assigns(:transfer_note).step_id).to eq(
          transfer_note.classroom.calendar.classroom_steps.first.id
        )
      end
    end
  end

  # Numa área do conhecimento que agrupa descritores, o professor tem o perfil na agrupadora e só
  # lança a nota de transferência na disciplina real da área. A agrupadora continua valendo como a
  # área inteira no filtro padrão.
  describe 'when the teacher profile is on the grouper of a knowledge area that groups descriptors' do
    include_context 'teacher profile on a knowledge area grouper'

    def build_transfer_note(discipline, student)
      create(
        :transfer_note,
        :with_teacher_discipline_classroom,
        classroom: grouped_classroom,
        discipline: discipline,
        teacher: grouped_teacher,
        student: student
      )
    end

    let(:student) { create(:student) }
    let!(:grouper_record) { build_transfer_note(grouper_discipline, student) }
    let!(:real_record) { build_transfer_note(real_discipline, student) }

    it 'lists the real disciplines of the area and leaves the discipline of the new record empty' do
      get :new, params: { locale: 'pt-BR' }

      expect(assigns(:transfer_note).discipline_id).to be_nil
      expect(assigns(:disciplines)).to include(real_discipline)
      expect(assigns(:disciplines)).not_to include(grouper_discipline, unlinked_real_discipline)
    end

    it 'lists the records of the whole area with the grouper as the default filter' do
      get :index, params: { locale: 'pt-BR' }

      expect(assigns(:transfer_notes)).to include(grouper_record, real_record)
      expect(assigns(:filter).by_discipline_id).to eq(grouper_discipline.id)
    end

    it 'lists only the records of the discipline chosen in the filter' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: real_discipline.id } }

      expect(assigns(:transfer_notes)).to contain_exactly(real_record)
    end

    it 'returns only the notes of the avaliations of the real discipline' do
      real_avaliation = create(:avaliation, classroom: grouped_classroom, discipline: real_discipline,
                                            teacher_id: grouped_teacher.id)
      grouper_avaliation = create(:avaliation, classroom: grouped_classroom, discipline: grouper_discipline,
                                               teacher_id: grouped_teacher.id)

      get :current_notes, params: {
        locale: 'pt-BR',
        classroom_id: grouped_classroom.id,
        discipline_id: real_discipline.id,
        step_id: real_record.step_id,
        student_id: student.id,
        recorded_at: I18n.l(real_record.recorded_at),
        format: :json
      }

      rows = JSON.parse(response.body)['transfer_notes']
      avaliation_ids = rows.map { |row| row['avaliation']['id'] }

      expect(avaliation_ids).to eq([real_avaliation.id])
      expect(avaliation_ids).not_to include(grouper_avaliation.id)
    end
  end
end
