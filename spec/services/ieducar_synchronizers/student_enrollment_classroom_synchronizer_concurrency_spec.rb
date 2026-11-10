require 'rails_helper'

RSpec.describe StudentEnrollmentClassroomSynchronizer, type: :service do
  describe 'two synchronizers writing the same enrollment at once', concurrent: true do
    let(:classroom) { create(:classroom) }
    let(:grade) { create(:grade) }
    let(:grade_without_classroom_link) { create(:grade) }
    let!(:classrooms_grade) { create(:classrooms_grade, classroom: classroom, grade: grade) }
    let(:student_enrollment) { create(:student_enrollment) }

    def enrollment_record(id, left_at: '', grade_api_code: grade.api_code)
      {
        'id' => id,
        'matricula_id' => student_enrollment.api_code,
        'turma_id' => classroom.api_code,
        'serie_id' => grade_api_code,
        'data_entrada' => '2025-03-20',
        'data_saida' => left_at,
        'updated_at' => '2025-12-01 10:22:58',
        'deleted_at' => nil,
        'sequencial' => 1,
        'sequencial_fechamento' => 10,
        'apresentar_fora_da_data' => false,
        'turno_id' => nil
      }
    end

    def new_synchronizer
      described_class.new(
        synchronization: create(:ieducar_api_synchronization),
        worker_batch: nil,
        worker_state: nil,
        entity_id: nil,
        year: 2025,
        unity_api_code: nil,
        current_years: [2025]
      )
    end

    def rows(api_code)
      StudentEnrollmentClassroom.with_discarded.where(api_code: api_code.to_s).order(:id)
                                .pluck(:student_enrollment_id, :classrooms_grade_id, :joined_at, :left_at)
    end

    # Cada synchronizer na sua thread e conexão. A barreira segura o INSERT até as duas threads terem
    # lido "não existe" no find_or_initialize_by: sem ela a segunda thread quase sempre já acharia a
    # linha da primeira, e o spec ficaria verde sem exercer a disputa.
    def synchronize_concurrently(payloads)
      barrier = Concurrent::CyclicBarrier.new(payloads.size)
      insert_attempts = Concurrent::AtomicFixnum.new
      allow_any_instance_of(StudentEnrollmentClassroom).to receive(:save!).and_wrap_original do |original, *args|
        if original.receiver.new_record?
          insert_attempts.increment
          barrier.wait(3)
        end
        original.call(*args)
      end

      errors = Concurrent::Array.new
      synchronizers = payloads.map { new_synchronizer }
      threads = synchronizers.zip(payloads).map do |synchronizer, payload|
        Thread.new do
          Thread.current[:enrollments_payload] = payload
          ActiveRecord::Base.connection_pool.with_connection { synchronizer.synchronize! }
        rescue StandardError => e
          errors << e
        end
      end
      threads.each(&:join)

      [errors, insert_attempts.value]
    end

    before do
      allow_any_instance_of(IeducarApi::StudentEnrollmentClassrooms).to receive(:fetch) do
        { 'enturmacoes' => Thread.current[:enrollments_payload] }
      end

      # aquece o autoloader clássico (não é thread-safe) numa enturmação que não entra na disputa
      Thread.current[:enrollments_payload] = [enrollment_record(1)]
      new_synchronizer.synchronize!
    end

    after { Thread.current[:enrollments_payload] = nil }

    it 'keeps one row when both runs receive the same payload' do
      errors, insert_attempts = synchronize_concurrently([[enrollment_record(245_671)]] * 2)

      expect(insert_attempts).to eq(2)
      expect(errors).to be_empty
      expect(rows(245_671).size).to eq(1)
    end

    it 'keeps one row when each run receives a different leaving date' do
      errors, insert_attempts = synchronize_concurrently(
        [[enrollment_record(245_672, left_at: '')], [enrollment_record(245_672, left_at: '2025-03-24')]]
      )

      expect(insert_attempts).to eq(2)
      expect(errors).to be_empty
      expect(rows(245_672).size).to eq(1)
    end

    it 'keeps one row when the grade is not linked to the classroom and classrooms_grade_id is NULL' do
      record = enrollment_record(245_673, grade_api_code: grade_without_classroom_link.api_code)
      errors, insert_attempts = synchronize_concurrently([[record]] * 2)

      expect(insert_attempts).to eq(2)
      expect(errors).to be_empty
      expect(rows(245_673)).to eq([[student_enrollment.id, nil, '2025-03-20', '']])
    end
  end
end
