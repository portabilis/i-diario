module ExamPoster
  class DescriptiveExamPoster < Base
    private

    # O formato do payload é contrato: o Ieducar::SendPostWorker manda para a API v2 o payload
    # achatado, com `turma_id`, e o tipo de parecer sai dos campos (os anuais não têm etapa, e os
    # gerais não têm componente). `fetch` porque o hash de pareceres tem default_proc: ler uma chave
    # ausente criaria um hash vazio no lugar do nil.
    def generate_requests
      post_by_step.each do |classroom_id, classroom_descriptive_exam|
        classroom_descriptive_exam.each do |student_id, descriptive_exam|
          requests << {
            info: {
              classroom: classroom_id,
              student: student_id
            },
            request: {
              etapa: @post_data.step.to_number,
              turma_id: classroom_id,
              aluno_id: student_id,
              parecer: descriptive_exam.fetch('valor', nil)
            }
          }
        end
      end

      post_by_year.each do |classroom_id, classroom_descriptive_exam|
        classroom_descriptive_exam.each do |student_id, descriptive_exam|
          requests << {
            info: {
              classroom: classroom_id,
              student: student_id
            },
            request: {
              turma_id: classroom_id,
              aluno_id: student_id,
              parecer: descriptive_exam.fetch('valor', nil)
            }
          }
        end
      end

      post_by_year_and_discipline.each do |classroom_id, classroom_descriptive_exam|
        classroom_descriptive_exam.each do |student_id, student_descriptive_exam|
          student_descriptive_exam.each do |discipline_id, discipline_descriptive_exam|
            requests << {
              info: {
                classroom: classroom_id,
                student: student_id,
                discipline: discipline_id
              },
              request: {
                turma_id: classroom_id,
                aluno_id: student_id,
                componente_id: discipline_id,
                parecer: discipline_descriptive_exam.fetch('valor', nil)
              }
            }
          end
        end
      end

      post_by_step_and_discipline.each do |classroom_id, classroom_descriptive_exam|
        classroom_descriptive_exam.each do |student_id, student_descriptive_exam|
          student_descriptive_exam.each do |discipline_id, discipline_descriptive_exam|
            requests << {
              info: {
                classroom: classroom_id,
                student: student_id,
                discipline: discipline_id
              },
              request: {
                etapa: @post_data.step.to_number,
                turma_id: classroom_id,
                aluno_id: student_id,
                componente_id: discipline_id,
                parecer: discipline_descriptive_exam.fetch('valor', nil)
              }
            }
          end
        end
      end
    end

    def post_by_step
      descriptive_exams = Hash.new { |hash, key| hash[key] = Hash.new(&hash.default_proc) }

      teacher.classrooms.uniq.each do |classroom|
        next unless can_post?(classroom)

        exams = DescriptiveExamStudent.joins(:descriptive_exam)
                                      .joins(:student)
                                      .includes(:student, :descriptive_exam)
                                      .by_classroom_and_discipline(classroom, nil)
                                      .merge(
                                        DescriptiveExam.by_step_id(classroom, get_step(classroom).id)
                                      )
                                      .ordered

        exams.each do |exam|
          next if exam.student.nil?
          next unless not_posted?({ classroom: classroom, student: exam.student })[:descriptive_exam]
          next unless valid_opinion_type?(
            exam.student.uses_differentiated_exam_rule,
            OpinionTypes::BY_STEP, classroom
          )

          descriptive_exams[classroom.api_code][exam.student.api_code]['valor'] = exam.value
        end
      end

      descriptive_exams
    end

    def post_by_year
      descriptive_exams = Hash.new { |hash, key| hash[key] = Hash.new(&hash.default_proc) }

      classrooms.each do |classroom|
        next unless can_post?(classroom)

        exams = DescriptiveExamStudent.by_classroom_and_discipline(classroom, nil)
                                      .ordered

        exams.each do |exam|
          next if exam.student.nil?
          next unless not_posted?({ classroom: classroom, student: exam.student })[:descriptive_exam]
          next unless valid_opinion_type?(
            exam.student.uses_differentiated_exam_rule,
            OpinionTypes::BY_YEAR, classroom
          )

          descriptive_exams[classroom.api_code][exam.student.api_code]['valor'] = exam.value
        end
      end

      descriptive_exams
    end

    def post_by_year_and_discipline
      descriptive_exams = Hash.new { |hash, key| hash[key] = Hash.new(&hash.default_proc) }

      teacher.teacher_discipline_classrooms.each do |teacher_discipline_classroom|
        classroom = teacher_discipline_classroom.classroom
        discipline = teacher_discipline_classroom.discipline

        next unless can_post?(classroom)

        exempted_discipline_ids =
          ExemptedDisciplinesInStep.discipline_ids(classroom.id, get_step(classroom).to_number)

        next if exempted_discipline_ids.include?(discipline.id)

        exams = DescriptiveExamStudent.joins(:student).by_classroom_and_discipline(classroom, discipline).ordered
        exams.each do |exam|
          next if exam.student.nil?
          next unless not_posted?({ classroom: classroom, discipline: discipline, student: exam.student })[:descriptive_exam]
          next unless valid_opinion_type?(
            exam.student.try(:uses_differentiated_exam_rule),
            OpinionTypes::BY_YEAR_AND_DISCIPLINE,
            classroom
          )
          next warn_grouper_opinion_not_posted(classroom, discipline) if discipline.grouper?

          descriptive_exams[classroom.api_code][exam.student.api_code][discipline.api_code]['valor'] = exam.value
        end
      end

      descriptive_exams
    end

    def post_by_step_and_discipline
      descriptive_exams = Hash.new { |hash, key| hash[key] = Hash.new(&hash.default_proc) }

      teacher.teacher_discipline_classrooms.each do |teacher_discipline_classroom|
        classroom = teacher_discipline_classroom.classroom
        discipline = teacher_discipline_classroom.discipline

        next unless can_post?(classroom)

        exempted_discipline_ids =
          ExemptedDisciplinesInStep.discipline_ids(classroom.id, get_step(classroom).to_number)

        next if exempted_discipline_ids.include?(discipline.id)

        exams = DescriptiveExamStudent.joins(:descriptive_exam)
                                      .includes(:student, :descriptive_exam)
                                      .merge(
                                        DescriptiveExam.by_classroom_id(classroom.id)
                                                       .by_discipline_id(discipline.id)
                                                       .by_step_id(classroom, get_step(classroom).id)
                                      )
                                      .ordered

        exams.each do |exam|
          next if exam.student.nil?
          next unless not_posted?({ classroom: classroom, discipline: discipline, student: exam.student })[:descriptive_exam]
          next unless valid_opinion_type?(
            exam.student.try(:uses_differentiated_exam_rule),
            OpinionTypes::BY_STEP_AND_DISCIPLINE,
            classroom
          )
          next warn_grouper_opinion_not_posted(classroom, discipline) if discipline.grouper?

          descriptive_exams[classroom.api_code][exam.student.api_code][discipline.api_code]['valor'] = exam.value
        end
      end

      descriptive_exams
    end

    # O agrupador da área do conhecimento só existe no i-Diário (api_code "grouper:<id>"). Os
    # endpoints de parecer por componente do i-Educar exigem um componente real e não recebem a área,
    # então o parecer lançado no agrupador não tem para onde ir.
    def warn_grouper_opinion_not_posted(classroom, discipline)
      message = "Não foi possível enviar os pareceres descritivos da turma #{classroom.description} na " \
                "disciplina #{discipline.description} pois ela agrupa a área do conhecimento e não " \
                'existe no i-Educar.'

      @warning_messages << message unless @warning_messages.include?(message)
    end

    # Em turmas multisseriadas cada série tem seu próprio exam_rule (um por
    # classrooms_grade), e podem ter opinion_types diferentes (ex.: 1º ano usa
    # parecer descritivo e 2º ano não). Validar usando apenas classrooms_grades.first
    # (via first_exam_rule) era frágil: a ordem do .first depende de qual série foi
    # vinculada primeiro, então o envio podia cair na regra da série errada.
    def valid_opinion_type?(differentiated, opinion_type, classroom)
      exam_rules_for(classroom).any? do |exam_rule|
        exam_rule = (exam_rule.differentiated_exam_rule || exam_rule) if differentiated
        exam_rule.opinion_type == opinion_type
      end
    end

    def exam_rules_for(classroom)
      @exam_rules_for ||= {}
      @exam_rules_for[classroom.id] ||=
        classroom.classrooms_grades.includes(exam_rule: :differentiated_exam_rule).map(&:exam_rule).compact
    end
  end
end
