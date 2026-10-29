# frozen_string_literal: true

require 'rails_helper'

# O histórico de uma avaliação descritiva percorre as auditorias de todos os lançamentos, inclusive
# os de aluno inativado depois do lançamento. O `default_scope` de Student esconde o descartado,
# e a linha do histórico precisa do nome mesmo assim: sem isso o histórico inteiro cai.
RSpec.describe 'descriptive_exams/history/_update', type: :view do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:descriptive_exam_student) { create(:descriptive_exam_student, descriptive_exam: descriptive_exam) }
  let(:descriptive_exam) { create(:descriptive_exam, :with_teacher_discipline_classroom) }
  let(:student) { descriptive_exam_student.student }

  around(:each) { |example| entity.using_connection { example.run } }

  before do
    descriptive_exam_student.update!(value: 'Novo parecer')
  end

  # Recarregar a auditoria pelo id evita o `auditable` em cache, que ainda tem a associação
  # `student` carregada da sessão em que o aluno estava ativo.
  def render_last_update_audit
    audit = Audited::Audit.find(descriptive_exam_student.audits.where(action: 'update').last.id)

    render partial: 'descriptive_exams/history/update', locals: { record: AuditDecorator.new(audit) }
  end

  context 'when the student is kept' do
    it 'renders the student name' do
      render_last_update_audit

      expect(rendered).to include(student.name)
    end
  end

  context 'when the student was discarded after the record' do
    before { student.discard }

    it 'renders the student name' do
      render_last_update_audit

      expect(rendered).to include(student.name)
    end
  end
end
