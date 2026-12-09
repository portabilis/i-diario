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

  # Faltas, notas e pareceres são enviados pela API v2 do i-Educar, em endpoints e formato próprios.
  # Ela responde 201 quando grava.
  before do
    %w[por-etapa-geral por-etapa-e-componente anual-geral anual-por-componente].each do |opinion_path|
      stub_request(:post, "http://test.ieducar.com.br/api/v2/pareceres-#{opinion_path}")
        .to_return(
          status: 201,
          body: '{"message": "Parecer salvo com sucesso."}',
          headers: { 'Content-Type' => 'application/json' }
        )
    end
    stub_request(:post, 'http://test.ieducar.com.br/api/v2/notas')
      .to_return(
        status: 201,
        body: '{"message": "Nota salva com sucesso."}',
        headers: { 'Content-Type' => 'application/json' }
      )
    stub_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')
      .to_return(
        status: 201,
        body: '{"message": "Faltas gerais salvas com sucesso."}',
        headers: { 'Content-Type' => 'application/json' }
      )
    stub_request(:post, 'http://test.ieducar.com.br/api/v2/falta-componente')
      .to_return(
        status: 201,
        body: '{"message": "Falta por componente salva com sucesso."}',
        headers: { 'Content-Type' => 'application/json' }
      )
  end

  subject { described_class.new(student: student, classroom: classroom) }

  describe '#post_to_ieducar!' do
    let(:first_step) { classroom.calendar.classroom_steps.first }
    # O cálculo da média busca a configuração de avaliação pelo ano da turma, e a :test_setting
    # que a fábrica cria nasce em outro ano; sem o registro do ano da turma, a média quebra com nil.
    # Só existe uma configuração geral por ano, e o banco da entidade de teste persiste entre
    # execuções: a do ano da turma é reaproveitada quando já está gravada, com os atributos da
    # factory reaplicados para não herdar os de uma execução anterior.
    def test_setting_for_classroom_year
      TestSetting.find_or_initialize_by(
        year: classroom.year,
        exam_setting_type: ExamSettingTypes::GENERAL
      ).tap do |setting|
        setting.update!(attributes_for(:test_setting).except(:year, :exam_setting_type))
      end
    end

    let!(:test_setting) { test_setting_for_classroom_year }

    context 'when the test database already holds a configuration for the classroom year' do
      # Semeia o resíduo que outra execução deixa no banco compartilhado: sem reaplicar os atributos
      # da factory, é este registro, e não o da factory, que o exemplo usaria.
      # O resíduo pode já estar gravado, e um segundo registro geral do mesmo ano é recusado.
      let!(:test_setting) do
        TestSetting.find_or_initialize_by(
          year: classroom.year,
          exam_setting_type: ExamSettingTypes::GENERAL
        ).update!(
          maximum_score: 5,
          number_of_decimal_places: 0,
          average_calculation_type: AverageCalculationTypes::ARITHMETIC
        )
        test_setting_for_classroom_year
      end

      it 'reapplies the factory attributes over the stored configuration' do
        expect(test_setting).to be_persisted
        expect(test_setting.maximum_score).to eq(10)
        expect(test_setting.number_of_decimal_places).to eq(2)
      end
    end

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
        exam_stub = stub_request(:post, 'http://test.ieducar.com.br/api/v2/notas')
          .with(
            headers: { 'token' => ieducar_api_configuration.api_security_token },
            body: hash_including(
              'turma_id' => classroom.api_code.to_i,
              'aluno_id' => student.api_code.to_i,
              'componente_id' => discipline.api_code.to_i,
              'etapa' => first_step.to_number,
              'nota' => 8.5
            )
          )
          .to_return(
            status: 201,
            body: '{"message": "Nota salva com sucesso."}',
            headers: { 'Content-Type' => 'application/json' }
          )

        subject.post_to_ieducar!

        expect(exam_stub).to have_been_requested.once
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
        exam_stub = stub_request(:post, 'http://test.ieducar.com.br/api/v2/notas')
          .with(
            headers: { 'token' => ieducar_api_configuration.api_security_token },
            body: hash_including(
              'turma_id' => classroom.api_code.to_i,
              'aluno_id' => student.api_code.to_i,
              'componente_id' => discipline.api_code.to_i,
              'etapa' => first_step.to_number,
              'nota' => 5.0,
              'recuperacao' => 7.0
            )
          )
          .to_return(
            status: 201,
            body: '{"message": "Nota salva com sucesso."}',
            headers: { 'Content-Type' => 'application/json' }
          )

        subject.post_to_ieducar!

        expect(exam_stub).to have_been_requested.once
      end
    end

    # A configuração de avaliação vale para o ano da turma, não para a disciplina: o stub
    # representa um ano sem configuração geral, por escola ou por etapa.
    context 'when the year has no test setting and the student has a numerical score' do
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

      before do
        allow(TestSettingFetcher).to receive(:current).and_return(nil)
        allow(Rails.logger).to receive(:warn)
      end

      it 'does not send the numerical scores and does not raise' do
        notes_stub = stub_request(:post, %r{http://test.ieducar.com.br/module/Api/Diario\?.*action=notas.*})
          .to_return(
          status: 200,
          body: '{"msgs": [{"msg": "success", "type": "success"}], "any_error_msg": false}',
          headers: { 'Content-Type' => 'application/json' }
        )

        expect { subject.post_to_ieducar! }.not_to raise_error
        expect(notes_stub).not_to have_been_requested
      end

      it 'still sends the general absences' do
        subject.post_to_ieducar!

        expect(a_request(:post, 'http://test.ieducar.com.br/api/v2/falta-geral')).to have_been_made.at_least_once
      end

      it 'marks the posting as partial' do
        subject.post_to_ieducar!

        expect(subject.all_postings_sent).to eq(false)
      end

      it 'logs the entity, the classroom and the year' do
        subject.post_to_ieducar!

        expect(Rails.logger).to have_received(:warn).with(/entity #{entity.id} classroom #{classroom.id}/)
        expect(Rails.logger).to have_received(:warn).with(
          /sem configuração de avaliação para o ano #{first_step.school_calendar.year}/
        )
      end
    end

    context 'when the year has no test setting and the student has no numerical score' do
      before do
        allow(TestSettingFetcher).to receive(:current).and_return(nil)
        allow(Rails.logger).to receive(:warn)
      end

      it 'does not raise' do
        expect { subject.post_to_ieducar! }.not_to raise_error
      end

      it 'keeps all_postings_sent as true' do
        subject.post_to_ieducar!

        expect(subject.all_postings_sent).to eq(true)
      end

      it 'does not log a missing test setting' do
        subject.post_to_ieducar!

        expect(Rails.logger).not_to have_received(:warn).with(/sem configuração de avaliação/)
      end
    end

    context 'when the year has no test setting and there is a final recovery score' do
      # O ambiente de teste viaja para 1º de março, antes do início da última etapa do calendário,
      # e a recuperação final só aceita um dia letivo dessa etapa.
      let(:last_classroom_step) { classroom.calendar.classroom_steps.last }
      let(:final_recovery_recorded_at) do
        (last_classroom_step.start_at.to_date..last_classroom_step.end_at.to_date)
          .find { |date| (1..5).cover?(date.wday) }
      end

      around do |example|
        Timecop.travel(final_recovery_recorded_at) { example.run }
      end

      let!(:final_recovery_diary_record) do
        recovery_record = build(
          :recovery_diary_record,
          :with_teacher_discipline_classroom,
          unity: unity,
          classroom: classroom,
          discipline: discipline,
          teacher_id: teacher.id,
          recorded_at: final_recovery_recorded_at
        )
        recovery_record.students << build(
          :recovery_diary_record_student,
          student: student,
          score: 7.0,
          recovery_diary_record: recovery_record
        )
        recovery_record.save!

        create(
          :final_recovery_diary_record,
          recovery_diary_record: recovery_record,
          school_calendar: classroom.calendar.school_calendar
        )
      end

      before do
        allow(TestSettingFetcher).to receive(:current).and_return(nil)
        allow(Rails.logger).to receive(:warn)
      end

      it 'does not send the final recovery and does not raise' do
        final_recovery_stub = stub_request(:post, %r{http://test.ieducar.com.br/module/Api/Diario\?.*action=notas.*})
          .to_return(
          status: 200,
          body: '{"msgs": [{"msg": "success", "type": "success"}], "any_error_msg": false}',
          headers: { 'Content-Type' => 'application/json' }
        )

        expect { subject.post_to_ieducar! }.not_to raise_error
        expect(final_recovery_stub).not_to have_been_requested
      end

      it 'marks the posting as partial' do
        subject.post_to_ieducar!

        expect(subject.all_postings_sent).to eq(false)
      end

      # O guard só vale para aluno com nota de recuperação final: registro sem nota lançada não
      # tem o que enviar e não pode marcar o envio como parcial.
      context 'when the student has no final recovery score' do
        let!(:final_recovery_diary_record) do
          recovery_record = build(
            :recovery_diary_record,
            :with_teacher_discipline_classroom,
            unity: unity,
            classroom: classroom,
            discipline: discipline,
            teacher_id: teacher.id,
            recorded_at: final_recovery_recorded_at
          )
          recovery_record.students << build(
            :recovery_diary_record_student,
            student: student,
            score: nil,
            recovery_diary_record: recovery_record
          )
          recovery_record.save!

          create(
            :final_recovery_diary_record,
            recovery_diary_record: recovery_record,
            school_calendar: classroom.calendar.school_calendar
          )
        end

        it 'keeps all_postings_sent as true' do
          subject.post_to_ieducar!

          expect(subject.all_postings_sent).to eq(true)
        end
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
        exam_stub = stub_request(:post, 'http://test.ieducar.com.br/api/v2/notas')
          .with(
            headers: { 'token' => ieducar_api_configuration.api_security_token },
            body: hash_including(
              'turma_id' => classroom.api_code.to_i,
              'aluno_id' => student.api_code.to_i,
              'componente_id' => discipline.api_code.to_i,
              'etapa' => first_step.to_number,
              'nota' => a_kind_of(Numeric)
            )
          )
          .to_return(
            status: 201,
            body: '{"message": "Nota salva com sucesso."}',
            headers: { 'Content-Type' => 'application/json' }
          )

        subject.post_to_ieducar!

        expect(exam_stub).to have_been_requested.once
      end
    end

    context 'with final recovery' do
      let(:last_step) { classroom.calendar.classroom_steps.last }

      # A recuperação final é registrada num dia letivo da última etapa e não pode ser futura: o
      # relógio avança para depois da etapa só neste exemplo.
      def create_final_recovery_diary_record
        recorded_at = (last_step.start_at..last_step.end_at).find do |date|
          date.on_weekday? && date > last_step.start_at + 5.days
        end
        recovery_record = build(
          :recovery_diary_record,
          :with_teacher_discipline_classroom,
          unity: unity,
          classroom: classroom,
          discipline: discipline,
          teacher_id: teacher.id,
          recorded_at: recorded_at
        )
        recovery_record.students << build(
          :recovery_diary_record_student, student: student, score: 6.0, recovery_diary_record: recovery_record
        )
        recovery_record.save!

        create(
          :final_recovery_diary_record,
          recovery_diary_record: recovery_record,
          school_calendar: classroom.calendar.school_calendar
        )
      end

      it 'sends the final recovery score to i-Educar on the Rc step' do
        final_recovery_stub = stub_request(:post, 'http://test.ieducar.com.br/api/v2/notas')
          .with(
            body: hash_including(
              'turma_id' => classroom.api_code.to_i,
              'aluno_id' => student.api_code.to_i,
              'componente_id' => discipline.api_code.to_i,
              'etapa' => 'Rc',
              'nota' => 6.0
            )
          )
          .to_return(
            status: 201,
            body: '{"message": "Nota salva com sucesso."}',
            headers: { 'Content-Type' => 'application/json' }
          )

        Timecop.travel(last_step.end_at + 1.day) do
          create_final_recovery_diary_record

          subject.post_to_ieducar!
        end

        expect(final_recovery_stub).to have_been_requested.once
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
          status: 201,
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
            status: 422,
            body: {
              message: 'Matrícula não encontrada para o aluno e turma informados.',
              errors: { aluno_id: ['Matrícula não encontrada para o aluno e turma informados.'] }
            }.to_json,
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

      it 'sends absences by discipline to i-Educar' do
        absence_stub = stub_request(:post, 'http://test.ieducar.com.br/api/v2/falta-componente')
          .with(
            headers: { 'token' => ieducar_api_configuration.api_security_token },
            body: hash_including(
              'turma_id' => classroom.api_code.to_i,
              'aluno_id' => student.api_code.to_i,
              'componente_id' => discipline.api_code.to_i,
              'etapa' => first_step.to_number,
              'faltas' => 1
            )
          )
          .to_return(
            status: 201,
            body: '{"message": "Falta por componente salva com sucesso."}',
            headers: { 'Content-Type' => 'application/json' }
          )

        subject.post_to_ieducar!

        expect(absence_stub).to have_been_requested.once
      end

      it 'sends each discipline once even when it has more than one teacher in the classroom' do
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          discipline: discipline,
          score_type: ScoreTypes::NUMERIC
        )

        subject.post_to_ieducar!

        expect(a_request(:post, 'http://test.ieducar.com.br/api/v2/falta-componente')).to have_been_made.once
      end

      it 'flips all_postings_sent to false when the i-Educar refuses the absences' do
        stub_request(:post, 'http://test.ieducar.com.br/api/v2/falta-componente')
          .to_return(
            status: 422,
            body: { message: "Componente curricular de código #{discipline.api_code} não existe na turma." }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
        allow(Rails.logger).to receive(:warn)

        subject.post_to_ieducar!

        expect(subject.all_postings_sent).to eq(false)
        expect(Rails.logger).to have_received(:warn)
          .with(/\[transferência\] falta por componente \(componente: #{discipline.api_code}\) não enviada/)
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

      it 'sends the step and discipline opinion to i-Educar' do
        opinion_stub = stub_request(:post, 'http://test.ieducar.com.br/api/v2/pareceres-por-etapa-e-componente')
          .with(
            headers: { 'token' => ieducar_api_configuration.api_security_token },
            body: {
              turma_id: classroom.api_code.to_i,
              aluno_id: student.api_code.to_i,
              etapa: first_step.to_number,
              componente_id: discipline.api_code.to_i,
              parecer: 'Aluno demonstrou excelente desempenho'
            }.to_json
          )
          .to_return(
            status: 201,
            body: '{"message": "Parecer salvo com sucesso."}',
            headers: { 'Content-Type' => 'application/json' }
          )

        subject.post_to_ieducar!

        expect(opinion_stub).to have_been_requested.once
      end

      it 'flips all_postings_sent to false when the i-Educar refuses the opinion' do
        stub_request(:post, 'http://test.ieducar.com.br/api/v2/pareceres-por-etapa-e-componente')
          .to_return(
            status: 422,
            body: { message: 'A regra da turma não permite lançamento de pareceres por etapa e componente.' }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
        allow(Rails.logger).to receive(:warn)

        subject.post_to_ieducar!

        expect(subject.all_postings_sent).to eq(false)
        expect(subject.only_grouper_postings_skipped?).to eq(false)
        expect(Rails.logger).to have_received(:warn)
          .with(/\[transferência\] avaliação descritiva da etapa \(componente: #{discipline.api_code}\) não enviada/)
      end
    end

    # O agrupador de área do conhecimento só existe no i-Diário e usa o código sintético
    # "grouper:<id>": os endpoints de nota e de parecer por componente do i-Educar exigem um
    # componente real, então o lançamento dele não tem para onde ir.
    context 'with an opinion recorded on the knowledge area grouper' do
      let!(:grouper) do
        create(
          :discipline,
          grouper: true,
          knowledge_area: discipline.knowledge_area,
          api_code: "grouper:#{discipline.knowledge_area_id}"
        )
      end
      let!(:grouper_teacher_discipline_classroom) do
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          discipline: grouper,
          teacher: teacher,
          score_type: ScoreTypes::NUMERIC
        )
      end
      let!(:grouper_descriptive_exam) do
        exam = create(
          :descriptive_exam,
          classroom: classroom,
          discipline: grouper,
          teacher_id: teacher.id,
          opinion_type: OpinionTypes::BY_STEP_AND_DISCIPLINE,
          step_number: first_step.to_number
        )
        exam.step_id = first_step.id
        exam.save!
        exam
      end
      let!(:grouper_descriptive_exam_student) do
        create(
          :descriptive_exam_student,
          descriptive_exam: grouper_descriptive_exam,
          student: student,
          value: 'Parecer lançado na área do conhecimento'
        )
      end
      let!(:descriptive_exam) do
        exam = create(
          :descriptive_exam,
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

      it 'does not raise and still sends the opinion of the regular discipline' do
        expect { subject.post_to_ieducar! }.not_to raise_error

        expect(
          a_request(:post, 'http://test.ieducar.com.br/api/v2/pareceres-por-etapa-e-componente').with(
            body: {
              turma_id: classroom.api_code.to_i,
              aluno_id: student.api_code.to_i,
              etapa: first_step.to_number,
              componente_id: discipline.api_code.to_i,
              parecer: 'Aluno demonstrou excelente desempenho'
            }.to_json
          )
        ).to have_been_made.once
        expect(a_request(:post, 'http://test.ieducar.com.br/api/v2/pareceres-por-etapa-e-componente'))
          .to have_been_made.once
      end

      it 'flips all_postings_sent to false and logs the grouper opinion as not sent' do
        allow(Rails.logger).to receive(:warn)

        subject.post_to_ieducar!

        expect(subject.all_postings_sent).to eq(false)
        expect(subject.only_grouper_postings_skipped?).to eq(true)
        expect(Rails.logger).to have_received(:warn).with(
          /\[transferência\] avaliação descritiva da etapa \(componente: #{Regexp.escape(grouper.api_code)}\) /o
        )
        expect(Rails.logger).to have_received(:warn).with(/agrupador da área do conhecimento não existe no i-Educar/)
      end

      it 'does not report only the grouper as skipped when the i-Educar also refuses another posting' do
        stub_request(:post, 'http://test.ieducar.com.br/api/v2/pareceres-por-etapa-e-componente')
          .to_return(
            status: 422,
            body: { message: 'A regra da turma não permite lançamento de pareceres por etapa e componente.' }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
        allow(Rails.logger).to receive(:warn)

        subject.post_to_ieducar!

        expect(subject.all_postings_sent).to eq(false)
        expect(subject.only_grouper_postings_skipped?).to eq(false)
      end
    end

    # Sem lançamento no agrupador não há o que pular: a turma que só tem o vínculo dele segue com a
    # transferência inteira, e é isso que a posição do guarda (depois da checagem de valor) garante.
    context 'with a knowledge area grouper in the classroom and no posting on it' do
      let!(:grouper) do
        create(
          :discipline,
          grouper: true,
          knowledge_area: discipline.knowledge_area,
          api_code: "grouper:#{discipline.knowledge_area_id}"
        )
      end
      let!(:grouper_teacher_discipline_classroom) do
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          discipline: grouper,
          teacher: teacher,
          score_type: ScoreTypes::NUMERIC
        )
      end
      let!(:descriptive_exam) do
        exam = create(
          :descriptive_exam,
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

      it 'keeps all_postings_sent as true and logs no grouper posting' do
        allow(Rails.logger).to receive(:warn)

        subject.post_to_ieducar!

        expect(a_request(:post, 'http://test.ieducar.com.br/api/v2/pareceres-por-etapa-e-componente'))
          .to have_been_made.once
        expect(subject.all_postings_sent).to eq(true)
        expect(subject.only_grouper_postings_skipped?).to eq(false)
        expect(Rails.logger).not_to have_received(:warn).with(/agrupador da área do conhecimento/)
      end
    end

    context 'with a score for the knowledge area grouper' do
      let!(:grouper) do
        create(
          :discipline,
          grouper: true,
          knowledge_area: discipline.knowledge_area,
          api_code: "grouper:#{discipline.knowledge_area_id}"
        )
      end
      let!(:grouper_teacher_discipline_classroom) do
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          discipline: grouper,
          teacher: teacher,
          score_type: ScoreTypes::NUMERIC
        )
      end
      let!(:grouper_avaliation) do
        create(
          :avaliation,
          classroom: classroom,
          discipline: grouper,
          teacher_id: teacher.id,
          test_date: first_step.start_at + 5.days
        )
      end
      let!(:grouper_daily_note) { create(:daily_note, avaliation: grouper_avaliation) }
      let!(:grouper_daily_note_student) do
        create(
          :daily_note_student,
          student_id: student.id,
          daily_note: grouper_daily_note,
          note: 8.0
        )
      end

      it 'does not send the score and flips all_postings_sent to false' do
        allow(Rails.logger).to receive(:warn)

        expect { subject.post_to_ieducar! }.not_to raise_error

        expect(a_request(:post, 'http://test.ieducar.com.br/api/v2/notas')).not_to have_been_made
        expect(subject.all_postings_sent).to eq(false)
        expect(subject.only_grouper_postings_skipped?).to eq(true)
        expect(Rails.logger).to have_received(:warn).with(
          /nota \(componente: #{Regexp.escape(grouper.api_code)}\) não enviada/o
        )
      end
    end

    context 'with an annual opinion recorded on the knowledge area grouper' do
      let!(:grouper) do
        create(
          :discipline,
          grouper: true,
          knowledge_area: discipline.knowledge_area,
          api_code: "grouper:#{discipline.knowledge_area_id}"
        )
      end
      let!(:grouper_teacher_discipline_classroom) do
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          discipline: grouper,
          teacher: teacher,
          score_type: ScoreTypes::NUMERIC
        )
      end
      let!(:grouper_descriptive_exam) do
        create(
          :descriptive_exam,
          classroom: classroom,
          discipline: grouper,
          teacher_id: teacher.id,
          opinion_type: OpinionTypes::BY_YEAR_AND_DISCIPLINE
        )
      end
      let!(:grouper_descriptive_exam_student) do
        create(
          :descriptive_exam_student,
          descriptive_exam: grouper_descriptive_exam,
          student: student,
          value: 'Parecer anual lançado na área do conhecimento'
        )
      end
      let!(:descriptive_exam) do
        create(
          :descriptive_exam,
          classroom: classroom,
          discipline: discipline,
          teacher_id: teacher.id,
          opinion_type: OpinionTypes::BY_YEAR_AND_DISCIPLINE
        )
      end
      let!(:descriptive_exam_student) do
        create(
          :descriptive_exam_student,
          descriptive_exam: descriptive_exam,
          student: student,
          value: 'Aluno demonstrou excelente desempenho'
        )
      end

      it 'does not send the grouper opinion and still sends the annual opinion of the regular discipline' do
        allow(Rails.logger).to receive(:warn)

        expect { subject.send(:post_descriptive_by_year_and_discipline) }.not_to raise_error

        expect(
          a_request(:post, 'http://test.ieducar.com.br/api/v2/pareceres-anual-por-componente').with(
            body: {
              turma_id: classroom.api_code.to_i,
              aluno_id: student.api_code.to_i,
              componente_id: discipline.api_code.to_i,
              parecer: 'Aluno demonstrou excelente desempenho'
            }.to_json
          )
        ).to have_been_made.once
        expect(a_request(:post, 'http://test.ieducar.com.br/api/v2/pareceres-anual-por-componente'))
          .to have_been_made.once
        expect(subject.all_postings_sent).to eq(false)
        expect(subject.only_grouper_postings_skipped?).to eq(true)
        expect(Rails.logger).to have_received(:warn).with(
          /avaliação descritiva anual \(componente: #{Regexp.escape(grouper.api_code)}\)/o
        )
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

      context 'when i-Educar refuses at least one posting' do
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
        before do
          stub_request(:post, 'http://test.ieducar.com.br/api/v2/notas')
            .to_return(
              status: 422,
              body: { message: 'Nota somente pode ser lançada após lançar notas nas etapas: 1 Trimestre' }.to_json,
              headers: { 'Content-Type' => 'application/json' }
            )
        end

        it 'flips all_postings_sent to false' do
          subject.post_to_ieducar!

          expect(subject.all_postings_sent).to eq(false)
        end

        it 'does not raise an exception, so the other postings are still sent' do
          expect { subject.post_to_ieducar! }.not_to raise_error
        end
      end
    end
  end
end
