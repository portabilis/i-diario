FactoryGirl.define do
  factory :avaliation_recovery_lowest_note do
    association :recovery_diary_record, factory: [
      :recovery_diary_record,
      :with_classroom_semester_steps,
      :with_teacher_discipline_classroom,
      :with_students
    ]

    step_number 1

    transient do
      step nil
    end

    after(:build) do |avaliation_recovery_lowest_note, evaluator|
      recovery_diary_record = avaliation_recovery_lowest_note.recovery_diary_record
      step = evaluator.step

      unless step
        classroom = recovery_diary_record.classroom
        steps_fetcher = StepsFetcher.new(classroom)
        step = steps_fetcher.steps.first
      end

      avaliation_recovery_lowest_note.step_id ||= step.id
      avaliation_recovery_lowest_note.step_number = step.step_number

      avaliation_recovery_lowest_note.recorded_at = step.start_at + 1.day
      recovery_diary_record.recorded_at = step.start_at + 1.day

      recovery_diary_record.avaliation_recovery_lowest_note = avaliation_recovery_lowest_note
    end
  end
end
