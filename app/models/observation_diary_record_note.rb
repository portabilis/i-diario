class ObservationDiaryRecordNote < ApplicationRecord
  include Discardable
  include Audit

  acts_as_copy_target
  audited associated_with: [:observation_diary_record],
          except: [:observation_diary_record_id]
  has_associated_audits

  belongs_to :observation_diary_record, inverse_of: :notes
  has_many :note_students,
           class_name: 'ObservationDiaryRecordNoteStudent',
           dependent: :destroy,
           inverse_of: :observation_diary_record_note
  has_many :students, through: :note_students

  before_destroy :destroy_discarded_note_students
  before_validation :remove_null_bytes_from_description

  default_scope -> { kept }

  scope :by_student_id, -> student_id { joins(:students).where(students: { id: student_id }) }

  validates :observation_diary_record, presence: true
  validates :description, presence: true

  def student_ids
    students.collect(&:id).join(',')
  end

  private

  # O PostgreSQL não grava o caractere nulo em coluna de texto e o adaptador recusa o valor antes
  # de enviar a consulta; ele chega invisível em texto colado de outra origem e não tem significado
  # no conteúdo, então removê-lo preserva o que o professor digitou
  def remove_null_bytes_from_description
    self.description = description.delete("\u0000") if description
  end

  # O default_scope esconde as linhas descartadas e o dependent: :destroy de note_students não as
  # alcança; sem apagá-las a chave estrangeira recusa a exclusão da observação
  def destroy_discarded_note_students
    note_students.with_discarded.discarded.destroy_all
  end
end
