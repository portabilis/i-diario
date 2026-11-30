require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

RSpec.describe AvaliationRecoveryDiaryRecordsController, type: :controller do
  describe '#reuse_existing_student_ids' do
    let(:recovery_diary_record) do
      create(:recovery_diary_record, :with_teacher_discipline_classroom, :with_students)
    end
    let(:persisted_student) { recovery_diary_record.students.first }

    before do
      controller.instance_variable_set(
        :@avaliation_recovery_diary_record,
        instance_double(AvaliationRecoveryDiaryRecord, recovery_diary_record: recovery_diary_record)
      )
    end

    def students_attributes_from(result)
      result['recovery_diary_record_attributes']['students_attributes']
    end

    context 'when a persisted student is sent without id' do
      let(:params_hash) do
        {
          'recovery_diary_record_attributes' => {
            'students_attributes' => [
              { 'student_id' => persisted_student.student_id.to_s, 'score' => '8.0' }
            ]
          }
        }
      end

      it 'reuses the persisted recovery_diary_record_student id (update instead of insert)' do
        result = controller.send(:reuse_existing_student_ids, params_hash)

        expect(students_attributes_from(result).first['id']).to eq(persisted_student.id)
      end
    end

    context 'when the same student has duplicate persisted rows' do
      let!(:duplicate_row) do
        create(
          :recovery_diary_record_student,
          recovery_diary_record: recovery_diary_record,
          student: persisted_student.student
        )
      end

      # duplicate_row tem id maior; força a linha mais antiga (persisted_student) a
      # ter o maior updated_at para provar que a reconciliação usa updated_at (a
      # última nota lançada, validada contra a auditoria) e não o id.
      before do
        persisted_student.update_column(:updated_at, 1.hour.from_now)
        recovery_diary_record.students.reload
      end

      let(:params_hash) do
        {
          'recovery_diary_record_attributes' => {
            'students_attributes' => [
              { 'student_id' => persisted_student.student_id.to_s, 'score' => '8.0' }
            ]
          }
        }
      end

      it 'reuses the most recently updated row (highest updated_at), not the highest id' do
        result = controller.send(:reuse_existing_student_ids, params_hash)

        expect(students_attributes_from(result).first['id']).to eq(persisted_student.id)
      end
    end

    context 'when the student is genuinely new (no existing row)' do
      let(:new_student) { create(:student) }
      let(:params_hash) do
        {
          'recovery_diary_record_attributes' => {
            'students_attributes' => [
              { 'student_id' => new_student.id.to_s, 'score' => '6.0' }
            ]
          }
        }
      end

      it 'does not set an id (keeps it as an insert)' do
        result = controller.send(:reuse_existing_student_ids, params_hash)

        expect(students_attributes_from(result).first['id']).to be_nil
      end
    end

    context 'when the student already carries an id' do
      let(:params_hash) do
        {
          'recovery_diary_record_attributes' => {
            'students_attributes' => [
              { 'id' => persisted_student.id, 'student_id' => persisted_student.student_id.to_s, 'score' => '8.0' }
            ]
          }
        }
      end

      it 'keeps the provided id untouched' do
        result = controller.send(:reuse_existing_student_ids, params_hash)

        expect(students_attributes_from(result).first['id']).to eq(persisted_student.id)
      end
    end

    context 'when a row without id is marked for _destroy' do
      let(:params_hash) do
        {
          'recovery_diary_record_attributes' => {
            'students_attributes' => [
              { 'student_id' => persisted_student.student_id.to_s, '_destroy' => 'true' }
            ]
          }
        }
      end

      it 'does not inject an id (avoids turning it into a destroy of an existing row)' do
        result = controller.send(:reuse_existing_student_ids, params_hash)

        expect(students_attributes_from(result).first['id']).to be_nil
      end
    end

    context 'when the same student has a row with id and another without id' do
      let(:params_hash) do
        {
          'recovery_diary_record_attributes' => {
            'students_attributes' => [
              { 'id' => persisted_student.id, 'student_id' => persisted_student.student_id.to_s, 'score' => '7.0' },
              { 'student_id' => persisted_student.student_id.to_s, 'score' => '2.0' }
            ]
          }
        }
      end

      before { allow(Honeybadger).to receive(:notify) }

      it 'does not let the id-less row claim the id already carried by another row' do
        result = controller.send(:reuse_existing_student_ids, params_hash)
        rows = students_attributes_from(result)

        expect(rows.first['id']).to eq(persisted_student.id)
        expect(rows.second['id']).to be_nil
        expect(rows.second['_destroy']).to eq('1')
      end
    end

    context 'when two rows without id target the same persisted student' do
      before { allow(Honeybadger).to receive(:notify) }

      let(:params_hash) do
        {
          'recovery_diary_record_attributes' => {
            'students_attributes' => [
              { 'student_id' => persisted_student.student_id.to_s, 'score' => '8.0' },
              { 'student_id' => persisted_student.student_id.to_s, 'score' => '3.0' }
            ]
          }
        }
      end

      it 'reuses the id for the first row and marks the excess row for destruction' do
        result = controller.send(:reuse_existing_student_ids, params_hash)
        rows = students_attributes_from(result)

        expect(rows.first['id']).to eq(persisted_student.id)
        expect(rows.first['_destroy']).to be_nil
        expect(rows.second['id']).to be_nil
        expect(rows.second['_destroy']).to eq('1')
      end

      it 'notifies Honeybadger with forensic context for the neutralized row' do
        controller.send(:reuse_existing_student_ids, params_hash)

        expect(Honeybadger).to have_received(:notify).with(
          instance_of(String),
          hash_including(
            context: hash_including(
              student_id: persisted_student.student_id,
              reused_recovery_diary_record_student_id: persisted_student.id
            )
          )
        )
      end
    end

    context "when a row without id carries the literal string 'false' in _destroy" do
      let(:params_hash) do
        {
          'recovery_diary_record_attributes' => {
            'students_attributes' => [
              { 'student_id' => persisted_student.student_id.to_s, 'score' => '8.0', '_destroy' => 'false' }
            ]
          }
        }
      end

      it 'treats the row as active and reuses the persisted id' do
        result = controller.send(:reuse_existing_student_ids, params_hash)

        expect(students_attributes_from(result).first['id']).to eq(persisted_student.id)
      end
    end

    context 'when there are no students to reconcile' do
      it 'returns the hash unchanged for a blank students list' do
        params_hash = { 'recovery_diary_record_attributes' => { 'students_attributes' => [] } }

        expect(controller.send(:reuse_existing_student_ids, params_hash)).to eq(params_hash)
      end

      it 'returns the hash unchanged when the recovery_diary_record_attributes key is missing' do
        expect(controller.send(:reuse_existing_student_ids, {})).to eq({})
      end
    end
  end

  describe '#update reconciliation on save' do
    let(:recovery_diary_record) do
      create(:recovery_diary_record, :with_teacher_discipline_classroom, :with_students)
    end
    let(:persisted_student) { recovery_diary_record.students.first }

    before do
      controller.instance_variable_set(
        :@avaliation_recovery_diary_record,
        instance_double(AvaliationRecoveryDiaryRecord, recovery_diary_record: recovery_diary_record)
      )
      allow(Honeybadger).to receive(:notify)
      # A trava de score do model (discard_score_change_for_inactive_student) só
      # persiste a nota de alunos enturmados na recorded_at. Aqui o foco é a
      # reconciliação de id no save, então consideramos o aluno enturmado.
      allow_any_instance_of(RecoveryDiaryRecordStudent)
        .to receive(:student_enrolled_on_recorded_at?).and_return(true)
    end

    # Regressão-alvo: um aluno reenviado SEM id (form manipulado/forjado) deve
    # atualizar a linha existente (com a nota), não inserir uma duplicata.
    it 'updates the existing recovery student row (with its score) instead of inserting a duplicate' do
      params_hash = {
        'recovery_diary_record_attributes' => {
          'students_attributes' => [
            { 'student_id' => persisted_student.student_id.to_s, 'score' => '9.0' }
          ]
        }
      }

      reconciled = controller.send(:reuse_existing_student_ids, params_hash)
      students_attributes = reconciled['recovery_diary_record_attributes']['students_attributes']

      expect { recovery_diary_record.update!(students_attributes: students_attributes) }
        .not_to(change { recovery_diary_record.reload.students.count })

      expect(persisted_student.reload.score).to eq(9.0)
    end

    # Cobre o encadeamento real dos dois reorganizadores de params
    # (list_students_by_active -> reuse_existing_student_ids -> save), incluindo o
    # handoff de shape (Hash de índices -> Array) entre eles.
    it 'reconciles the params shape end-to-end and updates the existing row' do
      params_hash = {
        'recovery_diary_record_attributes' => {
          'students_attributes' => {
            '0' => { 'student_id' => persisted_student.student_id.to_s, 'score' => '7.5' }
          }
        }
      }

      reorganized = controller.send(:list_students_by_active, params_hash)
      reconciled = controller.send(:reuse_existing_student_ids, reorganized)
      students_attributes = reconciled['recovery_diary_record_attributes']['students_attributes']

      expect { recovery_diary_record.update!(students_attributes: students_attributes) }
        .not_to(change { recovery_diary_record.reload.students.count })

      expect(persisted_student.reload.score).to eq(7.5)
    end

    # Caso residual (CRITICAL): duas linhas sem id para o mesmo aluno não podem
    # inserir uma duplicata — a excedente é marcada para exclusão e a nota da
    # primeira linha atualiza a linha existente.
    it 'does not insert a duplicate when two id-less rows target the same student' do
      params_hash = {
        'recovery_diary_record_attributes' => {
          'students_attributes' => [
            { 'student_id' => persisted_student.student_id.to_s, 'score' => '9.0' },
            { 'student_id' => persisted_student.student_id.to_s, 'score' => '3.0' }
          ]
        }
      }

      reconciled = controller.send(:reuse_existing_student_ids, params_hash)
      students_attributes = reconciled['recovery_diary_record_attributes']['students_attributes']

      expect { recovery_diary_record.update!(students_attributes: students_attributes) }
        .not_to(change { recovery_diary_record.reload.students.count })

      expect(persisted_student.reload.score).to eq(9.0)
    end
  end

  # Numa área do conhecimento que agrupa descritores, o professor tem o perfil na agrupadora e só
  # lança na disciplina real da área. A agrupadora continua valendo como a área inteira no filtro
  # padrão, e o lançamento feito na disciplina real continua alcançável.
  describe 'when the teacher profile is on the grouper of a knowledge area that groups descriptors' do
    include_context 'teacher profile on a knowledge area grouper'

    let(:test_setting) { build_stubbed(:test_setting, number_of_decimal_places: 1) }
    let(:recorded_at) { Date.current }

    def build_recovery(discipline)
      create(
        :recovery_diary_record,
        :with_students,
        :with_teacher_discipline_classroom,
        classroom: grouped_classroom,
        discipline: discipline,
        teacher: grouped_teacher,
        recorded_at: recorded_at
      )
    end

    let(:grouper_avaliation) do
      create(:avaliation, discipline: grouper_discipline, classroom: grouped_classroom,
                          teacher_id: grouped_teacher.id)
    end
    let(:real_avaliation) do
      create(:avaliation, discipline: real_discipline, classroom: grouped_classroom,
                          teacher_id: grouped_teacher.id)
    end

    let!(:grouper_record) do
      create(:avaliation_recovery_diary_record, avaliation: grouper_avaliation,
                                                recovery_diary_record: build_recovery(grouper_discipline))
    end
    let!(:real_record) do
      create(:avaliation_recovery_diary_record, avaliation: real_avaliation,
                                                recovery_diary_record: build_recovery(real_discipline))
    end

    before do
      allow(controller).to receive(:current_test_setting).and_return(test_setting)
    end

    it 'lists the real disciplines of the area and leaves the discipline of the new record empty' do
      get :new, params: { locale: 'pt-BR' }

      expect(assigns(:avaliation_recovery_diary_record).recovery_diary_record.discipline_id).to be_nil
      expect(assigns(:disciplines)).to include(real_discipline)
      expect(assigns(:disciplines)).not_to include(grouper_discipline, unlinked_real_discipline)
    end

    it 'lists the records of the whole area with the grouper as the default filter' do
      get :index, params: { locale: 'pt-BR' }

      expect(assigns(:avaliation_recovery_diary_records)).to include(grouper_record, real_record)
      expect(assigns(:filter).by_discipline_id).to eq(grouper_discipline.id)
    end

    it 'lists only the records of the discipline chosen in the filter' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: real_discipline.id } }

      expect(assigns(:avaliation_recovery_diary_records)).to contain_exactly(real_record)
    end

    it 'fetches the avaliations of the real discipline of the record' do
      controller.instance_variable_set(:@avaliation_recovery_diary_record, real_record)

      avaliations = controller.send(:fetch_avaliations)

      expect(avaliations).to include(real_avaliation)
      expect(avaliations).not_to include(grouper_avaliation)
    end
  end

  describe '#number_of_decimal_places' do
    subject(:precision) { controller.send(:number_of_decimal_places) }

    let(:avaliation_test_setting) { instance_double(TestSetting, number_of_decimal_places: 2) }
    let(:avaliation) { instance_double(Avaliation, test_setting: avaliation_test_setting) }
    let(:record) { instance_double(AvaliationRecoveryDiaryRecord, avaliation: avaliation) }

    before do
      controller.instance_variable_set(:@avaliation_recovery_diary_record, record)
      allow(controller).to receive(:current_test_setting).and_return(profile_test_setting)
    end

    context 'when only the avaliation has a test setting' do
      let(:profile_test_setting) { nil }

      it { is_expected.to eq(2) }
    end

    context 'when the record has no avaliation' do
      let(:avaliation) { nil }
      let(:profile_test_setting) { instance_double(TestSetting, number_of_decimal_places: 1) }

      it { is_expected.to eq(1) }
    end

    context 'when neither the avaliation nor the profile classroom has a test setting' do
      let(:avaliation) { instance_double(Avaliation, test_setting: nil) }
      let(:profile_test_setting) { nil }

      it { is_expected.to be_nil }
    end
  end

  describe '#edit' do
    let(:entity) { Entity.find_by(domain: 'test.host') }

    around do |example|
      entity.using_connection { example.run }
    end

    let(:profile_classroom) { create(:classroom, :with_classroom_semester_steps) }
    let(:profile_discipline) { create(:discipline) }
    let(:teacher) { create(:teacher) }
    let(:current_user) do
      create(:user, :with_user_role_administrator, current_classroom_id: profile_classroom.id)
    end

    let(:record_classroom) do
      create(
        :classroom,
        :score_type_numeric_and_concept_create_rule,
        :with_classroom_semester_steps
      )
    end
    let(:avaliation_test_setting) do
      create(:test_setting, year: 2001, number_of_decimal_places: 1)
    end
    let(:avaliation) do
      create(
        :avaliation,
        :with_teacher_discipline_classroom,
        teacher: teacher,
        classroom: record_classroom,
        test_setting: avaliation_test_setting
      )
    end
    let(:recovery_diary_record) do
      create(
        :recovery_diary_record,
        :with_teacher_discipline_classroom,
        :with_students,
        classroom: record_classroom,
        discipline: avaliation.discipline,
        teacher: teacher,
        recorded_at: avaliation.test_date
      )
    end
    let(:avaliation_recovery_diary_record) do
      create(
        :avaliation_recovery_diary_record,
        avaliation: avaliation,
        recovery_diary_record: recovery_diary_record
      )
    end

    before do
      sign_in(current_user)
      allow(controller).to receive(:authorize).and_return(true)
      allow(controller).to receive(:current_user_classroom).and_return(profile_classroom)
      allow(controller).to receive(:current_user_discipline).and_return(profile_discipline)
      allow(controller).to receive(:current_teacher).and_return(teacher)
      allow(controller).to receive(:current_unity).and_return(profile_classroom.unity)
      allow(controller).to receive(:current_test_setting).and_return(nil)

      create(:daily_note, avaliation: avaliation)
    end

    it 'uses the decimal places of the avaliation when the profile classroom has no test setting' do
      get :edit, params: { id: avaliation_recovery_diary_record.id, locale: 'pt-BR' }

      expect(response).to have_http_status(:ok)
      expect(assigns(:number_of_decimal_places)).to eq(1)
    end
  end
end
