class OldStepsConceptualValuesController < ApplicationController
  include ConceptualExamClassroomReach

  respond_to :json

  before_action :authorize_conceptual_values_reading

  def index
    classroom = Classroom.find(params[:classroom_id])
    student = Student.find(params[:student_id])
    step = StepsFetcher.new(classroom).step_by_id(params[:step_id])

    log_unreachable_step(classroom, student) if step.blank?

    render(json: OldStepsConceptualValuesFetcher.new(classroom, student, step).fetch)
  end

  private

  def authorize_conceptual_values_reading
    authorize(ConceptualExam)
    authorize_conceptual_exam_classroom(params[:classroom_id])
  end

  def log_unreachable_step(classroom, student)
    Rails.logger.warn(
      '[OldStepsConceptualValues] etapa fora do calendário da turma - ' \
      "entity: #{Entity.current&.name}, classroom_id: #{classroom.id}, " \
      "student_id: #{student.id}, step_id: #{params[:step_id]}"
    )
  end
end
