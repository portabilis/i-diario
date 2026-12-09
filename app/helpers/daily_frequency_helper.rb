module DailyFrequencyHelper
  def params_for_print_month(daily_frequencies)
    daily_frequency = daily_frequencies[0]
    {
      unity_id: daily_frequency.unity_id,
      classroom_id: daily_frequency.classroom_id,
      discipline_id: daily_frequency.discipline_id,
      class_numbers: (1..@number_of_classes).to_a.join(','),
      start_at: l(daily_frequency.frequency_date.at_beginning_of_month),
      end_at: l(daily_frequency.frequency_date.end_of_month),
      school_calendar_year: daily_frequency.frequency_date.year,
      current_teacher_id: current_teacher.id,
      period: daily_frequency.period
    }
  end

  def params_for_print_step(daily_frequencies)
    daily_frequency = daily_frequencies[0]
    step = daily_frequency_step(daily_frequency)
    return if step.blank?

    print_step_params(daily_frequency, step)
  end

  private

  # A data da frequência pode estar fora de todas as etapas do calendário quando a etapa
  # foi redefinida depois do lançamento: sem etapa não há período para imprimir, e a view
  # mostra o motivo em vez de quebrar
  def daily_frequency_step(daily_frequency)
    StepsFetcher.new(daily_frequency.classroom).step_by_date(daily_frequency.frequency_date)
  end

  def print_step_params(daily_frequency, step)
    {
      unity_id: daily_frequency.unity_id,
      classroom_id: daily_frequency.classroom_id,
      discipline_id: daily_frequency.discipline_id,
      class_numbers: (1..@number_of_classes).to_a.join(','),
      start_at: l(step.start_at),
      end_at: l(step.end_at),
      school_calendar_year: daily_frequency.frequency_date.year,
      current_teacher_id: current_teacher.id,
      period: daily_frequency.period
    }
  end
end
