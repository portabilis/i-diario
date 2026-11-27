require 'rails_helper'

RSpec.describe LessonsBoardsController, type: :controller do
  let(:user) do
    create(
      :user,
      :with_user_role_administrator,
      admin: true,
      teacher_id: current_teacher.id,
      current_unity_id: unity.id,
      current_school_year: classroom.year,
      current_classroom_id: classroom.id,
      current_discipline_id: discipline.id
    )
  end

  # com ano no perfil para o exemplo de acesso chegar na listagem, e não parar no before_action
  let(:other_user) do
    create(:user, current_school_year: classroom.year)
  end

  let(:user_role) { user.user_roles.first }
  let(:unity) { create(:unity) }
  let(:current_teacher) { create(:teacher) }
  let(:other_teacher) { create(:teacher) }
  let(:classroom) { create(:classroom, :with_classroom_trimester_steps) }
  let(:discipline) { create(:discipline) }
  let!(:classroom_grade) { create(:classrooms_grade, classroom: classroom) }
  let!(:classroom_grade_2) { create(:classrooms_grade, classroom: classroom) }
  let!(:lessons_board_1) { create(:lessons_board, classrooms_grade: classroom_grade) }
  let!(:lessons_board_2) { create(:lessons_board, classrooms_grade: classroom_grade_2) }

  around(:each) do |example|
    Entity.find_by_domain("test.host").using_connection do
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
    allow(controller).to receive(:current_unity).and_return(unity)
    request.env['REQUEST_PATH'] = ''
  end

  describe '#index' do
    let(:previous_year_classroom) { create(:classroom, unity: classroom.unity, year: classroom.year - 1) }
    let!(:lessons_board_previous_year) do
      create(:lessons_board, classrooms_grade: create(:classrooms_grade, classroom: previous_year_classroom))
    end

    context 'when user have access' do
      it 'list all lessons board' do
        get :index, params: { locale: 'pt-BR', search: { by_year: '' } }

        expect(assigns(:lessons_boards).size).to eq(3)
      end
    end

    context 'when user dont have access' do
      it 'dont list any lessons board' do
        sign_in(other_user)

        get :index, params: { locale: 'pt-BR' }

        expect(assigns(:lessons_boards)).to be_empty
      end
    end

    context 'when the profile has no school year' do
      # usuário próprio: alterar o usuário compartilhado dos demais exemplos deixaria o estado
      # dependente da ordem de execução
      let(:user_without_school_year) { create(:user, :with_user_role_administrator, admin: true) }

      it 'redirects instead of listing' do
        sign_in(user_without_school_year)

        get :index, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_year'))
      end
    end

    context 'when there is no search param' do
      it 'filters by the school year selected on the user profile' do
        get :index, params: { locale: 'pt-BR' }

        expect(assigns(:filtering_params)[:by_year]).to eq(classroom.year.to_s)
        expect(assigns(:lessons_boards)).to match_array([lessons_board_1, lessons_board_2])
      end

      it 'falls back to the profile year when the search param is malformed' do
        get :index, params: { locale: 'pt-BR', search: 'invalid' }

        expect(assigns(:filtering_params)[:by_year]).to eq(classroom.year.to_s)
      end
    end

    context 'when the year filter is cleared' do
      it 'lists lessons boards of every year' do
        get :index, params: { locale: 'pt-BR', search: { by_year: '' } }

        expect(assigns(:lessons_boards)).to match_array(
          [lessons_board_1, lessons_board_2, lessons_board_previous_year]
        )
      end

      it 'includes the year on the classroom options' do
        get :index, params: { locale: 'pt-BR', search: { by_year: '' } }

        expect(assigns(:classrooms_options).map(&:name)).to include(
          "#{classroom.description} - #{classroom.year}"
        )
      end
    end

    context 'when the year filter is not a valid year' do
      it 'keeps an incomplete year on the field and lists nothing' do
        get :index, params: { locale: 'pt-BR', search: { by_year: '20' } }

        expect(assigns(:filtering_params)[:by_year]).to eq('20')
        expect(assigns(:lessons_boards).to_a).to eq([])
      end

      it 'lists nothing without raising when the year is not a number' do
        get :index, params: { locale: 'pt-BR', search: { by_year: 'abc' } }

        expect(assigns(:filtering_params)[:by_year]).to eq('abc')
        expect(assigns(:lessons_boards).to_a).to eq([])
      end
    end

    context 'when a filter is not valid anymore' do
      it 'treats the empty value of select2 as no filter' do
        get :index, params: { locale: 'pt-BR', search: { by_unity: 'empty' } }

        expect(assigns(:filtering_params)[:by_unity]).to eq('')
      end

      it 'keeps the selected unity when it has no lessons board on the filtered year' do
        get :index, params: {
          locale: 'pt-BR', search: { by_year: '1999', by_unity: classroom.unity.id.to_s }
        }

        expect(assigns(:filtering_params)[:by_unity]).to eq(classroom.unity.id.to_s)
        expect(assigns(:unities_options).map(&:id)).to include(classroom.unity_id)
        expect(assigns(:lessons_boards).to_a).to eq([])
      end

      # sem `by_year` no formulário o filtro de ano fica vazio, então lista todos os anos
      it 'discards a unity the user has no access to' do
        get :index, params: { locale: 'pt-BR', search: { by_unity: unity.id.to_s } }

        expect(assigns(:filtering_params)[:by_unity]).to eq('')
        expect(assigns(:lessons_boards)).to match_array(
          [lessons_board_1, lessons_board_2, lessons_board_previous_year]
        )
      end

      # `permit` recusa o array e a chave some, então o filtro fica vazio em vez de chegar cru
      it 'ignores a filter sent as a list' do
        get :index, params: { locale: 'pt-BR', search: { by_unity: [unity.id.to_s] } }

        expect(assigns(:filtering_params)[:by_unity]).to eq('')
        expect(response).to have_http_status(:ok)
      end

      it 'discards a grade without lessons boards' do
        grade_without_lessons_board = create(:grade)

        get :index, params: { locale: 'pt-BR', search: { by_grade: grade_without_lessons_board.id.to_s } }

        expect(assigns(:filtering_params)[:by_grade]).to eq('')
      end

      it 'discards a classroom without lessons boards' do
        classroom_without_lessons_board = create(:classroom, unity: classroom.unity, year: classroom.year)

        get :index, params: {
          locale: 'pt-BR', search: { by_classroom: classroom_without_lessons_board.id.to_s }
        }

        expect(assigns(:filtering_params)[:by_classroom]).to eq('')
      end
    end

    context 'when a filter is valid' do
      let(:grade) { classroom_grade.grade }

      it 'keeps the selected unity and narrows the listing' do
        get :index, params: {
          locale: 'pt-BR', search: { by_year: classroom.year.to_s, by_unity: classroom.unity_id.to_s }
        }

        expect(assigns(:filtering_params)[:by_unity]).to eq(classroom.unity_id.to_s)
        expect(assigns(:lessons_boards)).to match_array([lessons_board_1, lessons_board_2])
      end

      it 'keeps the selected grade and narrows the listing' do
        get :index, params: {
          locale: 'pt-BR', search: { by_year: classroom.year.to_s, by_grade: grade.id.to_s }
        }

        expect(assigns(:filtering_params)[:by_grade]).to eq(grade.id.to_s)
        expect(assigns(:lessons_boards)).to match_array([lessons_board_1])
      end

      it 'keeps the selected classroom and narrows the listing' do
        get :index, params: {
          locale: 'pt-BR', search: { by_year: classroom.year.to_s, by_classroom: classroom.id.to_s }
        }

        expect(assigns(:filtering_params)[:by_classroom]).to eq(classroom.id.to_s)
        expect(assigns(:lessons_boards)).to match_array([lessons_board_1, lessons_board_2])
      end

      it 'narrows the listing to nothing when the classroom has no lessons board on the year' do
        get :index, params: {
          locale: 'pt-BR',
          search: { by_year: previous_year_classroom.year.to_s, by_classroom: previous_year_classroom.id.to_s }
        }

        expect(assigns(:lessons_boards)).to match_array([lessons_board_previous_year])
      end
    end

    context 'ordering' do
      let(:first_classroom) { create(:classroom, unity: classroom.unity, year: classroom.year, description: 'AAA') }
      let(:last_classroom) { create(:classroom, unity: classroom.unity, year: classroom.year, description: 'ZZZ') }
      let!(:first_lessons_board) do
        create(:lessons_board, classrooms_grade: create(:classrooms_grade, classroom: first_classroom))
      end
      let!(:last_lessons_board) do
        create(:lessons_board, classrooms_grade: create(:classrooms_grade, classroom: last_classroom))
      end

      it 'orders by the classroom description' do
        get :index, params: { locale: 'pt-BR', search: { by_year: classroom.year.to_s } }

        expect(assigns(:lessons_boards).to_a.first).to eq(first_lessons_board)
        expect(assigns(:lessons_boards).to_a.last).to eq(last_lessons_board)
      end

      # Descrições repetem entre escolas e anos: sem desempate a mesma linha pode cair em duas
      # páginas e outra em nenhuma.
      it 'falls back to the record identifier when descriptions tie' do
        tied = create(:lessons_board, classrooms_grade: create(:classrooms_grade, classroom: first_classroom))

        get :index, params: { locale: 'pt-BR', search: { by_year: classroom.year.to_s } }

        listed = assigns(:lessons_boards).to_a
        expect(listed.index(first_lessons_board)).to be < listed.index(tied)
      end
    end

    context 'pagination' do
      # `apply_scopes` aplica o LIMIT/OFFSET antes de `filter_from_params` acrescentar os WHERE,
      # então o total precisa refletir o conjunto filtrado, não o pré-filtro.
      # Um quadro por turma/série e turno: o volume da paginação vem de séries distintas da
      # mesma turma, não de repetir a mesma chave.
      let!(:extra_lessons_boards) do
        Array.new(12) do
          create(:lessons_board, classrooms_grade: create(:classrooms_grade, classroom: classroom))
        end
      end

      it 'returns the first page with the default page size' do
        get :index, params: { locale: 'pt-BR', search: { by_year: classroom.year.to_s } }

        expect(assigns(:lessons_boards).size).to eq(10)
      end

      it 'returns the remaining records on the second page' do
        get :index, params: { locale: 'pt-BR', page: 2, search: { by_year: classroom.year.to_s } }

        expect(assigns(:lessons_boards).size).to eq(4)
      end

      it 'counts only the filtered records' do
        get :index, params: { locale: 'pt-BR', search: { by_year: classroom.year.to_s } }

        expect(assigns(:lessons_boards).total_count).to eq(14)
      end

      it 'counts every year when the year filter is cleared' do
        get :index, params: { locale: 'pt-BR', search: { by_year: '' } }

        expect(assigns(:lessons_boards).total_count).to eq(15)
      end
    end

    context 'when rendering the views' do
      render_views

      # O layout referencia os pacotes do webpack, que não são compilados no ambiente de teste.
      # Sem isso a renderização estoura, o tratamento genérico de erro assume e a requisição
      # redireciona antes de a listagem chegar à resposta.
      before do
        allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
        allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
      end

      it 'renders the listing' do
        get :index, params: { locale: 'pt-BR' }

        expect(response.body).to include(classroom.description)
      end

      it 'rebuilds every filter on the remote response' do
        get :index, params: { locale: 'pt-BR', search: { by_year: classroom.year.to_s } }, xhr: true, format: :js

        expect(response.body.scan('lessonsBoardsIndex.refreshFilter').size).to eq(3)
      end

      it 'rebuilds the filters when the year is blank' do
        get :index, params: { locale: 'pt-BR', search: { by_year: '' } }, xhr: true, format: :js

        expect(response.body.scan('lessonsBoardsIndex.refreshFilter').size).to eq(3)
        expect(response.body).to include("#{classroom.description} - #{classroom.year}")
      end

      # Reemitir as opções num clique de paginação trafegaria listas que podem ter milhares de turmas
      it 'does not rebuild the filters when only the page changed' do
        get :index, params: { locale: 'pt-BR', page: 2, search: { by_year: '' } }, xhr: true, format: :js

        expect(response.body).to_not include('lessonsBoardsIndex.refreshFilter')
        expect(response.body).to include('pagination-tfoot')
      end

      # O preload é a linha mais frágil do index: sem ele cada linha da tabela dispara consultas.
      # A medição usa a resposta remota porque ela renderiza só as linhas e a paginação — o render
      # completo carrega layout, menu e notificações, cujo custo varia e mascararia a diferença.
      it 'does not run more queries when the page has more records' do
        remote_index = lambda do
          get :index, params: { locale: 'pt-BR', search: { by_year: '' } }, xhr: true, format: :js
        end

        remote_index.call # aquece o carregamento de colunas, que só acontece na primeira consulta
        queries_with_three_records = count_queries(&remote_index)

        7.times { create(:lessons_board, classrooms_grade: create(:classrooms_grade, classroom: classroom)) }

        # Sem o preload cada linha renderizada dispara consultas próprias (turma, escola e série),
        # então as 7 linhas adicionadas custariam dezenas de consultas extras. Com ele o custo é
        # fixo; a folga de 1 absorve variação do grafo de fixtures sem cegar a asserção.
        expect(count_queries(&remote_index)).to be <= queries_with_three_records + 1
      end
    end
  end

  describe '#create' do
    context 'with success' do
      it 'valid params' do
        free_classroom_grade = create(:classrooms_grade, classroom: classroom)
        params = json_file_fixture('/spec/fixtures/files/full_lessons_board.json')
                   .merge('classrooms_grade_id' => free_classroom_grade.id.to_s)

        expect{(
          post :create, params: {  locale: 'pt-BR', lessons_board: params }
        )}.to change{ LessonsBoard.count }.to(3)
      end
    end

    context 'without success' do
      it 'invalid params' do
        params = json_file_fixture('/spec/fixtures/files/without_classrooms_grade_lessons_board.json')

        expect {(
          post :create, params: {  locale: 'pt-BR', lessons_board: params }
        )}.to_not change(LessonsBoard, :count)
      end

      # A regra em si é do model (spec/models/lessons_board_spec.rb); aqui prova-se para onde a
      # action leva o usuário quando o quadro é recusado por já existir.
      it 'sends the duplicate to the listing with an alert' do
        params = json_file_fixture('/spec/fixtures/files/full_lessons_board.json')
                   .merge('classrooms_grade_id' => classroom_grade.id.to_s)
        allow_any_instance_of(LessonsBoard).to receive(:save).and_return(false)
        allow_any_instance_of(LessonsBoard).to receive(:duplicated?).and_return(true)

        expect {(
          post :create, params: { locale: 'pt-BR', lessons_board: params }
        )}.to_not change(LessonsBoard, :count)

        expect(response).to redirect_to(lessons_boards_path)
        expect(flash[:alert]).to eq(I18n.t('lessons_boards.form.already_exists'))
      end
    end

    context 'when the database rejects a simultaneous submit' do
      let(:params) do
        json_file_fixture('/spec/fixtures/files/full_lessons_board.json')
          .merge('classrooms_grade_id' => create(:classrooms_grade, classroom: classroom).id.to_s)
      end

      # Envios simultâneos passam os dois pela validação antes de qualquer um gravar, e é o índice
      # único que recusa o segundo INSERT.
      def raise_unique_violation(constraint)
        allow_any_instance_of(LessonsBoard).to receive(:save).and_raise(
          ActiveRecord::RecordNotUnique.new(
            "PG::UniqueViolation: duplicate key value violates unique constraint \"#{constraint}\""
          )
        )
      end

      it 'redirects with an alert when the unique index rejects the insert' do
        raise_unique_violation(LessonsBoardsController::UNIQUE_INDEX_NAME)

        expect {(
          post :create, params: { locale: 'pt-BR', lessons_board: params }
        )}.to_not change(LessonsBoard, :count)

        expect(response).to redirect_to(lessons_boards_path)
        expect(flash[:alert]).to eq(I18n.t('lessons_boards.form.already_exists'))
      end

      it 'reraises a violation of another constraint' do
        error = ActiveRecord::RecordNotUnique.new(
          'PG::UniqueViolation: duplicate key value violates unique constraint "index_on_another_table"'
        )

        expect {
          controller.send(:handle_duplicated_lessons_board, error)
        }.to raise_error(ActiveRecord::RecordNotUnique)
      end

      it 'redirects with an alert when the update hits the unique index' do
        raise_unique_violation(LessonsBoardsController::UNIQUE_INDEX_NAME)

        put :update, params: { locale: 'pt-BR', id: lessons_board_1.id, lessons_board: params }

        expect(response).to redirect_to(lessons_boards_path)
        expect(flash[:alert]).to eq(I18n.t('lessons_boards.form.already_exists'))
      end
    end

    context 'unique index' do
      it 'is the one the controller matches by name' do
        index_names = ActiveRecord::Base.connection.indexes(:lessons_boards).map(&:name)

        expect(index_names).to include(LessonsBoardsController::UNIQUE_INDEX_NAME)
      end
    end
  end

  describe '#update' do
    context 'with success' do
      it 'when teacher allocation is changed with success' do
        params = json_file_fixture('/spec/fixtures/files/full_lessons_board.json')

        post :create, params: {  locale: 'pt-BR', lessons_board: params }

        last_lessons_board = LessonsBoard.last
        first_lesson = last_lessons_board.lessons_board_lessons.first
        first_allocation = last_lessons_board.lessons_board_lessons.first.lessons_board_lesson_weekdays.first
        update_lessons_board = {
          id: last_lessons_board.id,
          "lessons_board_lessons_attributes": {
            "0": {
              "id": first_lesson.id,
              "lesson_number": "1",
              "_destroy": "false",
              "lessons_board_lesson_weekdays_attributes": {
                "0": {
                  "id": first_allocation.id,
                  "weekday": "monday",
                  "teacher_discipline_classroom_id": "94000"
                }
              }
            }
          }
        }

        expect {(
          patch :update, params: { locale: 'pt-BR', id: last_lessons_board.id, lessons_board: update_lessons_board }
        )}.to change { first_allocation.reload.teacher_discipline_classroom_id }.from(84167).to(94000)
      end
    end
  end

  describe '#destroy' do
    context 'with success' do
      it 'when delete one lessons board' do
        expect{(
          delete :destroy, params: { locale: 'pt-BR', id: lessons_board_1.id }
        )}.to change{ LessonsBoard.count }.to(1)
      end
    end
  end

  describe '#generate_lesson_board_pdf' do
    before do
      allow(ReportGenerator).to receive(:call).and_return(double(body: '%PDF-fake'))
    end

    # O PDF sai do motor PlutoBook com o layout de paged media compartilhado.
    # Cabeçalho, rodapé e numeração vivem no CSS do report_pluto, então trocar
    # layout ou driver aqui muda o documento entregue ao usuário.
    it 'renders through the pluto engine with the report_pluto layout' do
      expect(controller).to receive(:render_to_string).with(
        action: :generate_lesson_board_pdf, layout: 'report_pluto', formats: [:html]
      ).and_return('<html></html>')

      get :generate_lesson_board_pdf, params: { locale: 'pt-BR', id: lessons_board_1.id }

      expect(ReportGenerator).to have_received(:call).with('<html></html>', driver: :pluto)
    end

    it 'sends the generated pdf inline' do
      get :generate_lesson_board_pdf, params: { locale: 'pt-BR', id: lessons_board_1.id }

      expect(response.body).to eq('%PDF-fake')
      expect(response.header['Content-Type']).to include('application/pdf')
    end

    it 'tracks the generated pdf as an emitted report' do
      allow(ProductAnalytics).to receive(:track)

      get :generate_lesson_board_pdf, params: { locale: 'pt-BR', id: lessons_board_1.id }

      expect(ProductAnalytics).to have_received(:track).with(
        'relatorio_emitido', relatorio: 'quadro-de-aulas', tela: 'lessons_boards'
      )
    end
  end
end
