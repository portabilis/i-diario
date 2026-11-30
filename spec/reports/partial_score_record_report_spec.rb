require 'rails_helper'

RSpec.describe PartialScoreRecordReport, type: :report do
  let!(:entity_configuration) { create(:entity_configuration) }
  let!(:discipline) { create(:discipline) }
  let!(:classroom) do
    create(
      :classroom,
      :with_classroom_semester_steps,
      :with_teacher_discipline_classroom,
      :with_student_enrollment_classroom,
      discipline: discipline
    )
  end
  let!(:student_enrollment_classroom) { classroom.student_enrollment_classrooms.first }
  let!(:student_enrollment) { student_enrollment_classroom.student_enrollment }
  let!(:student) { student_enrollment.student }
  let!(:test_setting) { create(:test_setting) }
  let(:school_calendar_step) { classroom.calendar.classroom_steps.first }
  let(:unity) { classroom.unity }

  # Strings de cada página, na ordem, incluindo o conteúdo dos XObjects: cabeçalho,
  # legenda e data são desenhados por stamp, e o PDF::Inspector::Text sozinho não
  # percorre o stream deles.
  def pdf_pages_strings(rendered_pdf)
    pages = []

    PDF::Reader.open(StringIO.new(rendered_pdf)) do |reader|
      reader.pages.each do |page|
        page_strings = text_of(page, page)
        page.xobjects.each_value do |xobject|
          next unless xobject.hash[:Subtype] == :Form

          form = PDF::Reader::FormXObject.new(page, xobject)
          page_strings.concat(text_of(form, form_resources(form, page)))
        end
        pages << page_strings
      end
    end

    pages
  end

  def pdf_strings(rendered_pdf)
    pdf_pages_strings(rendered_pdf).flatten
  end

  # `resources` é de onde o inspetor tira fontes e XObjects: a página, ou o próprio XObject.
  def text_of(walkable, resources)
    inspector = PDF::Inspector::Text.new
    inspector.page = resources
    walkable.walk(inspector)
    inspector.strings
  end

  # O stream de um XObject usa as fontes declaradas nos recursos dele, que nem sempre estão nos
  # recursos da página. Percorrido com as fontes da página, o inspetor não acha a fonte do
  # cabeçalho em parte das execuções, conforme os dados gerados pelas factories.
  def form_resources(form, page)
    OpenStruct.new(
      cache: page.cache,
      objects: page.objects,
      fonts: form.fonts,
      xobjects: form.xobjects,
      color_spaces: form.color_spaces
    )
  end

  describe '.build' do
    it 'renders the report without raising' do
      subject = described_class.build(
        entity_configuration,
        classroom.year,
        school_calendar_step,
        [student],
        unity,
        classroom,
        test_setting
      )

      expect(subject).to be_truthy
    end
  end

  # A avaliação é lançada na data de hoje, então a etapa do relatório precisa ser a que contém hoje.
  shared_context 'avaliation on the current date' do
    let(:school_calendar_step) do
      classroom.calendar.classroom_steps.detect { |step| Date.current.between?(step.start_at, step.end_at) }
    end

    def create_avaliation
      create(
        :avaliation,
        school_calendar: classroom.calendar.school_calendar,
        classroom: classroom,
        discipline: discipline,
        teacher_id: classroom.teacher_discipline_classrooms.first.teacher_id,
        test_date: Date.current
      )
    end
  end

  describe 'subtitles legend' do
    include_context 'avaliation on the current date'

    let(:base_legend) { 'Legendas: N - Não enturmado, D - Dispensado da avaliação ou disciplina' }

    def report_strings
      report = described_class.build(
        entity_configuration, classroom.year, school_calendar_step, [student], unity, classroom, test_setting
      )

      pdf_strings(report.render)
    end

    context 'without any marker' do
      it 'does not print the legend' do
        expect(report_strings.grep(/Legendas:/)).to be_empty
      end
    end

    context 'when the student is exempted from the discipline' do
      before do
        create(
          :student_enrollment_exempted_discipline,
          student_enrollment: student_enrollment,
          discipline: discipline,
          steps: school_calendar_step.to_number.to_s
        )
      end

      it 'prints the exempted marker and the legend' do
        expect(report_strings).to include('D', base_legend)
      end
    end

    context 'when the student is exempted from the avaliation' do
      before do
        avaliation = create_avaliation
        create(
          :avaliation_exemption,
          avaliation: avaliation,
          student: student,
          teacher_id: classroom.teacher_discipline_classrooms.first.teacher_id
        )
      end

      it 'prints the exempted marker and the legend' do
        expect(report_strings).to include('D', base_legend)
      end
    end

    context 'when the student is in active search' do
      before do
        create_avaliation
        create(:active_search, student_enrollment: student_enrollment, start_date: school_calendar_step.start_at)
      end

      it 'prints the active search marker and the legend' do
        expect(report_strings).to include('BA', "#{base_legend}, BA - Aluno em Busca Ativa")
      end
    end

    context 'when the student is in dependence' do
      before do
        create(:student_enrollment_dependence, student_enrollment: student_enrollment, discipline: discipline)
      end

      it 'prints the dependence marker and the legend' do
        expect(report_strings).to include('DP', "#{base_legend}, DP - Aluno cursando dependência")
      end

      context 'and the avaliation has a note for the student' do
        before do
          daily_note = create(:daily_note, avaliation: create_avaliation)
          create(:daily_note_student, daily_note: daily_note, student: student, note: 8)
        end

        it 'keeps the note and does not print the dependence marker' do
          strings = report_strings
          expected_note = ActionController::Base.helpers.number_with_precision(
            8, precision: test_setting.number_of_decimal_places
          )

          expect(strings).to include(expected_note)
          expect(strings).not_to include('DP')
          expect(strings.grep(/Legendas:/)).to be_empty
        end
      end
    end

    context 'when the discipline has a complementary exam' do
      let(:complementary_exam) do
        create(
          :complementary_exam,
          classroom: classroom,
          unity: unity,
          discipline: discipline,
          teacher_id: classroom.teacher_discipline_classrooms.first.teacher_id,
          recorded_at: Date.current
        )
      end

      context 'and the student has a score in it' do
        before do
          create(
            :complementary_exam_student,
            complementary_exam: complementary_exam,
            student: student,
            score: complementary_exam.maximum_score
          )
        end

        it 'prints the score of the complementary exam' do
          expected_score = ActionController::Base.helpers.number_with_precision(
            complementary_exam.maximum_score, precision: test_setting.number_of_decimal_places
          )

          expect(report_strings).to include(expected_score)
        end
      end

      context 'and the student is in active search at its date' do
        before do
          complementary_exam
          create(:active_search, student_enrollment: student_enrollment, start_date: school_calendar_step.start_at)
        end

        it 'prints the active search marker and the legend' do
          expect(report_strings).to include('BA', "#{base_legend}, BA - Aluno em Busca Ativa")
        end
      end
    end
  end

  describe 'score columns layout' do
    def build_report_with_scores(scores_count, score = '10,00', disciplines: [discipline])
      allow(described_class).to receive(:score_columns_count).and_return(scores_count)
      scores_by_discipline = disciplines.each_with_object({}) do |report_discipline, scores|
        scores[report_discipline.id] = Array.new(scores_count, score)
      end
      allow_any_instance_of(described_class).to receive(:scores_by_discipline)
        .and_return(scores_by_discipline)

      described_class.build(
        entity_configuration, classroom.year, school_calendar_step, [student], unity, classroom, test_setting
      )
    end

    def portrait_capacity
      described_class.new.score_columns_per_table(test_setting)
    end

    def landscape_capacity
      described_class.new(:landscape).score_columns_per_table(test_setting)
    end

    it 'renders the report when the scores do not fit in a single table' do
      expect { build_report_with_scores(45).render }.not_to raise_error
    end

    it 'keeps the portrait layout while the scores fit the table' do
      report = build_report_with_scores(portrait_capacity)
      strings = pdf_strings(report.render)

      expect(report.document.page.layout).to eq(:portrait)
      expect(strings.count('Informações gerais')).to eq(1)
      # A nota inteira em uma única string prova que a coluna não quebrou o valor.
      expect(strings.count('10,00')).to eq(portrait_capacity)
    end

    it 'switches to the landscape layout when the scores do not fit the portrait table' do
      report = build_report_with_scores(portrait_capacity + 1)
      strings = pdf_strings(report.render)

      expect(report.document.page.layout).to eq(:landscape)
      expect(strings.count('Informações gerais')).to eq(1)
      expect(strings.count('10,00')).to eq(portrait_capacity + 1)
      expect(strings.count('Nota')).to eq(portrait_capacity + 1)
    end

    context 'when the scores do not fit the landscape table either' do
      let(:scores_count) { 45 }

      # 45 notas viram três blocos iguais: um bloco com a sobra do each_slice (17 + 17 + 11)
      # esticaria as colunas Nota do último pela largura da folha.
      it 'splits the scores in blocks of the same size and keeps Faltas only in the last one' do
        report = build_report_with_scores(scores_count)
        strings = pdf_strings(report.render)

        expect(report.document.page.layout).to eq(:landscape)
        expect(strings).to include(
          'Informações gerais - notas 1 a 15',
          'Informações gerais - notas 16 a 30',
          'Informações gerais - notas 31 a 45'
        )
        expect(strings.count('Faltas')).to eq(1)
        expect(strings.count('10,00')).to eq(scores_count)
      end

      context 'when the scores exceed the landscape table by one' do
        let(:scores_count) { landscape_capacity + 1 }

        it 'divides the scores evenly between the two blocks' do
          strings = pdf_strings(build_report_with_scores(scores_count).render)
          half = (scores_count / 2.0).ceil

          expect(strings).to include(
            "Informações gerais - notas 1 a #{half}",
            "Informações gerais - notas #{half + 1} a #{scores_count}"
          )
        end
      end

      # 53 notas com a capacidade da paisagem viram quatro blocos: 14, 13, 13 e 13. Concentrar a
      # sobra no último bloco (14 + 14 + 14 + 11) deixaria as colunas de nota dele mais largas.
      context 'when the scores do not divide evenly between the blocks' do
        let(:scores_count) { 53 }

        it 'gives the extra scores to the first blocks' do
          strings = pdf_strings(build_report_with_scores(scores_count).render)

          expect(strings).to include(
            'Informações gerais - notas 1 a 14',
            'Informações gerais - notas 15 a 27',
            'Informações gerais - notas 28 a 40',
            'Informações gerais - notas 41 a 53'
          )
        end
      end

      # A continuação do bloco em outra página precisa repetir a linha de cabeçalho:
      # sem ela a coluna Faltas fica sem rótulo, colada na última nota.
      context 'when the block continues on the next page' do
        let!(:other_disciplines) { create_list(:discipline, 9) }
        let(:report_disciplines) { [discipline] + other_disciplines }

        it 'repeats the column header on the page where the block continues' do
          report = build_report_with_scores(27, disciplines: report_disciplines)
          pages = pdf_pages_strings(report.render)
          pages_with_scores = pages.select { |page| page.count('10,00').positive? }

          expect(pages_with_scores.size).to be > 1
          pages_with_scores.each { |page| expect(page).to include('Disciplina', 'Nota') }
        end
      end

      context 'and the student is exempted from the discipline' do
        include_context 'avaliation on the current date'

        before do
          create(
            :student_enrollment_exempted_discipline,
            student_enrollment: student_enrollment,
            discipline: discipline,
            steps: school_calendar_step.to_number.to_s
          )
        end

        it 'keeps the exempted marker and the legend' do
          strings = pdf_strings(build_report_with_scores(scores_count).render)

          expect(strings.count('D')).to eq(scores_count)
          expect(strings.count('Legendas: N - Não enturmado, D - Dispensado da avaliação ou disciplina')).to eq(1)
        end
      end
    end
  end

  describe '.score_columns_count' do
    include_context 'avaliation on the current date'

    it 'counts the availations of the step' do
      create_avaliation

      expect(described_class.score_columns_count(unity, classroom, school_calendar_step)).to eq(1)
    end

    it 'returns zero when the step has no avaliations' do
      expect(described_class.score_columns_count(unity, classroom, school_calendar_step)).to eq(0)
    end
  end

  describe '#score_without_note?' do
    subject(:report) { described_class.new }

    it 'returns true when the score is blank (empty string or nil)' do
      expect(report.send(:score_without_note?, '')).to eq(true)
      expect(report.send(:score_without_note?, nil)).to eq(true)
    end

    it 'returns true when the score is "N" (não enturmado)' do
      expect(report.send(:score_without_note?, 'N')).to eq(true)
    end

    it 'returns true when the score is "-" (sem nota lançada)' do
      expect(report.send(:score_without_note?, '-')).to eq(true)
    end

    it 'returns false for a numeric-formatted note (real score is preserved)' do
      expect(report.send(:score_without_note?, '8,0')).to eq(false)
    end

    it 'returns false for "D" — the dispensa marker is preserved, not replaced by DP' do
      expect(report.send(:score_without_note?, 'D')).to eq(false)
    end

    it 'returns false for "BA" — the busca ativa marker is preserved, not replaced by DP' do
      expect(report.send(:score_without_note?, 'BA')).to eq(false)
    end
  end

  describe '#student_in_dependence? + #dependence_discipline_ids' do
    let(:report) do
      r = described_class.new
      r.instance_variable_set(:@classroom, classroom)
      r.instance_variable_set(:@school_calendar_step, school_calendar_step)
      r
    end

    context 'when the student has no dependence registered' do
      it 'returns an empty list of dependence disciplines' do
        expect(report.send(:dependence_discipline_ids, student.id)).to eq([])
      end

      it 'returns false for any discipline' do
        expect(report.send(:student_in_dependence?, student.id, discipline.id)).to eq(false)
      end
    end

    context 'when the student has a dependence in the report classroom' do
      before do
        create(:student_enrollment_dependence, student_enrollment: student_enrollment, discipline: discipline)
      end

      it 'returns the dependence discipline id' do
        expect(report.send(:dependence_discipline_ids, student.id)).to contain_exactly(discipline.id)
      end

      it 'returns true for the dependence discipline' do
        expect(report.send(:student_in_dependence?, student.id, discipline.id)).to eq(true)
      end

      it 'returns false for an unrelated discipline' do
        other_discipline = create(:discipline)

        expect(report.send(:student_in_dependence?, student.id, other_discipline.id)).to eq(false)
      end
    end

    # Caso aluna ANA DA SILVA: aluno com mais de uma matrícula no ano —
    # uma regular + uma onde a dependência está registrada. O `student_enrollment` precisa
    # filtrar pela turma do relatório, senão pega a matrícula errada e não detecta a dependência.
    context 'when the student has another enrollment in a different classroom with dependence' do
      let!(:other_classroom) { create(:classroom, :with_classroom_semester_steps) }
      let!(:other_enrollment) { create(:student_enrollment, student: student) }

      before do
        classrooms_grade = create(:classrooms_grade, classroom: other_classroom)
        create(
          :student_enrollment_classroom,
          classrooms_grade: classrooms_grade,
          student_enrollment: other_enrollment
        )
        # Dependência registrada APENAS na matrícula da outra turma — não deve aparecer
        # quando o relatório é gerado para a turma corrente.
        create(:student_enrollment_dependence, student_enrollment: other_enrollment, discipline: discipline)
      end

      it 'does not pick the dependence from the unrelated classroom' do
        expect(report.send(:student_in_dependence?, student.id, discipline.id)).to eq(false)
      end
    end
  end
end
