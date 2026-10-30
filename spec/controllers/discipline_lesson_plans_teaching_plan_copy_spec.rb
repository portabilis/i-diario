require 'rails_helper'

RSpec.describe DisciplineLessonPlansController, type: :controller do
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
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity, opened_year: true) }
  let(:current_teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:classroom) {
    create(
      :classroom,
      :with_teacher_discipline_classroom,
      :with_classroom_trimester_steps,
      :score_type_numeric,
      unity: unity,
      teacher: current_teacher,
      discipline: discipline,
      school_calendar: school_calendar
    )
  }

  let(:copy_params) { { locale: 'pt-BR', start_date: '01/03/2026', end_date: '31/03/2026' } }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_teacher).and_return(current_teacher)
    allow(controller).to receive(:current_teacher_id).and_return(current_teacher.id)
    request.env['REQUEST_PATH'] = ''
  end

  shared_examples 'teaching plan copy without a valid classroom or discipline' do |action, fetcher|
    context 'without classroom_id' do
      it 'refuses the copy with a message' do
        expect(fetcher).not_to receive(:new)

        get action, params: copy_params.merge(discipline_id: discipline.id), format: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(JSON.parse(response.body)['error']).to eq(
          I18n.t('discipline_lesson_plans.teaching_plan_copy.require_classroom_and_discipline')
        )
      end
    end

    context 'with a blank classroom_id' do
      it 'refuses the copy with a message' do
        expect(fetcher).not_to receive(:new)

        get action, params: copy_params.merge(classroom_id: '', discipline_id: discipline.id), format: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(JSON.parse(response.body)['error']).to eq(
          I18n.t('discipline_lesson_plans.teaching_plan_copy.require_classroom_and_discipline')
        )
      end
    end

    context 'with a nonexistent classroom_id' do
      it 'refuses the copy with a message' do
        expect(fetcher).not_to receive(:new)

        get action, params: copy_params.merge(
          classroom_id: Classroom.maximum(:id).to_i + 1,
          discipline_id: discipline.id
        ), format: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(JSON.parse(response.body)['error']).to eq(
          I18n.t('discipline_lesson_plans.teaching_plan_copy.require_classroom_and_discipline')
        )
      end
    end

    context 'with a blank discipline_id' do
      it 'refuses the copy with a message' do
        expect(fetcher).not_to receive(:new)

        get action, params: copy_params.merge(classroom_id: classroom.id, discipline_id: ''), format: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(JSON.parse(response.body)['error']).to eq(
          I18n.t('discipline_lesson_plans.teaching_plan_copy.require_classroom_and_discipline')
        )
      end
    end

    context 'with an existing classroom and a discipline' do
      it 'answers with the fetched list' do
        expect(fetcher).to receive(:new)
          .with(current_teacher, classroom, discipline.id.to_s, '01/03/2026', '31/03/2026')
          .and_return(instance_double(fetcher, fetch: []))

        get action, params: copy_params.merge(classroom_id: classroom.id, discipline_id: discipline.id),
                    format: :json

        expect(response).to have_http_status(:ok)
      end
    end
  end

  describe 'GET #teaching_plan_contents' do
    include_examples 'teaching plan copy without a valid classroom or discipline',
                     :teaching_plan_contents,
                     DisciplineTeachingPlanContentsFetcher
  end

  describe 'GET #teaching_plan_objectives' do
    include_examples 'teaching plan copy without a valid classroom or discipline',
                     :teaching_plan_objectives,
                     DisciplineTeachingPlanObjectivesFetcher
  end
end
