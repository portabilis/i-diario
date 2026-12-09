class StudentAverageCalculator
  class TestSettingMissingError < StandardError; end

  def initialize(student)
    @student = student
  end

  def calculate(classroom, discipline, step)
    student_notes_query = StudentNotesQuery.new(student, discipline, classroom, step.start_at, step.end_at)
    @daily_note_students = student_notes_query.daily_note_students + student_notes_query.transfer_notes +
      student_notes_query.previous_enrollments_daily_note_students
    test_setting = test_setting(classroom, step)

    @recovery_lowest_note_in_step = student_notes_query.recovery_lowest_note_in_step(step)
    @recovery_diary_records = student_notes_query.recovery_diary_records

    return if daily_note_students.blank? && recovery_diary_records.blank? && recovery_lowest_note_in_step.blank?

    # O tipo de cálculo da média, o peso e as casas decimais vêm da configuração de avaliação do ano
    if test_setting.blank?
      raise TestSettingMissingError,
            "turma #{classroom.id} sem configuração de avaliação na etapa #{step.to_number}"
    end

    result = calculate_average_by_settings(test_setting)

    return if result.blank?

    # A media entra em BigDecimal para que a soma e a media integral da avaliacao complementar nao acumulem
    # erro de ponto flutuante (8.1 + 0.2 = 8.299999999999999 em Float), e sai em Float porque o ScoreRounder
    # le a casa decimal por to_s.
    result = ComplementaryExamCalculator.new(
      [AffectedScoreTypes::STEP_AVERAGE, AffectedScoreTypes::BOTH],
      student.id,
      discipline.id,
      classroom.id,
      step
    ).calculate(BigDecimal(result.to_s))

    ScoreRounder.new(classroom, RoundedAvaliations::NUMERICAL_EXAM, step).round(result.to_f)
  end

  private

  attr_accessor :student, :daily_note_students, :recovery_diary_records, :recovery_lowest_note_in_step

  def weight_sum
    avaliations = []

    daily_note_students.each do |daily_note_student|
      next if avaliation_exempted?(daily_note_student.daily_note.avaliation)

      avaliations << { value: daily_note_student.daily_note.avaliation.weight, avaliation_id: daily_note_student.daily_note.avaliation.id }
    end

    recovery_diary_records.each do |recovery_diary_record|
      avaliation = recovery_avaliation(recovery_diary_record)

      next if avaliation.blank? || avaliation_exempted?(avaliation)

      avaliations << { value: avaliation.weight, avaliation_id: avaliation.id }
    end

    weights = extract_weight_avaliations(avaliations)

    weights.reduce(:+)
  end

  def score_sum
    avaliations = []
    @scores = []

    daily_note_students.each do |daily_note_student|
      next if avaliation_exempted?(daily_note_student.daily_note.avaliation)
      next if daily_note_student.note.blank? && daily_note_student.transfer_note.present?

      avaliations << { value: daily_note_student.recovered_note, avaliation_id: daily_note_student.daily_note.avaliation.id }
    end

    recovery_diary_records.each do |recovery_diary_record|
      avaliation = recovery_avaliation(recovery_diary_record)

      next if avaliation.blank? || avaliation_exempted?(avaliation)
      next unless (score = recovery_diary_record.students.find_by(student_id: student.id)&.score)

      avaliations << { value: score, avaliation_id: avaliation.id }
    end

    @scores = extract_note_avaliations(avaliations)
    # As notas chegam como Float (note.to_f) e como BigDecimal (colunas decimal da recuperacao). Somar em
    # BigDecimal pela representacao decimal de cada nota nao acumula erro de ponto flutuante, que o
    # truncamento do ScoreRounder transformaria em uma casa decimal a menos. O retorno fica em Float porque
    # o ScoreRounder le a casa decimal por to_s, e BigDecimal#to_s sai em notacao cientifica.
    @scores.compact.sum { |score| BigDecimal(score.to_s) }.to_f
  end

  def extract_weight_avaliations(avaliations)
    use_unique_avaliations(avaliations)
  end

  def extract_note_avaliations(avaliations)
    values = use_unique_avaliations(avaliations)

    if recovery_lowest_note_in_step.present?
      lowest_note = nil
      index_lowest_note = 0

      values.each_with_index do |value, index|
        lowest_note = value if lowest_note.nil?

        if value < lowest_note
          index_lowest_note = index
          lowest_note = value
        end
      end

      if recovery_lowest_note_in_step.score.present?
        if recovery_lowest_note_in_step.score > values[index_lowest_note]
          values[index_lowest_note] = recovery_lowest_note_in_step.score
        end
      end
    end

    values
  end

  def use_unique_avaliations(avaliations)
    values = []
    values << 0 if avaliations.blank?
    avaliations.uniq.group_by { |k, v| k[:avaliation_id] }.each do |avaliation|
      value = 0

      if avaliation.last.count > 1
        avaliation.last.each { |array| value = array[:value] if value < array[:value] }
      elsif avaliation.last.last[:value].present?
        value = avaliation.last.last[:value]
      end

      values << value
    end

    values
  end

  def calculate_average(sum, count)
    count == 0 ? 0 : decimal_division(sum, count)
  end

  # A soma ja sai exata de score_sum, mas dividir em Float devolve o residuo (9.6 / 3 = 3.1999999999999997) e o
  # truncamento do ScoreRounder corta a casa decimal que a configuracao mostra. O retorno em Float e o que o
  # ScoreRounder espera ler por to_s.
  def decimal_division(dividend, divisor)
    (BigDecimal(dividend.to_s) / BigDecimal(divisor.to_s)).to_f
  end

  def avaliation_exempted?(avaliation)
    StudentAvaliationExemptionQuery.new(student).is_exempted(avaliation)
  end

  # O vínculo entre a recuperação e a avaliação pode ser apagado depois de a recuperação entrar na
  # consulta que a carrega; sem ele a recuperação não tem peso nem nota a somar na média.
  def recovery_avaliation(recovery_diary_record)
    recovery_diary_record.avaliation_recovery_diary_record&.avaliation
  end

  def test_setting(classroom, step)
    TestSettingFetcher.current(classroom, step)
  end

  def calculate_average_by_settings(test_setting)
    return if score_sum.blank?

    if test_setting.sum_calculation_type?
      decimal_division(score_sum, test_setting.default_division_weight)
    elsif test_setting.arithmetic_and_sum_calculation_type?
      return if weight_sum.blank?

      calculate_average(score_sum, calculate_average(weight_sum, test_setting.maximum_score))
    else
      calculate_average(score_sum, @scores.size)
    end
  end
end
