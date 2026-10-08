# frozen_string_literal: true

require 'rails_helper'

RSpec.describe IeducarStudentTransferDataFetcher, type: :service do
  let(:entity) { Entity.find_by_domain('test.host') }
  # O serviço usa IeducarApiConfiguration.current — o primeiro registro do banco da entidade de
  # teste, que já vem semeado. Criar um segundo pela factory não o alcança, então configuramos ele.
  let!(:ieducar_api_configuration) do
    IeducarApiConfiguration.current.tap do |configuration|
      configuration.assign_attributes(attributes_for(:ieducar_api_configuration, :with_api_security_token))
      configuration.save!
    end
  end
  let!(:unity) { create(:unity) }
  let!(:discipline) { create(:discipline) }
  let!(:classroom) do
    create(
      :classroom,
      :with_classroom_semester_steps,
      :score_type_numeric_and_concept_create_rule,
      unity: unity
    )
  end
  let!(:student_enrollment_classroom) do
    create(
      :student_enrollment_classroom,
      classrooms_grade: classroom.classrooms_grades.first,
      joined_at: classroom.calendar.classroom_steps.first.start_at
    )
  end
  let(:student) { student_enrollment_classroom.student_enrollment.student }
  let!(:teacher_discipline_classroom) do
    create(
      :teacher_discipline_classroom,
      classroom: classroom,
      discipline: discipline,
      score_type: ScoreTypes::NUMERIC
    )
  end
  let(:teacher) { teacher_discipline_classroom.teacher }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  # As faltas gerais são enviadas pela API v2 do i-Educar, em endpoint e formato próprios. Ela
  # responde 202 quando grava — 200 significaria que não havia matrícula elegível.
  before do
    stub_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')
      .to_return(
        status: 202,
        body: '{"message": "Faltas gerais salvas com sucesso."}',
        headers: { 'Content-Type' => 'application/json' }
      )
  end

  subject { described_class.new(student: student, classroom: classroom) }

  describe '#post_to_ieducar!' do
    let(:first_step) { classroom.calendar.classroom_steps.first }

    before do
      stub_request(:post, %r{http://test.ieducar.com.br/module/Api/Diario})
        .to_return(
          status: 200,
          body: '{"msgs": [{"msg": "success", "type": "success"}], "any_error_msg": false}',
          headers: { 'Content-Type' => 'application/json' }
        )
    end

    context 'when student is enrolled in classroom' do
      it 'does not raise error when successfully sending data' do
        expect { subject.post_to_ieducar! }.not_to raise_error
      end
    end

    context 'with numerical scores' do
      let!(:avaliation) do
        create(
          :avaliation,
          classroom: classroom,
          discipline: discipline,
          teacher_id: teacher.id,
          test_date: first_step.start_at + 5.days
        )
      end
      let!(:daily_note) { create(:daily_note, avaliation: avaliation) }
      let!(:daily_note_student) do
        create(
          :daily_note_student,
          student_id: student.id,
          daily_note: daily_note,
          note: 8.5
        )
      end

      it 'sends numerical scores to i-Educar' do
        exam_stub = stub_request(:post, %r{http://test.ieducar.com.br/module/Api/Diario\?.*action=notas.*})
          .to_return(
          status: 200,
          body: '{"msgs": [{"msg": "success", "type": "success"}], "any_error_msg": false}',
          headers: { 'Content-Type' => 'application/json' }
        )

        subject.post_to_ieducar!

        expect(exam_stub).to have_been_requested.at_least_once
      end

    end

    context 'with school term recovery scores' do
      let!(:avaliation) do
        create(
          :avaliation,
          classroom: classroom,
          discipline: discipline,
          teacher_id: teacher.id,
          test_date: first_step.start_at + 5.days
        )
      end
      let!(:daily_note) { create(:daily_note, avaliation: avaliation) }
      let!(:daily_note_student) do
        create(
          :daily_note_student,
          student_id: student.id,
          daily_note: daily_note,
          note: 5.0
        )
      end
      let!(:recovery_diary_record) do
        recovery_record = build(
          :recovery_diary_record,
          :with_teacher_discipline_classroom,
          unity: unity,
          classroom: classroom,
          discipline: discipline,
          teacher_id: teacher.id
        )
        recovery_record.students << build(:recovery_diary_record_student, student: student, score: 7.0, recovery_diary_record: recovery_record)
        recovery_record.save!

        create(
          :school_term_recovery_diary_record,
          step_id: first_step.id,
          step_number: first_step.to_number,
          recovery_diary_record: recovery_record
        )
      end

      it 'sends recovery scores to i-Educar' do
        exam_stub = stub_request(:post, %r{http://test.ieducar.com.br/module/Api/Diario\?.*action=notas.*})
          .to_return(
          status: 200,
          body: '{"msgs": [{"msg": "success", "type": "success"}], "any_error_msg": false}',
          headers: { 'Content-Type' => 'application/json' }
        )

        subject.post_to_ieducar!

        expect(exam_stub).to have_been_requested.at_least_once
      end
    end

    context 'with conceptual scores' do
      let!(:conceptual_exam) do
        exam = build(
          :conceptual_exam,
          :with_teacher_discipline_classroom,
          classroom: classroom,
          student: student,
          teacher_id: teacher.id,
          step_number: first_step.to_number
        )
        exam.step_id = first_step.id
        exam.conceptual_exam_values << build(:conceptual_exam_value, discipline: discipline, value: 'A', conceptual_exam: exam)
        exam.save!
        exam
      end

      before do
        classroom.first_exam_rule.update(score_type: ScoreTypes::CONCEPT)
        teacher_discipline_classroom.update(score_type: ScoreTypes::CONCEPT)
      end

      it 'sends conceptual scores to i-Educar' do
        exam_stub = stub_request(:post, %r{http://test.ieducar.com.br/module/Api/Diario\?.*action=notas.*})
          .to_return(
          status: 200,
          body: '{"msgs": [{"msg": "success", "type": "success"}], "any_error_msg": false}',
          headers: { 'Content-Type' => 'application/json' }
        )

        subject.post_to_ieducar!

        expect(exam_stub).to have_been_requested.at_least_once
      end
    end

    context 'with absences (general frequency)' do
      let!(:daily_frequency) do
        create(
          :daily_frequency,
          :without_discipline,
          classroom: classroom,
          teacher_id: teacher.id,
          frequency_date: first_step.start_at + 5.days
        )
      end
      let!(:daily_frequency_student) do
        create(
          :daily_frequency_student,
          daily_frequency: daily_frequency,
          student_id: student.id,
          present: false
        )
      end

      it 'sends absences to i-Educar' do
        absence_stub = stub_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')
          .with(
            headers: { 'token' => ieducar_api_configuration.api_security_token },
            body: hash_including(
              'turma_id' => classroom.api_code.to_i,
              'aluno_id' => student.api_code.to_i,
              'etapa' => first_step.to_number,
              'faltas' => 1
            )
          )
          .to_return(
          status: 202,
          body: '{"message": "Faltas gerais salvas com sucesso."}',
          headers: { 'Content-Type' => 'application/json' }
        )

        subject.post_to_ieducar!

        # Contagem exata: envio duplicado de falta geral é falha conhecida deste endpoint — a
        # violação de `falta_geral_pkey` está na lista de retry do Ieducar::SendPostWorker.
        expect(absence_stub).to have_been_requested.once
      end

      it 'flips all_postings_sent to false when the i-Educar refuses the absences' do
        stub_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')
          .to_return(
            status: 422,
            body: '{"message": "A regra da turma 4502 não permite lançamento de faltas geral."}',
            headers: { 'Content-Type' => 'application/json' }
          )
        allow(Honeybadger).to receive(:notify)

        subject.post_to_ieducar!

        expect(subject.all_postings_sent).to eq(false)
      end

      # `post_to_ieducar!` não tem rescue: um erro de integração interrompe o laço e as etapas
      # seguintes não são enviadas. Quem repete é o IeducarStudentTransferPostingWorker.
      it 'lets an integration error abort the posting loop' do
        stub_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')
          .to_return(
            status: 401,
            body: '{"message": "Unauthorized"}',
            headers: { 'Content-Type' => 'application/json' }
          )
        allow(Honeybadger).to receive(:notify)

        expect {
          subject.post_to_ieducar!
        }.to raise_error(
          IeducarApi::Base::GenericError,
          'Token de segurança divergente entre o i-Diário e o i-Educar.'
        )
      end

      # Aluno que deixou de frequentar não é falha da transferência: o i-Educar recusa porque não
      # há onde lançar, e isso não deve marcar o envio como parcial.
      it 'keeps all_postings_sent as true when there was no eligible registration' do
        stub_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')
          .to_return(
            status: 200,
            body: '{"message": "Matrícula não encontrada para o aluno e turma informados."}',
            headers: { 'Content-Type' => 'application/json' }
          )

        subject.post_to_ieducar!

        expect(subject.all_postings_sent).to eq(true)
      end
    end

    # A transferência não altera a situação do aluno no i-Educar, então a última etapa segue
    # junto com as demais mesmo em turma que apura só frequência e com a etapa ainda aberta.
    context 'when the classroom does not use scores and the last step is still open' do
      let(:last_step) { classroom.calendar.classroom_steps.last }

      before do
        classroom.first_exam_rule.update!(
          score_type: ScoreTypes::DONT_USE,
          frequency_type: FrequencyTypes::GENERAL
        )
      end

      it 'sends the absences of every step, including the last one' do
        Timecop.freeze(last_step.start_at + 1.day) do
          subject.post_to_ieducar!
        end

        classroom.calendar.classroom_steps.each do |step|
          expect(
            a_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')
              .with(body: hash_including('etapa' => step.to_number))
          ).to have_been_made.once
        end
      end
    end

    context 'when a step has not started yet' do
      let(:last_step) { classroom.calendar.classroom_steps.last }

      it 'does not send the step that has not started' do
        Timecop.freeze(first_step.start_at + 1.day) do
          subject.post_to_ieducar!
        end

        expect(
          a_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')
            .with(body: hash_including('etapa' => first_step.to_number))
        ).to have_been_made.once
        expect(
          a_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')
            .with(body: hash_including('etapa' => last_step.to_number))
        ).not_to have_been_made
      end
    end

    # O i-Educar aceita transferência com data retroativa: a etapa seguinte pode já ter começado,
    # com frequência lançada depois da saída, quando o webhook chega.
    context 'when the transfer date is before the start of a step already in progress' do
      let(:last_step) { classroom.calendar.classroom_steps.last }

      subject do
        described_class.new(
          student: student,
          classroom: classroom,
          transfer_date: (last_step.start_at - 1.day).to_date.iso8601
        )
      end

      it 'does not send the step that started after the transfer date' do
        Timecop.freeze(last_step.start_at + 10.days) do
          subject.post_to_ieducar!
        end

        expect(
          a_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')
            .with(body: hash_including('etapa' => first_step.to_number))
        ).to have_been_made.once
        expect(
          a_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')
            .with(body: hash_including('etapa' => last_step.to_number))
        ).not_to have_been_made
      end
    end

    context 'with absences by discipline' do
      let!(:daily_frequency) do
        create(
          :daily_frequency,
          :with_teacher_discipline_classroom,
          classroom: classroom,
          discipline: discipline,
          teacher_id: teacher.id,
          frequency_date: first_step.start_at + 5.days
        )
      end
      let!(:daily_frequency_student) do
        create(
          :daily_frequency_student,
          daily_frequency: daily_frequency,
          student_id: student.id,
          present: false
        )
      end

      before do
        classroom.first_exam_rule.update(frequency_type: FrequencyTypes::BY_DISCIPLINE)
      end

      it 'sends absences grouped by discipline' do
        absence_stub = stub_request(:post, %r{http://test.ieducar.com.br/module/Api/Diario\?.*action=faltas-por-componente.*})
          .to_return(
          status: 200,
          body: '{"msgs": [{"msg": "success", "type": "success"}], "any_error_msg": false}',
          headers: { 'Content-Type' => 'application/json' }
        )

        subject.post_to_ieducar!

        expect(absence_stub).to have_been_requested.at_least_once
      end
    end

    context 'with descriptive exams' do
      let!(:descriptive_exam) do
        exam = create(
          :descriptive_exam,
          :with_teacher_discipline_classroom,
          classroom: classroom,
          discipline: discipline,
          teacher_id: teacher.id,
          opinion_type: OpinionTypes::BY_STEP_AND_DISCIPLINE,
          step_number: first_step.to_number
        )
        exam.step_id = first_step.id
        exam.save!
        exam
      end
      let!(:descriptive_exam_student) do
        create(
          :descriptive_exam_student,
          descriptive_exam: descriptive_exam,
          student: student,
          value: 'Aluno demonstrou excelente desempenho'
        )
      end

      before do
        classroom.first_exam_rule.update(opinion_type: OpinionTypes::BY_STEP_AND_DISCIPLINE)
      end

      it 'sends descriptive exams to i-Educar' do
        descriptive_stub = stub_request(:post, %r{http://test.ieducar.com.br/module/Api/Diario\?.*action=pareceres.*})
          .to_return(
          status: 200,
          body: '{"msgs": [{"msg": "success", "type": "success"}], "any_error_msg": false}',
          headers: { 'Content-Type' => 'application/json' }
        )

        subject.post_to_ieducar!

        expect(descriptive_stub).to have_been_requested.at_least_once
      end
    end

    context 'with student using differentiated exam rule' do
      before do
        student.update(uses_differentiated_exam_rule: true)
        differentiated_rule = create(
          :exam_rule,
          score_type: ScoreTypes::CONCEPT,
          opinion_type: OpinionTypes::BY_STEP_AND_DISCIPLINE
        )
        classroom.first_exam_rule.update(differentiated_exam_rule: differentiated_rule)
      end

      it 'uses differentiated exam rule for the student' do
        expect(subject.send(:exam_rule)).to eq(classroom.first_exam_rule.differentiated_exam_rule)
      end
    end

    describe '#all_postings_sent' do
      it 'starts as true before any posting is sent' do
        expect(described_class.new(student: student, classroom: classroom).all_postings_sent).to eq(true)
      end

      context 'when every i-Educar response is successful' do
        let!(:avaliation) do
          create(
            :avaliation,
            classroom: classroom,
            discipline: discipline,
            teacher_id: teacher.id,
            test_date: first_step.start_at + 5.days
          )
        end
        let!(:daily_note) { create(:daily_note, avaliation: avaliation) }
        let!(:daily_note_student) do
          create(
            :daily_note_student,
            student_id: student.id,
            daily_note: daily_note,
            note: 8.5
          )
        end

        it 'keeps all_postings_sent as true' do
          subject.post_to_ieducar!

          expect(subject.all_postings_sent).to eq(true)
        end
      end

      context 'when i-Educar returns a known error for at least one posting' do
        let!(:avaliation) do
          create(
            :avaliation,
            classroom: classroom,
            discipline: discipline,
            teacher_id: teacher.id,
            test_date: first_step.start_at + 5.days
          )
        end
        let!(:daily_note) { create(:daily_note, avaliation: avaliation) }
        let!(:daily_note_student) do
          create(
            :daily_note_student,
            student_id: student.id,
            daily_note: daily_note,
            note: 8.5
          )
        end
        let(:known_error_response) do
          {
            error: {
              code: IeducarErrorMessages::TEACHER_MUST_HAVE_SCORES_ON_PREVIOUS_STEPS,
              message: 'Nota somente pode ser lançada após lançar notas nas etapas: 1 Trimestre'
            },
            msgs: [{ msg: 'Nota somente pode ser lançada após lançar notas nas etapas: 1 Trimestre', type: 'error' }],
            any_error_msg: true
          }.to_json
        end

        before do
          stub_request(:post, %r{http://test.ieducar.com.br/module/Api/Diario\?.*action=notas.*})
            .to_return(
              status: 200,
              body: known_error_response,
              headers: { 'Content-Type' => 'application/json' }
            )
        end

        it 'flips all_postings_sent to false' do
          subject.post_to_ieducar!

          expect(subject.all_postings_sent).to eq(false)
        end

        it 'does not raise an exception (known error stays silent on IeducarApi::Base)' do
          expect { subject.post_to_ieducar! }.not_to raise_error
        end
      end
    end
  end
end
