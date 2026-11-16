class Discipline < ApplicationRecord
  acts_as_copy_target

  LABEL_COLORS = YAML.safe_load(
    File.open(Rails.root.join('config', 'label_colors.yml'))
  ).with_indifferent_access[:label_colors].freeze

  audited

  belongs_to :knowledge_area
  has_many :teacher_discipline_classrooms, dependent: :destroy
  has_and_belongs_to_many :absence_justifications
  has_many :unity_discipline_grades
  has_many :grades, through: :unity_discipline_grades

  before_create :set_label_color

  validates :description, :api_code, :knowledge_area_id, presence: true
  validates :api_code, uniqueness: true

  scope :by_unity_id, lambda { |unity_id, year| self.by_unity_year(unity_id, year)}
  scope :by_teacher_id, lambda { |teacher_id, year|
    joins(:teacher_discipline_classrooms)
      .where(teacher_discipline_classrooms: { teacher_id: teacher_id, year: year}).distinct
  }
  scope :by_classroom_id, lambda { |classroom_id|
    joins(:teacher_discipline_classrooms).where(teacher_discipline_classrooms: { classroom_id: classroom_id }).distinct
  }

  # It works only when the query chain has join with
  # teacher_discipline_classrooms. Using scopes like by_teacher_id or
  # by_classroom for example.
  scope :by_score_type, lambda { |score_type, student_id = nil, classroom_id = nil|
    scoped = joins(teacher_discipline_classrooms: [classroom: [classrooms_grades: :exam_rule]])

    default_query = scoped.where(
      ExamRule.arel_table[:score_type].eq(score_type).
      or(
        ExamRule.arel_table[:score_type].eq(ScoreTypes::NUMERIC_AND_CONCEPT).
        and(TeacherDisciplineClassroom.arel_table[:score_type].eq(score_type))
      )
    ).distinct

    if student_id && Student.find(student_id).try(:uses_differentiated_exam_rule)
      exam_rules = ExamRule.arel_table.alias('exam_rules_classrooms_grades')

      differentiated_exam_rules = ExamRule.arel_table.alias('differentiated_exam_rules')
        scoped.joins(
          arel_table.join(differentiated_exam_rules, Arel::Nodes::OuterJoin).
            on(differentiated_exam_rules[:id].eq(exam_rules[:differentiated_exam_rule_id])).join_sources
        ).where(
          exam_rules[:score_type].eq(score_type).or(
            exam_rules[:score_type].eq(ScoreTypes::NUMERIC_AND_CONCEPT).
            and(TeacherDisciplineClassroom.arel_table[:score_type].eq(score_type))
          ).or(
            differentiated_exam_rules[:score_type].eq(score_type)
          )
        ).distinct
    elsif student_id
      has_more_than_one_grade = ClassroomsGrade
        .where(classroom_id: classroom_id)
        .group(:classroom_id)
        .having('COUNT(grade_id) > 1').exists?

      if has_more_than_one_grade
        grade_and_score_type = ClassroomsGrade
          .by_student_id(student_id)
          .joins(:classroom, :exam_rule)
          .where(classrooms: { id: classroom_id })
          .pluck(:grade_id, 'exam_rules.score_type')
          .first

        grade_id = grade_and_score_type&.first
        score_type_value = grade_and_score_type&.last

        if score_type_value == ScoreTypes::CONCEPT
          default_query
        else
          Discipline.joins(:teacher_discipline_classrooms)
            .where(teacher_discipline_classrooms: { grade_id: grade_id, score_type: score_type })
            .distinct
        end
      else
        default_query
      end
    end
  }
  scope :by_grade, lambda { |grade| by_grade(grade) }
  scope :by_classroom, lambda { |classroom| by_classroom(classroom) }
  scope :by_teacher_and_classroom, lambda { |teacher_id, classroom_id| joins(:teacher_discipline_classrooms).where(teacher_discipline_classrooms: { teacher_id: teacher_id, classroom_id: classroom_id }).distinct }
  scope :ordered, -> { order(arel_table[:description].asc) }
  scope :order_by_sequence, -> { order(arel_table[:sequence].asc) }
  scope :not_grouper, -> { where(grouper: false) }
  scope :grouper, -> { where(grouper: true) }
  scope :not_descriptor, -> { where(descriptor: false) }
  scope :by_description, lambda { |description|
    joins(:knowledge_area)
      .where(<<-SQL, description: "%#{description}%")
        CASE
            WHEN knowledge_areas.group_descriptors THEN unaccent(knowledge_areas.description) ILIKE unaccent(:description)
            ELSE unaccent(disciplines.description) ILIKE unaccent(:description)
        END
      SQL
  }

  def to_s
    if knowledge_area.group_descriptors
      knowledge_area.description
    else
      description
    end
  end

  # O agrupador de área do conhecimento só existe no i-Diário (api_code "grouper:<id>"). No envio
  # de faltas por componente com a área, o i-Educar distribui a falta pelos componentes dela e
  # ignora o componente informado, mas exige um código inteiro: vai o de um componente real da área.
  def absence_posting_api_code
    return api_code unless grouper?

    @absence_posting_api_code ||= Discipline.not_grouper
                                            .where(knowledge_area_id: knowledge_area_id)
                                            .order(:id)
                                            .limit(1)
                                            .pluck(:api_code)
                                            .first
  end

  def self.grouped_by_knowledge_area
    joins(:knowledge_area)
      .select(
        <<-SQL
          disciplines.id,
          disciplines.id discipline_id,
          knowledge_areas.group_descriptors,
          knowledge_area_id,
          CASE
              WHEN knowledge_areas.group_descriptors THEN knowledge_areas.description
              ELSE disciplines.description
          END AS description
        SQL
      )
      .order('description asc')
      .to_a.group_by { |d| [d.group_descriptors, d.knowledge_area_id] }.map do |group, disciplines|
        if group[0]
          disciplines.first
        else
          disciplines
        end
      end.flatten
  end

  # Na área de conhecimento que agrupa descritores, a agrupadora e os descritores aparecem na tela
  # como uma disciplina só (o nome da área), e o registro pode estar gravado em qualquer uma delas
  def self.ids_with_grouped_area(discipline_ids)
    grouped_knowledge_area_ids = joins(:knowledge_area)
                                 .where(id: discipline_ids, knowledge_areas: { group_descriptors: true })
                                 .select(:knowledge_area_id)

    where(id: discipline_ids)
      .or(where(knowledge_area_id: grouped_knowledge_area_ids))
      .pluck(:id)
  end

  # A agrupadora representa a área do conhecimento inteira: o lançamento da área pode estar nela
  # ou nas disciplinas reais da área. Disciplina que não é agrupadora vale só por ela mesma.
  def self.ids_expanding_grouper(discipline_ids)
    grouper_knowledge_area_ids = where(id: discipline_ids, grouper: true).select(:knowledge_area_id)

    where(id: discipline_ids)
      .or(where(knowledge_area_id: grouper_knowledge_area_ids))
      .pluck(:id)
  end

  private

  def self.by_unity_year(unity_id, year)
    joins(:teacher_discipline_classrooms).joins(
      arel_table.join(Classroom.arel_table)
        .on(
          Classroom.arel_table[:id]
            .eq(TeacherDisciplineClassroom.arel_table[:classroom_id])
        )
        .join_sources
    )
    .where(classrooms: { unity_id: unity_id, year: year})
    .distinct
  end

  def self.by_grade(grade_id)
    joins(teacher_discipline_classrooms: [classroom: :classrooms_grades])
      .where(classrooms_grades: { grade_id: grade_id }).distinct
  end

  def self.by_classroom(classroom)
    joins(:teacher_discipline_classrooms).where(
        teacher_discipline_classrooms: { classroom_id: classroom }
      )
      .distinct
  end

  private

  def set_label_color
    self.label_color = LABEL_COLORS.sample
  end
end
