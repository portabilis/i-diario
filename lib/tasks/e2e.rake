namespace :e2e do
  desc 'Cria o professor do E2E, com vínculo e lançamento de avaliação conceitual, na entidade de ENTITY_DOMAIN'
  task seed: :environment do
    classroom = E2eTeacherSeeder.new(ENV).seed

    puts "Professor do E2E semeado na turma #{classroom.description} (#{classroom.year})."
  end
end
