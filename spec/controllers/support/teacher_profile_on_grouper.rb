# Professor com o perfil na agrupadora de uma área do conhecimento que agrupa descritores, com
# vínculo na turma com a agrupadora e com uma disciplina real da área. A outra disciplina real da
# área não tem vínculo com o professor.
#
# Só os specs de controller desta pasta o usam, e cada um o requer: em spec/support ele entraria no
# carregamento de toda a suíte, inclusive para quem roda só um spec de model.
RSpec.shared_context 'teacher profile on a knowledge area grouper' do
  let(:grouped_knowledge_area) { create(:knowledge_area, group_descriptors: true) }
  let(:grouper_discipline) do
    create(
      :discipline,
      knowledge_area: grouped_knowledge_area,
      grouper: true,
      descriptor: false,
      api_code: "grouper:#{grouped_knowledge_area.id}"
    )
  end
  let(:real_discipline) { create(:discipline, knowledge_area: grouped_knowledge_area, descriptor: true) }
  let(:unlinked_real_discipline) { create(:discipline, knowledge_area: grouped_knowledge_area, descriptor: true) }
  let(:grouped_teacher) { create(:teacher) }
  let(:grouped_classroom) do
    create(:classroom, :score_type_numeric_and_concept_create_rule, :with_classroom_semester_steps)
  end
  let(:grouped_user) do
    create(
      :user,
      :with_user_role_teacher,
      admin: false,
      teacher: grouped_teacher,
      current_school_year: grouped_classroom.year,
      current_classroom_id: grouped_classroom.id,
      current_discipline_id: grouper_discipline.id
    )
  end

  around(:each) do |example|
    Entity.find_by(domain: 'test.host').using_connection { example.run }
  end

  before do
    create(:teacher_discipline_classroom,
           teacher: grouped_teacher, discipline: grouper_discipline, classroom: grouped_classroom)
    create(:teacher_discipline_classroom,
           teacher: grouped_teacher, discipline: real_discipline, classroom: grouped_classroom)

    sign_in(grouped_user)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_user_classroom).and_return(grouped_classroom)
    allow(controller).to receive(:current_user_discipline).and_return(grouper_discipline)
    allow(controller).to receive(:current_teacher).and_return(grouped_teacher)
    allow(controller).to receive(:current_teacher_id).and_return(grouped_teacher.id)
    allow(controller).to receive(:current_unity).and_return(grouped_classroom.unity)
    allow(controller).to receive(:current_school_year).and_return(grouped_classroom.year)
  end
end
