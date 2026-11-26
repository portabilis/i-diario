# frozen_string_literal: true

# Professor logado, com turma e disciplina no perfil atual, e o disparo de ProductAnalytics simulado:
# base dos exemplos que conferem o evento de uso emitido por cada ação.
RSpec.shared_context 'with a teacher tracked by product analytics' do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity, opened_year: true) }
  let(:current_teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:classroom) do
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
  end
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

  around do |example|
    entity.using_connection { example.run }
  end

  before do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_teacher).and_return(current_teacher)
    allow(controller).to receive(:current_teacher_id).and_return(current_teacher.id)
    allow(ProductAnalytics).to receive(:track)
    request.env['REQUEST_PATH'] = ''
  end

  # O disparo é simulado, então a lista fechada do evento não roda: a conferência das chaves aqui é o
  # que acusa propriedade que o serviço descartaria.
  def expect_tracked(event, properties)
    expect(properties.keys.map(&:to_s) - ProductAnalytics::EVENTS.fetch(event)).to be_empty
    expect(ProductAnalytics).to have_received(:track).with(event, hash_including(properties))
  end

  def expect_not_tracked(event)
    expect(ProductAnalytics).not_to have_received(:track).with(event, any_args)
  end
end
