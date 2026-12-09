FactoryGirl.define do
  factory :iep_planned_skill do
    association :iep_curricular_planning, factory: :iep_curricular_planning
    sequence(:description) { |n| "Habilidade planejada #{n}" }
    sequence(:position) { |n| n }
  end
end
