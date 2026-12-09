require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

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

  describe '#index' do
    let(:unity) { create(:unity) }
    let(:classroom) { create(:classroom, unity: unity) }
    let(:teacher) { create(:teacher) }
    let(:user) { create(:user, :with_user_role_teacher, admin: false, teacher: teacher) }

    it 'redirects to the root path asking for a unity' do
      sign_in(user)
      allow(controller).to receive(:current_teacher).and_return(teacher)
      allow(controller).to receive(:current_user_classroom).and_return(classroom)
      allow(controller).to receive(:current_unity).and_return(nil)

      get :index, params: { locale: 'pt-BR' }

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_unity'))
    end
  end

  describe '#create' do
    let(:resource_params) { ActionController::Parameters.new(avaliation_id: 0).permit! }

    before do
      allow(controller).to receive(:set_options_by_user)
      allow(controller).to receive(:render)
      allow(controller).to receive(:redirect_to)
      allow(controller).to receive(:resource_params).and_return(resource_params)
      # A action é chamada sem request: a autorização e o alcance da turma têm request próprio abaixo
      allow(controller).to receive(:authorize).and_return(true)
      allow(controller).to receive(:authorize_classroom_reach)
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

  # Nota e turma vêm da requisição: sem o alcance da turma, o id trocado na URL lê e grava
  # nota de turma de outro professor
  describe 'authorization' do
    let!(:daily_note) { create(:daily_note) }
    # A avaliação não tem teacher: o vínculo de lançamento vem da turma e da disciplina
    let(:teacher) { Teacher.find(daily_note.classroom.teacher_discipline_classrooms.first.teacher_id) }

    before do
      allow(controller).to receive(:require_current_classroom).and_return(true)
      allow(controller).to receive(:require_teacher).and_return(true)
    end

    def teacher_user(teacher_record)
      create(:user, :with_user_role_teacher, admin: false, teacher: teacher_record).tap do |created_user|
        create(
          :role_permission,
          role: created_user.current_user_role.role,
          feature: 'daily_notes',
          permission: Permissions::CHANGE
        )
      end
    end

    # O rescue_from Exception da ApplicationController também redireciona para a raiz, e sem
    # flash[:error]: os exemplos de negação conferem o flash para não passar quando a action
    # estoura em vez de negar
    context 'when the current teacher is linked to the classroom' do
      before { sign_in(teacher_user(teacher)) }

      it 'creates the daily note and redirects to its edit form' do
        post :create, params: { locale: 'pt-BR', daily_note: { avaliation_id: daily_note.avaliation_id } }

        expect(response).to redirect_to(edit_daily_note_path(daily_note))
      end

      # A tela manda sempre a avaliação da própria nota: a dispensa não pode gravar fora dela
      it 'writes the exemption on the avaliation of the note' do
        # A dispensa deriva a série da turma da avaliação
        create(:classrooms_grade, classroom: daily_note.classroom)

        student = create(:student)
        other_avaliation = create(:avaliation, :with_teacher_discipline_classroom)

        post :exempt_students, params: {
          locale: 'pt-BR',
          id: daily_note.id,
          exemption_students_ids: student.id.to_s,
          exemption_avaliation_id: other_avaliation.id,
          reason: 'Motivo',
          format: :js
        }

        expect(
          AvaliationExemption.find_by(student_id: student.id, avaliation_id: daily_note.avaliation_id)
        ).to be_present
        expect(
          AvaliationExemption.find_by(student_id: student.id, avaliation_id: other_avaliation.id)
        ).to be_nil
      end
    end

    context 'when the current teacher has no link to the classroom' do
      let(:other_avaliation) { create(:avaliation, :with_teacher_discipline_classroom) }

      before { sign_in(teacher_user(create(:teacher))) }

      it 'denies the creation and writes nothing' do
        expect(other_avaliation.classroom_id).not_to eq(daily_note.classroom_id)

        expect do
          post :create, params: { locale: 'pt-BR', daily_note: { avaliation_id: other_avaliation.id } }
        end.not_to change(DailyNote, :count)

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies reading the note of the classroom' do
        get :edit, params: { locale: 'pt-BR', id: daily_note.id }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the history of the note of the classroom' do
        get :history, params: { locale: 'pt-BR', id: daily_note.id }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the destruction of the note of the classroom' do
        note_id = daily_note.id

        expect do
          delete :destroy, params: { locale: 'pt-BR', id: note_id }
        end.not_to change(DailyNote, :count)

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the search of the notes of the classroom' do
        get :search, params: {
          locale: 'pt-BR', filter: { by_classroom_id: daily_note.classroom_id }
        }, format: :json

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the exemption of the students of the note' do
        expect do
          post :exempt_students, params: {
            locale: 'pt-BR',
            id: daily_note.id,
            exemption_students_ids: create(:student).id.to_s,
            exemption_avaliation_id: daily_note.avaliation_id,
            reason: 'Motivo',
            format: :js
          }
        end.not_to change(AvaliationExemption, :count)

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the undo of the exemption of the note' do
        # A dispensa deriva a série da turma da avaliação
        create(:classrooms_grade, classroom: daily_note.classroom)

        exemption = create(
          :avaliation_exemption,
          avaliation: Avaliation.find(daily_note.avaliation_id),
          student: create(:student),
          teacher_id: teacher.id
        )

        post :undo_exemption, params: {
          locale: 'pt-BR',
          id: daily_note.id,
          avaliation_id: daily_note.avaliation_id,
          student_id: exemption.student_id,
          format: :js
        }

        expect(AvaliationExemption.exists?(exemption.id)).to eq(true)
        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end
    end

    # A avaliação da dispensa vem num parâmetro separado do id da nota: aceitá-la desfaz a
    # dispensa de outra turma
    context 'when the undo sends the avaliation of another classroom' do
      let(:other_avaliation) { create(:avaliation, :with_teacher_discipline_classroom) }

      before { sign_in(teacher_user(teacher)) }

      it 'keeps the exemption of the other avaliation' do
        create(:classrooms_grade, classroom: other_avaliation.classroom)

        other_exemption = create(
          :avaliation_exemption,
          avaliation: Avaliation.find(other_avaliation.id),
          student: create(:student),
          teacher_id: other_avaliation.teacher_id
        )

        post :undo_exemption, params: {
          locale: 'pt-BR',
          id: daily_note.id,
          avaliation_id: other_avaliation.id,
          student_id: other_exemption.student_id,
          format: :js
        }

        expect(AvaliationExemption.exists?(other_exemption.id)).to eq(true)
      end
    end

    # A busca atende as telas de recuperação, e a turma vem no filtro da requisição: sem o
    # recorte pelo alcance do usuário, o filtro omitido devolve nota de qualquer turma da rede
    context 'when the search has no classroom filter' do
      let!(:other_daily_note) { create(:daily_note) }

      before { sign_in(teacher_user(teacher)) }

      it 'returns only the notes of the classrooms of the teacher' do
        get :search, params: { locale: 'pt-BR' }, format: :json

        expect(response).to have_http_status(:ok)
        expect(searched_note_ids).to eq([daily_note.id])
      end

      # A opção em branco do select2 chega com este id: escolhê-la equivale a não filtrar
      it 'treats the blank option of the filter as no classroom filter' do
        get :search, params: {
          locale: 'pt-BR', filter: { by_classroom_id: Select2Input::EMPTY_ELEMENT_ID }
        }, format: :json

        expect(response).to have_http_status(:ok)
        expect(searched_note_ids).to eq([daily_note.id])
      end

      it 'returns only the notes of the classroom of the filter' do
        get :search, params: { locale: 'pt-BR', filter: { by_classroom_id: daily_note.classroom_id } },
                     format: :json

        expect(response).to have_http_status(:ok)
        expect(searched_note_ids).to eq([daily_note.id])
      end
    end

    context 'when the role sees only a recovery screen' do
      it 'accepts the search' do
        recovery_user = create(:user, :with_user_role_teacher, admin: false, teacher: teacher)
        create(
          :role_permission,
          role: recovery_user.user_roles.first.role,
          feature: 'school_term_recovery_diary_records',
          permission: Permissions::READ
        )
        sign_in(recovery_user)

        get :search, params: { locale: 'pt-BR', filter: { by_classroom_id: daily_note.classroom_id } },
                     format: :json

        expect(response).to have_http_status(:ok)
        expect(searched_note_ids).to eq([daily_note.id])
      end
    end

    context 'when the role has no permission on daily notes nor on the recovery screens' do
      it 'denies the search' do
        sign_in(create(:user, :with_user_role_teacher, admin: false, teacher: teacher))

        get :search, params: { locale: 'pt-BR', filter: { by_classroom_id: daily_note.classroom_id } },
                     format: :json

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.default'))
      end
    end

    def searched_note_ids
      JSON.parse(response.body)['daily_notes'].map { |note_json| note_json['id'] }
    end

    # Professor que saiu da turma: a sincronização descarta o vínculo, e a recusa aponta a
    # escola como quem corrige o lançamento
    context 'when the link of the current teacher to the classroom was discarded' do
      let(:teacher_without_link_message) do
        'Você não tem mais vínculo com esta turma. Para corrigir algum lançamento, procure a secretaria da escola.'
      end

      before do
        sign_in(teacher_user(teacher))
        TeacherDisciplineClassroom.where(teacher_id: teacher.id, classroom_id: daily_note.classroom_id)
                                  .each(&:discard)
      end

      it 'denies reading the note with the message about the link' do
        get :edit, params: { locale: 'pt-BR', id: daily_note.id }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(teacher_without_link_message)
      end

      it 'denies the update with the message about the link' do
        put :update, params: {
          locale: 'pt-BR',
          id: daily_note.id,
          daily_note: { avaliation_id: daily_note.avaliation_id }
        }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(teacher_without_link_message)
      end
    end

    context 'when the update sends the avaliation of another classroom' do
      let(:other_avaliation) { create(:avaliation, :with_teacher_discipline_classroom) }

      before { sign_in(teacher_user(teacher)) }

      it 'keeps the avaliation of the note' do
        original_avaliation_id = daily_note.avaliation_id

        put :update, params: {
          locale: 'pt-BR',
          id: daily_note.id,
          daily_note: { avaliation_id: other_avaliation.id }
        }

        expect(daily_note.reload.avaliation_id).to eq(original_avaliation_id)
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

  # A dispensa de aluno só valida com a nota vazia (ensure_no_score_for_avaliation), por isso a
  # ação zera a nota antes do save!: sem transação, a recusa da dispensa deixa a nota apagada
  describe '#exempt_students' do
    let(:user) { create(:user, :with_user_role_administrator) }
    let(:daily_note) { create(:daily_note) }
    let!(:first_daily_note_student) { create(:daily_note_student, daily_note: daily_note, note: 8) }
    let!(:second_daily_note_student) { create(:daily_note_student, daily_note: daily_note, note: 8) }

    let(:exemption_params) do
      {
        locale: 'pt-BR',
        id: daily_note.id,
        exemption_avaliation_id: daily_note.avaliation_id,
        exemption_students_ids: [
          first_daily_note_student.student_id,
          second_daily_note_student.student_id
        ].join(','),
        reason: 'Atestado médico',
        format: :js
      }
    end

    let(:single_student_exemption_params) do
      exemption_params.merge(exemption_students_ids: first_daily_note_student.student_id.to_s)
    end

    let(:exempted_students_ids) { JSON.parse(controller.instance_variable_get(:@students_ids)) }

    before do
      sign_in(user)
      allow(controller).to receive(:require_current_classroom).and_return(true)
      allow(controller).to receive(:require_teacher).and_return(true)
      allow(controller).to receive(:authorize).and_return(true)
      allow(controller).to receive(:authorize_classroom_reach)
    end

    context 'when the validation refuses the exemption' do
      before do
        allow_any_instance_of(AvaliationExemption).to receive(:save!) do |exemption|
          exemption.errors.add(:base, I18n.t('errors.messages.not_allowed_to_post_in_date'))
          raise ActiveRecord::RecordInvalid, exemption
        end
      end

      it 'keeps the notes that were already posted' do
        post :exempt_students, params: exemption_params, xhr: true

        expect(first_daily_note_student.reload.note).to eq(8)
        expect(second_daily_note_student.reload.note).to eq(8)
      end

      it 'removes every refused student from the exempted list' do
        post :exempt_students, params: exemption_params, xhr: true

        expect(exempted_students_ids).to eq([])
      end

      it 'exposes the refusal message once and does not track it as an error' do
        expect(Honeybadger).not_to receive(:notify)

        post :exempt_students, params: single_student_exemption_params, xhr: true

        expect(controller.instance_variable_get(:@exemption_errors)).to eq(
          [I18n.t('errors.messages.not_allowed_to_post_in_date')]
        )
      end
    end

    context 'when only part of the batch is refused' do
      before do
        allow_any_instance_of(AvaliationExemption).to receive(:save!) do |exemption|
          next true unless exemption.student_id.to_i == second_daily_note_student.student_id.to_i

          exemption.errors.add(:base, I18n.t('errors.messages.not_allowed_to_post_in_date'))
          raise ActiveRecord::RecordInvalid, exemption
        end
      end

      it 'names the refused student in the message and keeps the rest of the batch exempted' do
        post :exempt_students, params: exemption_params, xhr: true

        expect(controller.instance_variable_get(:@exemption_errors)).to eq(
          [
            "#{second_daily_note_student.student.name}: " \
              "#{I18n.t('errors.messages.not_allowed_to_post_in_date')}"
          ]
        )
        expect(exempted_students_ids).to eq([first_daily_note_student.student_id.to_s])
        expect(first_daily_note_student.reload.note).to be_nil
        expect(second_daily_note_student.reload.note).to eq(8)
      end
    end

    context 'when the exemption fails for an unexpected reason' do
      let(:failure_message) { I18n.t('daily_notes.exempt_students.exemption_failure') }

      before do
        allow_any_instance_of(AvaliationExemption).to receive(:save!).and_raise(ArgumentError)
      end

      it 'keeps the notes and names every student of the batch that failed' do
        expect(Honeybadger).to receive(:notify).at_least(:once)

        post :exempt_students, params: exemption_params, xhr: true

        expect(first_daily_note_student.reload.note).to eq(8)
        expect(second_daily_note_student.reload.note).to eq(8)
        expect(controller.instance_variable_get(:@exemption_errors)).to match_array(
          [
            "#{first_daily_note_student.student.name}: #{failure_message}",
            "#{second_daily_note_student.student.name}: #{failure_message}"
          ]
        )
      end

      # Fora do lote a tela é do próprio aluno: o nome na mensagem seria repetição
      it 'keeps the message generic when a single student is exempted' do
        expect(Honeybadger).to receive(:notify).at_least(:once)

        post :exempt_students, params: single_student_exemption_params, xhr: true

        expect(controller.instance_variable_get(:@exemption_errors)).to eq([failure_message])
      end
    end

    # A leitura do registro pode falhar antes de a dispensa existir: o aviso não pode levantar
    # outra exceção no lugar de responder, e sem o nome disponível a mensagem fica genérica
    context 'when the exemption lookup fails before the record exists' do
      let(:failure_message) { I18n.t('daily_notes.exempt_students.exemption_failure') }

      before do
        allow(AvaliationExemption).to receive(:find_or_initialize_by)
          .and_raise(ActiveRecord::StatementInvalid.new('conexão interrompida durante a busca'))
      end

      it 'answers with the generic message for the whole batch' do
        expect(Honeybadger).to receive(:notify).at_least(:once)

        expect { post :exempt_students, params: exemption_params, xhr: true }.not_to raise_error

        expect(response).to have_http_status(:ok)
        expect(controller.instance_variable_get(:@exemption_errors)).to eq([failure_message])
        expect(exempted_students_ids).to eq([])
        expect(first_daily_note_student.reload.note).to eq(8)
        expect(second_daily_note_student.reload.note).to eq(8)
      end
    end

    # Percorre a validação real da dispensa: só a checagem de data de lançamento é substituída,
    # porque o calendário da escola não é montado neste spec
    context 'when the posting date validation refuses the exemption' do
      before do
        create(:classrooms_grade, classroom: daily_note.classroom, grade: create(:grade))
        allow_any_instance_of(PostingDateChecker).to receive(:check).and_return(false)
        allow(controller).to receive(:current_teacher_id).and_return(daily_note.avaliation.teacher_id)
      end

      it 'keeps the note and exposes the message of the validation' do
        expect(Honeybadger).not_to receive(:notify)

        post :exempt_students, params: single_student_exemption_params, xhr: true

        expect(first_daily_note_student.reload.note).to eq(8)
        expect(controller.instance_variable_get(:@exemption_errors)).to eq(
          [I18n.t('errors.messages.not_allowed_to_post_in_date')]
        )
      end
    end

    context 'when the exemption is saved' do
      before do
        allow_any_instance_of(AvaliationExemption).to receive(:save!).and_return(true)
      end

      it 'clears the note and keeps the students in the exempted list' do
        post :exempt_students, params: exemption_params, xhr: true

        expect(first_daily_note_student.reload.note).to be_nil
        expect(exempted_students_ids).to match_array(
          [first_daily_note_student.student_id.to_s, second_daily_note_student.student_id.to_s]
        )
      end

      # O que a dispensa valida é a nota já zerada: se a gravação vier antes do delete_note, a
      # validação ensure_no_score_for_avaliation recusa todo aluno com nota lançada
      it 'clears the note before the exemption is saved' do
        note_seen_by_save = :not_called

        allow_any_instance_of(AvaliationExemption).to receive(:save!) do |exemption|
          daily_note_student = DailyNoteStudent.find_by(
            daily_note_id: daily_note.id,
            student_id: exemption.student_id
          )
          note_seen_by_save = daily_note_student.note
          true
        end

        post :exempt_students, params: exemption_params, xhr: true

        expect(note_seen_by_save).to be_nil
      end
    end

    # A mensagem da recusa viaja no corpo da resposta, que é avaliado como JS: entidade HTML nela
    # apareceria na tela em vez do texto. O nome do aluno no lote pode ter apóstrofo
    describe 'the refusal alert in the response' do
      render_views

      before do
        allow_any_instance_of(AvaliationExemption).to receive(:save!) do |exemption|
          exemption.errors.add(:base, "Motivo do aluno D'Ávila não serve")
          raise ActiveRecord::RecordInvalid, exemption
        end
      end

      it 'keeps the message free of html escape' do
        post :exempt_students, params: single_student_exemption_params, xhr: true

        expect(response.body).to include("Motivo do aluno D'Ávila não serve")
        expect(response.body).not_to include('&#39;')
      end

      # Cada recusa do lote vira uma linha do aviso: emendadas, o nome e a mensagem de um aluno
      # não se separam do próximo
      it 'keeps each refusal of the batch in its own line' do
        post :exempt_students, params: exemption_params, xhr: true

        messages = [
          "#{first_daily_note_student.student.name}: Motivo do aluno D'Ávila não serve",
          "#{second_daily_note_student.student.name}: Motivo do aluno D'Ávila não serve"
        ]

        expect(response.body).to include(messages.to_json)
        expect(response.body).not_to include(messages.join(' '))
      end
    end
  end

  # Numa área do conhecimento que agrupa descritores, o professor tem o perfil na agrupadora e só
  # lança a nota na disciplina real da área. A agrupadora continua valendo como a área inteira no
  # filtro padrão da listagem.
  describe 'when the teacher profile is on the grouper of a knowledge area that groups descriptors' do
    include_context 'teacher profile on a knowledge area grouper'

    def build_daily_note(discipline)
      avaliation = create(:avaliation, classroom: grouped_classroom, discipline: discipline,
                                       teacher_id: grouped_teacher.id)

      create(:daily_note, avaliation: avaliation)
    end

    let!(:grouper_daily_note) { build_daily_note(grouper_discipline) }
    let!(:real_daily_note) { build_daily_note(real_discipline) }

    before do
      allow(controller).to receive(:require_teacher).and_return(true)
    end

    it 'lists the real disciplines of the area in the form' do
      get :new, params: { locale: 'pt-BR' }

      expect(assigns(:disciplines)).to include(real_discipline)
      expect(assigns(:disciplines)).not_to include(grouper_discipline)
    end

    it 'lists the daily notes of the whole area with the grouper as the default filter' do
      get :index, params: { locale: 'pt-BR' }

      expect(assigns(:daily_notes)).to include(grouper_daily_note, real_daily_note)
      expect(assigns(:filter).by_discipline_id).to eq(grouper_discipline.id)
    end

    it 'lists only the daily notes of the discipline chosen in the filter' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: real_discipline.id } }

      expect(assigns(:daily_notes)).to contain_exactly(real_daily_note)
    end
  end
end
