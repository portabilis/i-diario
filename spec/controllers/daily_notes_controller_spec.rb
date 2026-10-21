require 'rails_helper'

RSpec.describe DailyNotesController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  describe '#reload_students_list' do
    # Cenário do save-fail no Diário de Avaliações: o usuário lança uma nota inválida (acima do
    # peso/valor máximo), o save falha, e o assign_attributes deixa a nota digitada em memória em
    # @daily_note.students. O reload deve REAPROVEITAR esse objeto (preservando a nota) em vez de
    # refazer a query — que traria o registro do banco sem a nota digitada e limparia o lançamento.
    let(:student) { create(:student) }
    let(:student_enrollment) { create(:student_enrollment, student: student) }
    let(:classrooms_grade) { create(:classrooms_grade) }
    let(:student_enrollment_classroom) do
      create(
        :student_enrollment_classroom,
        student_enrollment: student_enrollment,
        classrooms_grade: classrooms_grade
      )
    end
    let(:daily_note) { create(:daily_note) }

    before do
      # simula o assign_attributes: a nota inválida digitada pelo usuário fica em memória
      daily_note.students.build(student_id: student.id, note: 999)

      controller.instance_variable_set(:@daily_note, daily_note)

      allow(controller).to receive(:set_students_and_info) do
        controller.instance_variable_set(:@students, [])
        controller.instance_variable_set(:@normal_students, [])
        controller.instance_variable_set(:@dependence_students, [])
      end

      allow(controller).to receive(:set_student_enrollments_data) do
        controller.instance_variable_set(:@active, [student_enrollment_classroom.id])
        controller.instance_variable_set(:@dependencies, {})
        controller.instance_variable_set(:@exempted_from_discipline, {})
        controller.instance_variable_set(:@exempted_from_avaliation, [])
        controller.instance_variable_set(:@active_search, {})
      end

      allow(controller).to receive(:set_enrollment_classrooms).and_return(
        [
          {
            student: student,
            student_enrollment: student_enrollment,
            student_enrollment_classroom: student_enrollment_classroom
          }
        ]
      )
    end

    it 'preserves the entered note on save failure by reusing the in-memory object' do
      controller.send(:reload_students_list)

      students = controller.instance_variable_get(:@students)

      expect(students.map(&:student_id)).to eq([student.id])
      expect(students.first.note.to_i).to eq(999)
    end
  end

  describe '#create' do
    let(:resource_params) { ActionController::Parameters.new(avaliation_id: 0).permit! }

    before do
      allow(controller).to receive(:set_options_by_user)
      allow(controller).to receive(:render)
      allow(controller).to receive(:redirect_to)
      allow(controller).to receive(:resource_params).and_return(resource_params)
    end

    context 'when the avaliation does not exist' do
      it 'renders the new form with the avaliation error instead of raising' do
        expect { controller.send(:create) }.not_to raise_error
        expect(controller).to have_received(:set_options_by_user)
        expect(controller).to have_received(:render).with(:new)
        expect(controller).not_to have_received(:redirect_to)
        expect(controller.instance_variable_get(:@daily_note).errors[:avaliation]).to be_present
      end
    end

    context 'when the avaliation exists' do
      let(:daily_note) { create(:daily_note) }
      let(:resource_params) { ActionController::Parameters.new(avaliation_id: daily_note.avaliation_id).permit! }

      it 'redirects to the edit form of the daily note' do
        controller.send(:create)
        expect(controller).to have_received(:redirect_to).with(edit_daily_note_path(daily_note))
        expect(controller).not_to have_received(:render)
      end
    end
  end

  describe '#search' do
    let(:user) { create(:user, :with_user_role_administrator) }
    let(:classroom) { create(:classroom) }

    before do
      sign_in(user)
      allow(controller).to receive(:current_user_classroom).and_return(classroom)
      allow(controller).to receive(:require_teacher)
      request.env['REQUEST_PATH'] = ''
    end

    context 'when the filter is a scalar value' do
      it 'returns the notes without filter' do
        get :search, params: { locale: 'pt-BR', filter: 'abc' }, format: :json

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)['daily_notes']).to eq([])
      end
    end
  end
end
