require 'rails_helper'

# A linha da listagem leva a data do lançamento no link de Editar/Excluir. Os conceitos de cada
# disciplina são valores do mesmo lançamento por aluno, turma e etapa, então a turma pode ter
# lançamento na etapa sem nenhum valor na disciplina que o professor leciona.
RSpec.describe 'conceptual_exams_in_batchs/_resources', type: :view do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:classroom) { create(:classroom, :with_classroom_trimester_steps) }
  let(:student) { create(:student) }
  let(:teacher) { create(:teacher) }
  let(:current_discipline) { create(:discipline) }
  let(:other_discipline) { create(:discipline) }
  let(:conceptual_exam) { create_conceptual_exam(discipline_with_value) }
  let(:discipline_with_value) { other_discipline }

  around(:each) { |example| entity.using_connection { example.run } }

  before do
    create(:teacher_discipline_classroom, classroom: classroom, teacher: teacher, discipline: current_discipline)
    create(:teacher_discipline_classroom, classroom: classroom, teacher: teacher, discipline: other_discipline)

    allow(view).to receive(:current_teacher_id).and_return(teacher.id)
    allow(view).to receive(:current_user_discipline).and_return(current_discipline)
    allow(view).to receive(:current_user).and_return(double(can_change?: true))

    assign(:conceptual_exams, [conceptual_exam])
    assign(:status, { conceptual_exam.step_number => ConceptualExamStatus::INCOMPLETE })
  end

  def create_conceptual_exam(discipline)
    exam = build(:conceptual_exam, :with_student_enrollment_classroom, classroom: classroom, student: student,
                                                                       teacher_id: teacher.id)
    exam.conceptual_exam_values.build(discipline: discipline, value: 8)
    exam.save!
    exam
  end

  def recorded_at_in_edit_link
    href = Nokogiri::HTML(rendered).at_css('a.btn-success')['href']

    Rack::Utils.parse_nested_query(URI.parse(href).query)['conceptual_exam']['recorded_at']
  end

  context 'when no record in the step has the current discipline' do
    it 'renders the row' do
      expect { render partial: 'conceptual_exams_in_batchs/resources' }.not_to raise_error
    end

    it 'links with the recorded_at of a record of the classroom in the step' do
      render partial: 'conceptual_exams_in_batchs/resources'

      expect(recorded_at_in_edit_link).to eq(conceptual_exam.recorded_at.to_s)
    end
  end

  context 'when a record in the step has the current discipline' do
    let(:discipline_with_value) { current_discipline }

    it 'links with the recorded_at of the record of the current discipline' do
      render partial: 'conceptual_exams_in_batchs/resources'

      expect(recorded_at_in_edit_link).to eq(conceptual_exam.recorded_at.to_s)
    end
  end
end
