module ConceptualExamsInBatchs
  class DestroyMultiple < Base
    attr_reader :params

    def initialize(params)
      @params = params
    end

    def call!
      @nothing_destroyed = true

      conceptual_exams = ConceptualExam.where(step_number: conceptual_exam_params[:step_number],
                                              classroom_id: conceptual_exam_params[:classroom_id])

      return true if conceptual_exams.empty?

      begin
        ActiveRecord::Base.transaction do
          conceptual_exams.each { |conceptual_exam| destroy_discipline_values(conceptual_exam) }
        end
      end

      true
    end

    def nothing_destroyed?
      @nothing_destroyed
    end

    private

    def destroy_discipline_values(conceptual_exam)
      conceptual_exam_value = conceptual_exam.conceptual_exam_values
                                             .find_by(discipline_id: conceptual_exam_params[:discipline_id])

      return if conceptual_exam_value.nil?

      conceptual_exam_value.destroy!
      @nothing_destroyed = false

      return if ConceptualExamValue.by_conceptual_exam_id(conceptual_exam.id).exists?

      conceptual_exam.destroy!
    end

    def conceptual_exam_params
      params.require(:conceptual_exam)
    end
  end
end
