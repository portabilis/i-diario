require 'rails_helper'

RSpec.describe GradesSynchronizer, type: :service do
  let!(:course) { create(:course, api_code: '91001') }

  let(:synchronizer) do
    described_class.new(
      synchronization: create(:ieducar_api_synchronization),
      worker_batch: nil,
      worker_state: nil,
      entity_id: nil,
      year: 2026,
      unity_api_code: nil,
      current_years: [2026]
    )
  end

  # A API module/Api/Serie do i-Educar junta a série com escola_serie e devolve
  # uma linha por escola que oferta a série, com o mesmo id e updated_at diferente.
  # nome, curso_id e deleted_at são iguais em todas as linhas.
  def api_response_for(rows)
    { 'series' => rows }
  end

  def grade_row(updated_at:, nome: '1º ANO')
    {
      'id' => 92_001,
      'nome' => nome,
      'curso_id' => 91_001,
      'deleted_at' => nil,
      'updated_at' => updated_at
    }
  end

  before do
    allow_any_instance_of(IeducarApi::Grades).to receive(:fetch).and_return(api_response)
  end

  context 'when the API returns the same new grade more than once' do
    let(:api_response) do
      api_response_for(
        [
          grade_row(updated_at: '2026-01-10 10:00:00'),
          grade_row(updated_at: '2026-02-10 10:00:00')
        ]
      )
    end

    it 'creates a single grade without raising' do
      expect { synchronizer.synchronize! }.not_to raise_error

      expect(Grade.with_discarded.where(api_code: '92001').count).to eq(1)
    end
  end

  context 'when the grade already exists' do
    let!(:existing_grade) { create(:grade, api_code: '92001', course: course, description: 'ANTIGO') }
    let(:api_response) { api_response_for([grade_row(updated_at: '2026-02-10 10:00:00')]) }

    it 'updates the description of the existing grade' do
      synchronizer.synchronize!

      expect(existing_grade.reload.description).to eq('1º ANO')
      expect(Grade.with_discarded.where(api_code: '92001').count).to eq(1)
    end
  end
end
