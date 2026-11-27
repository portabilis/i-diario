# frozen_string_literal: true

require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

RSpec.describe AvaliationsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }
  let(:teacher) { create(:teacher) }
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity) }
  let(:classroom) { create(:classroom, unity: unity, school_calendar: school_calendar) }
  let(:discipline) { create(:discipline) }
  let!(:teacher_discipline_classroom) do
    create(:teacher_discipline_classroom,
           teacher: teacher,
           discipline: discipline,
           classroom: classroom)
  end

  before do
    entity.using_connection do
      sign_in(user)

      allow(controller).to receive(:authorize).and_return(true)
      allow(controller).to receive(:require_current_classroom).and_return(true)
      allow(controller).to receive(:require_current_teacher).and_return(true)
      allow(controller).to receive(:require_allow_to_modify_prev_years).and_return(true)
      allow(controller).to receive(:current_teacher).and_return(teacher)
      allow(controller).to receive(:current_teacher_id).and_return(teacher.id)
      allow(controller).to receive(:current_unity).and_return(unity)
      allow(controller).to receive(:current_school_year).and_return(classroom.year)
      allow(controller).to receive(:current_school_calendar).and_return(school_calendar)
      allow(controller).to receive(:current_user_classroom).and_return(classroom)
      allow(controller).to receive(:current_user_discipline).and_return(discipline)
      allow(controller).to receive(:score_types_redirect).and_return(nil)
      allow(controller).to receive(:not_allow_numerical_exam).and_return(nil)
    end
  end

  # Quando nao existe TestSetting para o ano da turma, o professor deve ser
  # redirecionado com mensagem de erro ao tentar criar uma avaliacao.
  # Reproduz Honeybadger fault #128563728
  describe '#new' do
    context 'when there are no test settings for the classroom year' do
      before do
        entity.using_connection do
          TestSetting.where(year: classroom.year).destroy_all
        end
      end

      it 'redirects to avaliations index with error message' do
        entity.using_connection do
          get :new, params: { locale: 'pt-BR' }

          expect(response).to redirect_to(avaliations_path)
          expect(flash[:error]).to eq('É necessário configurar uma avaliação numérica')
        end
      end
    end

    context 'when test settings exist for the classroom year' do
      before do
        entity.using_connection do
          TestSetting.find_or_create_by!(year: classroom.year) do |ts|
            ts.exam_setting_type = ExamSettingTypes::GENERAL
            ts.maximum_score = 10
            ts.number_of_decimal_places = 2
            ts.average_calculation_type = AverageCalculationTypes::ARITHMETIC
          end
        end
      end

      it 'does not redirect' do
        entity.using_connection do
          get :new, params: { locale: 'pt-BR' }

          expect(response).not_to redirect_to(avaliations_path)
        end
      end

      # Quando a configuracao geral permite recuperacao automatica, o checkbox
      # "Criar recuperacao desta avaliacao" deve vir marcado por padrao.
      context 'when allow_automatic_avaliation_recovery is enabled' do
        before do
          entity.using_connection do
            GeneralConfiguration.current.update!(allow_automatic_avaliation_recovery: true)
          end
        end

        it 'marks should_create_recovery as true by default' do
          entity.using_connection do
            get :new, params: { locale: 'pt-BR' }

            expect(assigns(:avaliation).should_create_recovery).to eq(true)
          end
        end
      end

      context 'when allow_automatic_avaliation_recovery is disabled' do
        before do
          entity.using_connection do
            GeneralConfiguration.current.update!(allow_automatic_avaliation_recovery: false)
          end
        end

        it 'leaves should_create_recovery as false' do
          entity.using_connection do
            get :new, params: { locale: 'pt-BR' }

            expect(assigns(:avaliation).should_create_recovery).to eq(false)
          end
        end
      end
    end
  end

  # Professores nao podem desabilitar a criacao automatica de recuperacao quando a
  # configuracao geral esta habilitada: o checkbox fica travado e o valor e forcado
  # no servidor. Usuarios administradores/funcionarios continuam podendo desmarcar.
  describe '#index' do
    it 'redirects to the root path asking for a unity' do
      entity.using_connection do
        allow(controller).to receive(:current_unity).and_return(nil)

        get :index, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_unity'))
      end
    end
  end

  describe 'should_create_recovery lock for teachers' do
    before do
      allow(controller).to receive(:current_user).and_return(user)
    end

    context 'when allow_automatic_avaliation_recovery is enabled' do
      before do
        entity.using_connection do
          GeneralConfiguration.current.update!(allow_automatic_avaliation_recovery: true)
        end
      end

      it 'locks the checkbox when the current user is a teacher' do
        entity.using_connection do
          allow(user).to receive(:teacher?).and_return(true)

          get :new, params: { locale: 'pt-BR' }

          expect(assigns(:force_recovery_creation)).to eq(true)
        end
      end

      it 'does not lock the checkbox for non-teacher users' do
        entity.using_connection do
          allow(user).to receive(:teacher?).and_return(false)

          get :new, params: { locale: 'pt-BR' }

          expect(assigns(:force_recovery_creation)).to eq(false)
        end
      end

      it 'forces should_create_recovery to true on create even when submitted as false' do
        entity.using_connection do
          allow(user).to receive(:teacher?).and_return(true)

          post :create, params: {
            locale: 'pt-BR',
            avaliation: {
              classroom_id: classroom.id,
              discipline_id: discipline.id,
              test_date: Time.zone.today,
              description: 'Avaliacao trava recuperacao',
              grade_ids: classroom.grade_ids.join(','),
              should_create_recovery: '0'
            }
          }

          expect(assigns(:resource).should_create_recovery).to eq(true)
        end
      end

      it 'forces should_create_recovery to true on update even when submitted as false' do
        entity.using_connection do
          allow(user).to receive(:teacher?).and_return(true)

          # Avaliacao em memoria: isola o forcing do controller das validacoes do
          # model (dia letivo, data de postagem etc.), que nao sao o foco do teste.
          avaliation = Avaliation.new
          allow(controller).to receive(:resource).and_return(avaliation)

          patch :update, params: {
            locale: 'pt-BR',
            id: 1,
            avaliation: {
              grade_ids: '',
              should_create_recovery: '0'
            }
          }

          expect(assigns(:avaliation).should_create_recovery).to eq(true)
        end
      end

      it 'forces should_create_recovery to true on create_multiple_classrooms even when submitted as false' do
        entity.using_connection do
          allow(user).to receive(:teacher?).and_return(true)

          post :create_multiple_classrooms, params: {
            locale: 'pt-BR',
            avaliation_multiple_creator_form: {
              unity_id: unity.id,
              discipline_id: discipline.id,
              school_calendar_id: school_calendar.id,
              avaliations_attributes: {
                '0' => {
                  include: '1',
                  classroom_id: classroom.id,
                  test_date: Time.zone.today,
                  grade_ids: classroom.grade_ids.join(','),
                  should_create_recovery: '0'
                }
              }
            }
          }

          avaliations = assigns(:avaliation_multiple_creator_form).avaliations

          expect(avaliations).not_to be_empty
          expect(avaliations.map(&:should_create_recovery)).to all(eq(true))
        end
      end

      # Admins/funcionarios continuam podendo desmarcar: o valor enviado deve ser
      # respeitado no servidor, sem forcar a criacao da recuperacao.
      it 'keeps should_create_recovery as false on create for non-teacher users' do
        entity.using_connection do
          allow(user).to receive(:teacher?).and_return(false)

          post :create, params: {
            locale: 'pt-BR',
            avaliation: {
              classroom_id: classroom.id,
              discipline_id: discipline.id,
              test_date: Time.zone.today,
              description: 'Avaliacao admin sem recuperacao',
              grade_ids: classroom.grade_ids.join(','),
              should_create_recovery: '0'
            }
          }

          expect(assigns(:resource).should_create_recovery).to eq(false)
        end
      end
    end

    context 'when allow_automatic_avaliation_recovery is disabled' do
      before do
        entity.using_connection do
          GeneralConfiguration.current.update!(allow_automatic_avaliation_recovery: false)
        end
      end

      it 'does not lock the checkbox even for teachers' do
        entity.using_connection do
          allow(user).to receive(:teacher?).and_return(true)

          get :new, params: { locale: 'pt-BR' }

          expect(assigns(:force_recovery_creation)).to eq(false)
        end
      end

      # Com a config desligada, nem mesmo o professor e forcado: o valor enviado
      # deve ser respeitado.
      it 'keeps should_create_recovery as false on create when teacher submits false' do
        entity.using_connection do
          allow(user).to receive(:teacher?).and_return(true)

          post :create, params: {
            locale: 'pt-BR',
            avaliation: {
              classroom_id: classroom.id,
              discipline_id: discipline.id,
              test_date: Time.zone.today,
              description: 'Avaliacao professor config desligada',
              grade_ids: classroom.grade_ids.join(','),
              should_create_recovery: '0'
            }
          }

          expect(assigns(:resource).should_create_recovery).to eq(false)
        end
      end
    end
  end

  # A lista de disciplinas do re-render precisa vir do mesmo metodo da tela inicial: admin e
  # funcionario nao tem vinculo de professor, entao um filtro por turma devolve lista vazia e o
  # campo Disciplina fica sem opcoes.
  describe '#create_multiple_classrooms' do
    # Os dados precisam ser criados dentro da mesma conexao (entity) usada pela action.
    before do
      entity.using_connection do
        @mc_unity = create(:unity)
        @mc_teacher = create(:teacher)
        @mc_discipline = create(:discipline)
        mc_school_calendar = create(:school_calendar, :with_one_step, unity: @mc_unity)
        @mc_classroom = create(:classroom, unity: @mc_unity, school_calendar: mc_school_calendar)
        create(:teacher_discipline_classroom,
               teacher: @mc_teacher,
               discipline: @mc_discipline,
               classroom: @mc_classroom)

        allow(controller).to receive(:current_teacher).and_return(@mc_teacher)
        allow(controller).to receive(:current_teacher_id).and_return(@mc_teacher.id)
        allow(controller).to receive(:current_unity).and_return(@mc_unity)
        allow(controller).to receive(:current_school_year).and_return(@mc_classroom.year)
        allow(controller).to receive(:current_school_calendar).and_return(mc_school_calendar)
        allow(controller).to receive(:current_user_classroom).and_return(@mc_classroom)
        allow(controller).to receive(:current_user_discipline).and_return(@mc_discipline)
      end
    end

    context 'when the form is invalid and the user is an administrator' do
      it 'assigns the disciplines of the current unity and teacher' do
        entity.using_connection do
          post :create_multiple_classrooms, params: {
            locale: 'pt-BR',
            avaliation_multiple_creator_form: {
              unity_id: @mc_unity.id,
              discipline_id: @mc_discipline.id,
              test_setting_id: ''
            }
          }

          expect(assigns(:avaliation_multiple_creator_form)).not_to be_valid
          expect(assigns(:disciplines)).to contain_exactly(@mc_discipline)
        end
      end
    end
  end

  describe '#multiple_classrooms' do
    # Os dados precisam ser criados dentro da mesma conexao (entity) usada pela
    # action, caso contrario load_avaliations! nao enxerga os registros.
    before do
      entity.using_connection do
        mc_unity = create(:unity)
        mc_teacher = create(:teacher)
        mc_discipline = create(:discipline)
        mc_school_calendar = create(:school_calendar, :with_one_step, unity: mc_unity)
        @mc_classroom = create(:classroom, unity: mc_unity)
        create(:teacher_discipline_classroom,
               teacher: mc_teacher,
               discipline: mc_discipline,
               classroom: @mc_classroom)

        TestSetting.find_or_create_by!(year: @mc_classroom.year) do |ts|
          ts.exam_setting_type = ExamSettingTypes::GENERAL
          ts.maximum_score = 10
          ts.number_of_decimal_places = 2
          ts.average_calculation_type = AverageCalculationTypes::ARITHMETIC
        end

        allow(controller).to receive(:current_teacher).and_return(mc_teacher)
        allow(controller).to receive(:current_teacher_id).and_return(mc_teacher.id)
        allow(controller).to receive(:current_unity).and_return(mc_unity)
        allow(controller).to receive(:current_school_year).and_return(mc_school_calendar.year)
        allow(controller).to receive(:current_school_calendar).and_return(mc_school_calendar)
        allow(controller).to receive(:current_user_classroom).and_return(@mc_classroom)
        allow(controller).to receive(:current_user_discipline).and_return(mc_discipline)
      end
    end

    context 'when allow_automatic_avaliation_recovery is enabled' do
      before do
        entity.using_connection do
          GeneralConfiguration.current.update!(allow_automatic_avaliation_recovery: true)
        end
      end

      it 'marks should_create_recovery as true for every loaded avaliation' do
        entity.using_connection do
          get :multiple_classrooms, params: { locale: 'pt-BR' }

          avaliations = assigns(:avaliation_multiple_creator_form).avaliations

          expect(avaliations).not_to be_empty
          expect(avaliations.map(&:should_create_recovery)).to all(eq(true))
        end
      end
    end

    context 'when allow_automatic_avaliation_recovery is disabled' do
      before do
        entity.using_connection do
          GeneralConfiguration.current.update!(allow_automatic_avaliation_recovery: false)
        end
      end

      it 'leaves should_create_recovery as false for every loaded avaliation' do
        entity.using_connection do
          get :multiple_classrooms, params: { locale: 'pt-BR' }

          avaliations = assigns(:avaliation_multiple_creator_form).avaliations

          expect(avaliations).not_to be_empty
          expect(avaliations.map(&:should_create_recovery)).to all(eq(false))
        end
      end
    end
  end

  # A avaliação já gravada acima do limite continua salvando quando o professor muda outros campos:
  # o formulário reenvia a descrição como está, e a atribuição localizada não pode marcá-la como
  # alterada.
  describe '#update with a saved description over the limit' do
    let(:saved_description) { 'a' * (Avaliation::DESCRIPTION_MAX_LENGTH + 12) }

    # Envia o formulário de edição com a data gravada e a descrição informada.
    def submit_description(description)
      avaliation = create(:avaliation, :with_teacher_discipline_classroom)
      avaliation.update_column(:description, saved_description)
      allow(controller).to receive(:resource).and_return(avaliation)

      patch :update, params: { locale: 'pt-BR', id: avaliation.id, avaliation: {
        test_date: I18n.l(avaliation.test_date), description: description,
        grade_ids: avaliation.grade_ids.join(',')
      } }
      assigns(:avaliation)
    end

    it 'keeps the description untouched and valid when it is submitted unchanged' do
      entity.using_connection do
        avaliation = submit_description(saved_description)

        expect(avaliation.description_changed?).to be(false)
        expect(avaliation.errors[:description]).to be_empty
      end
    end

    it 'enforces the limit when the description is edited' do
      entity.using_connection do
        avaliation = submit_description("#{saved_description}b")

        expect(avaliation.reload.description).to eq(saved_description)
        expect(avaliation.errors[:description]).to be_empty
      end
    end
  end

  # O servidor recusa a descrição acima do limite, mas a mensagem `too_long` não chega à tela: o
  # contador do campo já mostra o excesso. O formulário re-renderizado não pode repetir o aviso.
  describe '#create with an over-limit description' do
    render_views

    let(:over_limit_description) { 'a' * (Avaliation::DESCRIPTION_MAX_LENGTH + 116) }

    # O layout referencia os pacotes do webpack, que não são compilados no ambiente de teste.
    # Sem isso a renderização estoura, o tratamento genérico de erro assume e a requisição
    # redireciona antes de o formulário chegar à resposta.
    before do
      allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
      allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
    end

    # Avaliação válida em todos os campos: a descrição é o único motivo possível de recusa.
    let(:avaliation) { build(:avaliation, :with_teacher_discipline_classroom) }

    def submit_description(description)
      allow(controller).to receive(:current_teacher_id).and_return(avaliation.teacher_id)
      allow(controller).to receive(:current_school_calendar).and_return(avaliation.school_calendar)

      post :create, params: { locale: 'pt-BR', avaliation: {
        test_setting_id: avaliation.test_setting_id, classroom_id: avaliation.classroom_id,
        discipline_id: avaliation.discipline_id, test_date: I18n.l(avaliation.test_date),
        description: description, grade_ids: avaliation.grade_ids.join(',')
      } }
    end

    it 'saves the same avaliation when the description is within the limit' do
      entity.using_connection do
        description = 'a' * Avaliation::DESCRIPTION_MAX_LENGTH

        expect { submit_description(description) }.to change(Avaliation, :count).by(1)
        expect(response).to redirect_to(avaliations_path)
      end
    end

    it 'keeps the description out of the database and the length message out of the form' do
      entity.using_connection do
        expect { submit_description(over_limit_description) }.not_to change(Avaliation, :count)

        expect(response).to have_http_status(:ok)
        expect(assigns(:avaliation).errors.details[:description]).to eq([])
        expect(response.body).to include(over_limit_description)
        expect(response.body).not_to include('Use o campo Observações para textos longos')
      end
    end
  end

  # O re-render do erro de validacao precisa das listas de Disciplina e Serie da turma. Sem turma
  # na avaliacao, elas vem da turma corrente do professor, nao do formulario de multiplas turmas,
  # que so existe nas telas de lote.
  describe '#create without a classroom for a teacher' do
    before do
      entity.using_connection do
        allow(controller).to receive(:current_user).and_return(user)
        allow(user).to receive(:current_role_is_admin_or_employee?).and_return(false)
        allow(TeacherClassroomAndDisciplineFetcher).to receive(:fetch!).and_return(
          classrooms: Classroom.where(id: classroom.id),
          disciplines: Discipline.where(id: discipline.id),
          classroom_grades: ClassroomsGrade.where(classroom_id: classroom.id)
        )
      end
    end

    it 'renders the form with the classroom error instead of raising' do
      entity.using_connection do
        params = { locale: 'pt-BR', avaliation: {
          classroom_id: '', discipline_id: discipline.id, test_date: Time.zone.today,
          description: 'Avaliacao sem turma', grade_ids: classroom.grade_ids.join(',')
        } }

        expect { post :create, params: params }.not_to change(Avaliation, :count)

        expect(response).to render_template(:new)
        expect(assigns(:avaliation).errors[:classroom]).to be_present
      end
    end
  end

  # Numa área do conhecimento que agrupa descritores, o professor tem o perfil na agrupadora e só
  # lança na disciplina real da área: a agrupadora some do formulário e o filtro padrão, que
  # continua na agrupadora, lista a área inteira.
  describe 'when the teacher profile is on the grouper of a knowledge area that groups descriptors' do
    include_context 'teacher profile on a knowledge area grouper'

    let!(:grouper_avaliation) do
      create(:avaliation, discipline: grouper_discipline, classroom: grouped_classroom,
                          teacher_id: grouped_teacher.id)
    end

    let!(:real_avaliation) do
      create(:avaliation, discipline: real_discipline, classroom: grouped_classroom,
                          teacher_id: grouped_teacher.id)
    end

    before do
      allow(controller).to receive(:current_school_calendar).and_return(grouper_avaliation.school_calendar)
    end

    describe '#new' do
      it 'lists the real disciplines of the area and not the grouper' do
        get :new, params: { locale: 'pt-BR' }

        expect(assigns(:disciplines)).to include(real_discipline)
        expect(assigns(:disciplines)).not_to include(grouper_discipline)
      end

      it 'leaves the discipline of the new avaliation empty' do
        get :new, params: { locale: 'pt-BR' }

        expect(assigns(:avaliation).discipline_id).to be_nil
      end
    end

    describe '#index' do
      it 'lists the avaliations of the whole area with the grouper as the default filter' do
        get :index, params: { locale: 'pt-BR' }

        expect(assigns(:avaliations)).to include(grouper_avaliation, real_avaliation)
        expect(assigns(:filter).by_discipline_id).to eq(grouper_discipline.id)
      end

      it 'lists only the avaliations of the discipline chosen in the filter' do
        get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: real_discipline.id } }

        expect(assigns(:avaliations)).to contain_exactly(real_avaliation)
      end
    end

    # O administrador recebe o campo de disciplina travado no registro salvo, e o rotulo precisa ser
    # o nome da disciplina em que o lancamento foi gravado, nao o nome da area
    describe '#edit as an admin' do
      render_views

      # Os pacotes do webpack nao sao compilados no ambiente de teste: sem o stub a renderizacao
      # estoura e o tratamento generico de erro assume antes de o formulario chegar a resposta.
      before do
        allow(controller).to receive(:current_user).and_return(grouped_user)
        allow(grouped_user).to receive(:current_role_is_admin_or_employee?).and_return(true)
        allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
        allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
      end

      it 'labels the discipline field with the name of the discipline of the record' do
        get :edit, params: { locale: 'pt-BR', id: real_avaliation.id }

        input = Nokogiri::HTML(response.body).at_css('input[name="avaliation[discipline_id]"]')
        elements = JSON.parse(input['data-elements'])
                       .reject { |element| element['id'] == Select2Input::EMPTY_ELEMENT_ID }

        expect(input['value']).to eq(real_discipline.id.to_s)
        expect(elements.map { |element| element['text'] }).to eq([real_discipline.description])
      end
    end
  end

  # Salvar a edicao com a Serie vazia precisa devolver o formulario com a mensagem do campo, e nao
  # a pagina generica de erro. A Serie enviada vazia tambem nao pode apagar as series ja gravadas,
  # porque a atribuicao de grade_ids regrava avaliations_grades antes do save.
  describe '#update with blank grades' do
    render_views

    # Os pacotes do webpack nao sao compilados no ambiente de teste: sem o stub a renderizacao
    # estoura e o tratamento generico de erro assume antes de o formulario chegar a resposta.
    before do
      allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
      allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
    end

    def submit_blank_grades
      avaliation = create(:avaliation, :with_teacher_discipline_classroom)
      original_grade_ids = avaliation.grade_ids
      allow(controller).to receive(:resource).and_return(avaliation)

      patch :update, params: { locale: 'pt-BR', id: avaliation.id, avaliation: {
        description: 'Avaliacao editada', grade_ids: ''
      } }

      [avaliation, original_grade_ids]
    end

    it 'renders the edit form with the grades message instead of the error page' do
      entity.using_connection do
        submit_blank_grades

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:edit)
        expect(response.body).to include('Série não pode ficar em branco')
        expect(response.body).not_to include('Ops!')
        expect(response.body).to include('Avaliacao editada')
      end
    end

    it 'keeps the saved grades of the avaliation' do
      entity.using_connection do
        avaliation, original_grade_ids = submit_blank_grades

        expect(avaliation.reload.grade_ids).to match_array(original_grade_ids)
      end
    end

    it 'renders the form with the lists of a teacher instead of raising' do
      entity.using_connection do
        allow(user).to receive(:current_role_is_admin_or_employee?).and_return(false)
        allow(TeacherClassroomAndDisciplineFetcher).to receive(:fetch!).and_return(
          classrooms: Classroom.all, disciplines: Discipline.all, classroom_grades: ClassroomsGrade.all
        )

        avaliation, original_grade_ids = submit_blank_grades

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:edit)
        expect(TeacherClassroomAndDisciplineFetcher).to have_received(:fetch!)
        expect(avaliation.reload.grade_ids).to match_array(original_grade_ids)
      end
    end
  end

  # A falha do save reabre o formulario pela mesma lista da action edit: para administrador e
  # servidor, o select de Serie sai das series da propria avaliacao, e sem elas o campo volta sem
  # opcao nenhuma.
  describe '#update with a save refused by another validation' do
    render_views

    before do
      allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
      allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
    end

    it 'renders the form with the grades of the avaliation' do
      entity.using_connection do
        avaliation = create(:avaliation, :with_teacher_discipline_classroom)
        over_limit_description = 'a' * (Avaliation::DESCRIPTION_MAX_LENGTH + 1)
        allow(controller).to receive(:resource).and_return(avaliation)

        patch :update, params: { locale: 'pt-BR', id: avaliation.id, avaliation: {
          test_date: I18n.l(avaliation.test_date), description: over_limit_description,
          grade_ids: avaliation.grade_ids.join(',')
        } }

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:edit)
        expect(avaliation.reload.description).not_to eq(over_limit_description)
        expect(assigns(:grades)).to match_array(avaliation.grades)
      end
    end
  end
end
