require 'rails_helper'

RSpec.describe StudentRecoveryAverageCalculator, type: :service do
  describe '#recovery_average' do
    # A etapa resolve para nil quando o id informado não pertence ao calendário da turma; nesse
    # caso não há média a calcular e o formulário precisa continuar renderizando.
    context 'when the step is nil' do
      it 'returns nil without calculating the average' do
        student = double(:student)
        classroom = double(:classroom)
        discipline = double(:discipline)

        expect(student).not_to receive(:average)

        expect(described_class.new(student, classroom, discipline, nil).recovery_average).to be_nil
      end
    end
  end
end
