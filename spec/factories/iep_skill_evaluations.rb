FactoryGirl.define do
  factory :iep_skill_evaluation do
    association :iep_periodic_evaluation, factory: :iep_periodic_evaluation
    sequence(:description) { |n| "Habilidade avaliada #{n}" }
    sequence(:position) { |n| n }
    status IepSkillStatuses::ACQUIRED
  end
end
