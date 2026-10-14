require 'rails_helper'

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
end
