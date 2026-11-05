class DailyNotePolicy < ApplicationPolicy
  # A busca de notas lançadas atende as telas de recuperação, que conferem se a turma tem nota
  # na etapa antes de listar os alunos: quem vê uma delas lê a busca sem a feature do diário
  SEARCH_FEATURES = %w[
    daily_notes
    school_term_recovery_diary_records
    avaliation_recovery_lowest_notes
  ].freeze

  def search?
    SEARCH_FEATURES.any? { |feature| user.can_show?(feature) }
  end
end
