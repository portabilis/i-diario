# Impressão do plano de aula por disciplina: a identificação traz a disciplina, e a tabela do plano,
# a unidade temática quando há.
class DisciplineLessonPlanPdfData < LessonPlanPdfData
  def initialize(entity_configuration:, discipline_lesson_plan:, teacher:)
    super(entity_configuration: entity_configuration, lesson_plan: discipline_lesson_plan.lesson_plan,
          teacher: teacher)
    @discipline_lesson_plan = discipline_lesson_plan
  end

  private

  def title
    @title ||= Translator.t('navigation.discipline_lesson_plans')
  end

  def record_type
    'discipline'
  end

  def identification_blocks
    [
      [{ label: 'Unidade', value: @lesson_plan.unity.name, colspan: 6 }],
      [{ label: 'Disciplina', value: @discipline_lesson_plan.discipline.to_s, colspan: 4 },
       { label: 'Turma', value: @lesson_plan.classroom.description, colspan: 2 }],
      [{ label: 'Professor', value: @teacher.name, colspan: 2 },
       { label: 'Data inicial', value: date_text(@lesson_plan.start_at), colspan: 2 },
       { label: 'Data final', value: date_text(@lesson_plan.end_at), colspan: 2 }]
    ]
  end

  def plan_cell
    return if @discipline_lesson_plan.thematic_unit.blank?

    [Translator.t('activerecord.attributes.discipline_lesson_plan.thematic_unit'),
     @discipline_lesson_plan.thematic_unit]
  end
end
