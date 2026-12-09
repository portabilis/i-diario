require 'rails_helper'

# Renderiza o formulário do PEID (wizard de 6 seções) sem o layout, garantindo que o ERB
# não estoura. Serve de rede para os refactors das views (evita quebra silenciosa, já que
# specs de controller não renderizam as views).
RSpec.describe 'individualized_educational_plans/_form', type: :view do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around(:each) { |example| entity.using_connection { example.run } }

  def assign_form_options(plan)
    assign(:individualized_educational_plan, plan)
    assign(:students, Student.where(id: plan.student_id))
    assign(:aee_teachers, Teacher.none)
    assign(:disciplines, Discipline.where(id: plan.iep_curricular_plannings.map(&:discipline_id).compact))
    assign(:knowledge_areas, KnowledgeArea.none)
    assign(:iep_options_by_kind, IepOption.enabled.ordered.group_by(&:kind))
  end

  def textarea_placeholders
    Nokogiri::HTML.fragment(rendered).css('textarea').map { |field| field['placeholder'] }.compact
  end

  it 'renders the wizard of a new plan without raising' do
    plan = build(:individualized_educational_plan)
    3.times { plan.iep_review_dates.build }
    assign_form_options(plan)

    expect { render partial: 'individualized_educational_plans/form' }.not_to raise_error
    expect(rendered).to include('id="pei-wizard"')
    expect(rendered).not_to include('translation_missing')
  end

  it 'renders an existing plan with sections 4 and 5 filled without raising' do
    plan = create(:individualized_educational_plan)
    review = create(:iep_review_date, iep: plan)
    create(:iep_curricular_planning, iep: plan, iep_review_date: review, long_term_goal: 'Meta')
    create(:iep_periodic_evaluation, iep: plan, iep_review_date: review, period_report: 'Parecer')
    assign_form_options(plan.reload)

    expect { render partial: 'individualized_educational_plans/form' }.not_to raise_error
    expect(rendered).to include('iep-component-panel')
    expect(rendered).not_to include('translation_missing')
  end

  # Tri-state de medicação: as 3 opções (em branco/Sim/Não) selecionáveis na edição. Passar
  # :disabled junto da collection desabilitaria a OPTION de value correspondente — é a regressão
  # que a asserção de "nenhuma option disabled" pega.
  it 'renders the medication select with the three states selectable and the stored answer chosen' do
    plan = build(:individualized_educational_plan, uses_medication: false)
    3.times { plan.iep_review_dates.build }
    assign_form_options(plan)

    render partial: 'individualized_educational_plans/form'

    select_html = rendered[%r{<select[^>]*uses_medication[^>]*>.*?</select>}m]
    expect(select_html).to include('<option value=""></option>')
    expect(select_html).to include('<option value="true">Sim</option>')
    expect(select_html).to include('<option selected="selected" value="false">Não</option>')
    expect(select_html).not_to include('disabled')
  end

  def medications_block
    Nokogiri::HTML.fragment(rendered).at_css('#iep-medications-block')
  end

  it 'hides the medication list unless the answer is "yes"' do
    plan = build(:individualized_educational_plan, uses_medication: false)
    assign_form_options(plan)

    render partial: 'individualized_educational_plans/form'

    expect(medications_block['class']).to include('hidden')
    expect(medications_block.at_css('.iep-add-medication')).to be_present
  end

  it 'renders one row per medication, in order, with the remove button' do
    plan = create(:individualized_educational_plan, uses_medication: true,
                                                    iep_medications_attributes: [{ name: 'Metilfenidato' },
                                                                                 { name: 'Risperidona' }])
    assign_form_options(plan.reload)

    render partial: 'individualized_educational_plans/form'

    rows = medications_block.css('.iep-medication-row')
    expect(medications_block['class']).not_to include('hidden')
    expect(rows.map { |row| row.at_css('input[name$="[name]"]')['value'] }).to eq(%w[Metilfenidato Risperidona])
    expect(rows.map { |row| row.at_css('.remove_fields') }).to all(be_present)
    expect(rendered).not_to include('translation_missing')
  end

  it 'shows the filling instructions as placeholders while editing' do
    plan = build(:individualized_educational_plan)
    3.times { plan.iep_review_dates.build }
    assign_form_options(plan)

    render partial: 'individualized_educational_plans/form'

    expect(textarea_placeholders)
      .to include(I18n.t('individualized_educational_plans.section_characterization.characterization_placeholder'))
  end

  # Modo leitura (view_only): mesmo formulário, sem controles de edição.
  def wizard
    Nokogiri::HTML.fragment(rendered).at_css('#pei-wizard')
  end

  describe 'draft autosave' do
    it 'turns the autosave on while editing and offers the shortcut to section 1 without review dates' do
      plan = create(:individualized_educational_plan)
      assign_form_options(plan)

      render partial: 'individualized_educational_plans/form'

      expect(wizard['data-autosave']).to eq('on')
      expect(wizard['data-draft-unavailable']).to eq('off')
      expect(wizard.at_css('.iep-locked-notice')).to be_present
      expect(wizard.at_css('.iep-save-error .iep-save-error-text')).to be_present
      expect(wizard.css('#pei-step-4 .iep-go-to-identification').size).to eq(1)
      expect(rendered).to include(I18n.t('individualized_educational_plans.form.no_reviews_hint'))
    end

    it 'flags the draft as unavailable and warns when it does not apply to the student' do
      plan = build(:individualized_educational_plan)
      assign_form_options(plan)
      assign(:draft_unavailable, true)

      render partial: 'individualized_educational_plans/form'

      expect(wizard['data-autosave']).to eq('on')
      expect(wizard['data-draft-unavailable']).to eq('on')
      expect(wizard.at_css('.iep-no-draft-notice')['style']).not_to include('display: none')
    end

    # O professor não altera a seção 1: o atalho para ela não faz sentido no escopo de componente.
    it 'hides the shortcut to section 1 for a teacher restricted to the own components' do
      plan = create(:individualized_educational_plan)
      assign_form_options(plan)
      assign(:editable_component_scope, double(owns_line?: false))

      render partial: 'individualized_educational_plans/form'

      expect(wizard.css('#pei-step-4 .iep-go-to-identification')).to be_empty
    end

    it 'turns the autosave off in view_only mode' do
      plan = create(:individualized_educational_plan)
      assign_form_options(plan)

      render partial: 'individualized_educational_plans/form', locals: { view_only: true }

      expect(wizard['data-autosave']).to eq('off')
      expect(wizard.at_css('.iep-locked-notice')).to be_nil
      expect(wizard.at_css('.iep-save-error')).to be_nil
      expect(rendered).not_to include('iep-save-status-text')
    end
  end

  context 'in view_only mode' do
    it 'renders read-only without edit controls and blocks submit' do
      plan = create(:individualized_educational_plan)
      review = create(:iep_review_date, iep: plan)
      create(:iep_curricular_planning, iep: plan, iep_review_date: review, long_term_goal: 'Meta')
      assign_form_options(plan.reload)

      expect do
        render partial: 'individualized_educational_plans/form', locals: { view_only: true }
      end.not_to raise_error

      expect(rendered).to include('id="pei-wizard"')
      expect(rendered).not_to include('translation_missing')
      # Bloqueia submit e não exibe os controles de edição/finalização.
      expect(rendered).to include('onsubmit="return false;"')
      expect(rendered).not_to include('pei-wizard-finish')
      expect(rendered).not_to include('iep-finalize-modal')
      expect(rendered).not_to include('iep-add-component')
      # Em leitura o select de medicação inteiro fica desabilitado (o submit já é bloqueado).
      expect(rendered[%r{<select[^>]*uses_medication[^>]*>}]).to include('disabled')
    end

    it 'hides the medications of a plan answered "no"' do
      plan = create(:individualized_educational_plan, uses_medication: false)
      create(:iep_medication, iep: plan)
      assign_form_options(plan.reload)

      render partial: 'individualized_educational_plans/form', locals: { view_only: true }

      expect(medications_block['class']).to include('hidden')
    end

    it 'lists the medications read-only, without add or remove buttons' do
      plan = create(:individualized_educational_plan, uses_medication: true,
                                                      iep_medications_attributes: [{ name: 'Metilfenidato' }])
      assign_form_options(plan.reload)

      render partial: 'individualized_educational_plans/form', locals: { view_only: true }

      expect(medications_block.at_css('input[name$="[name]"]')['readonly']).to be_present
      expect(medications_block.at_css('.remove_fields, .iep-add-medication')).to be_nil
      expect(rendered).not_to include('iep-medications-discard-modal')
    end

    # Placeholder é instrução de preenchimento: em leitura passaria por resposta do usuário.
    it 'drops the placeholders so an unfilled field shows as empty' do
      plan = create(:individualized_educational_plan)
      assign_form_options(plan.reload)

      render partial: 'individualized_educational_plans/form', locals: { view_only: true }

      expect(textarea_placeholders).to be_empty
    end
  end

  # Tela de versão publicada: o MESMO form é alimentado pelo Result do restorer — plano NÃO salvo,
  # ids sintéticos e coleções como Array. Combinação que só a versão exercita.
  context 'rendering a restored version snapshot' do
    let(:content) do
      {
        'identification' => {
          'student_name' => 'Aluno Congelado', 'guardians' => nil, 'guardians_unavailable' => true,
          'year' => 2026, 'review_dates' => ['2026-04-01']
        },
        'characterization' => { 'characterization' => 'Perfil congelado',
                                'communication_profile' => ['Comunicação verbal'] },
        'curricular_plannings' => [
          { 'review_number' => 1, 'component_type' => 'discipline',
            'component_name' => 'Matemática', 'long_term_goal' => 'Meta congelada',
            'instructional_accommodations' => ['Materiais concretos'],
            'environmental_accommodations' => [], 'assessment_accommodations' => [] }
        ]
      }
    end

    before do
      restored = IndividualizedEducationalPlanSnapshotRestorer.restore(content)
      assign(:individualized_educational_plan, restored.plan)
      assign(:students, restored.students)
      assign(:aee_teachers, restored.aee_teachers)
      assign(:iep_options_by_kind, restored.iep_options_by_kind)
      assign(:disciplines, [])
      assign(:knowledge_areas, [])
    end

    it 'renders the reconstructed version and shows the frozen values with student fetch off' do
      expect do
        render partial: 'individualized_educational_plans/form',
               locals: { view_only: true, student_fetch: false }
      end.not_to raise_error

      expect(rendered).to include('Aluno Congelado')
      expect(rendered).to include('Perfil congelado')
      expect(rendered).to include('Meta congelada')
      expect(rendered).to include('data-student-fetch="off"')
      expect(rendered).not_to include('translation_missing')
    end

    # O plano da versão é um stand-in sem id: sem o local, o data attribute sai vazio e a tela
    # deixa de buscar os laudos — que, ao contrário do resto, não são congelados no snapshot.
    it 'carries the id of the origin plan so the medical reports are still fetched' do
      render partial: 'individualized_educational_plans/form',
             locals: { view_only: true, student_fetch: false, medical_reports_plan_id: 42 }

      expect(rendered).to include('data-medical-reports-plan-id="42"')
    end

    it 'shows the guardians-unavailable warning frozen from the snapshot (not hidden)' do
      render partial: 'individualized_educational_plans/form',
             locals: { view_only: true, student_fetch: false }

      # A flag congelada como indisponível → o aviso é renderizado sem display:none pelo servidor.
      expect(rendered).not_to match(/iep-guardians-warning"[^>]*display: none/)
    end
  end

  describe 'skills of sections 4 and 5' do
    let(:plan) { create(:individualized_educational_plan) }
    let(:review) { create(:iep_review_date, iep: plan) }
    let(:planning) do
      create(:iep_curricular_planning, iep: plan, iep_review_date: review, stage_objectives: 'Objetivos')
    end

    before do
      create(:iep_planned_skill, iep_curricular_planning: planning, description: 'Planejada', position: 1)
    end

    it 'renders the planned skills list in section 4 with the add field, pencil and trash' do
      assign_form_options(plan.reload)

      render partial: 'individualized_educational_plans/form'

      section4 = Nokogiri::HTML.fragment(rendered).at_css('#pei-step-4')
      item = section4.at_css('.iep-skill-list li.iep-skill-item')
      expect(item.at_css('.iep-skill-text').text).to eq('Planejada')
      expect(item.at_css("input[name$='[iep_planned_skills_attributes][0][description]']")['value']).to eq('Planejada')
      expect(item.at_css('.iep-skill-edit')).to be_present
      expect(item.at_css('.remove_fields')).to be_present
      expect(section4.at_css('.iep-skill-add')['name']).to be_nil
      expect(section4.at_css('.iep-skill-template .iep-skill-add-line')).to be_present
    end

    it 'renders the mirrored section 5 line with the skills table, the status radios and the planning reference' do
      IndividualizedEducationalPlanEvaluationMirror.apply(plan.reload)
      assign_form_options(plan)

      render partial: 'individualized_educational_plans/form'

      section5 = Nokogiri::HTML.fragment(rendered).at_css('#pei-step-5')
      panel = section5.at_css('.iep-component-panel')
      expect(panel.at_css('legend .remove_fields')).to be_nil
      row = panel.at_css('tr.iep-skill-item')
      expect(row.at_css('.iep-skill-text').text).to eq('Planejada')
      expect(row.css("input[name$='[status]']").map { |field| [field['type'], field['value']] })
        .to eq([['hidden', '']] + IepSkillStatuses.list.map { |status| ['radio', status] })
      expect(row.at_css('.iep-skill-badge-pending')).to be_present
      # Habilidade ainda planejada: a lixeira dispensa (hidden) em vez de apagar (cocoon).
      expect(row.at_css('.iep-skill-dismiss')).to be_present
      expect(row.at_css("input.iep-skill-dismissed[name$='[dismissed]']")['value']).to eq('0')
      expect(row.at_css('.remove_fields')).to be_nil
      reference = panel.at_css('.iep-planning-reference')
      expect(reference.text).to include('Objetivos')
      expect(reference.at_css('textarea')).to be_nil
      # Um recolhível por campo, fechado por padrão, com a seta para a direita; só o campo preenchido sai.
      expect(reference.css('.iep-planning-field-toggle').map { |toggle| toggle.text.strip })
        .to eq(['Objetivos da etapa'])
      expect(reference.at_css('.iep-planning-field-toggle .fa')['class']).to include('fa-caret-right')
      expect(reference.at_css('.iep-planning-field-body')['class'].split).not_to include('in')
      # Chave negativa da linha espelhada: o sinal vira letra, senão o id colide com o da linha de id 1.
      expect(reference.at_css('.iep-planning-field-toggle')['data-target']).to eq('#iep-planning-reference-n1-stage-objectives')
      expect(reference.at_css('#iep-planning-reference-n1-stage-objectives').text).to include('Objetivos')
    end

    # Para o professor, a linha espelhada de outro componente sai sem nenhum input de habilidade:
    # um hidden ou um rádio habilitado mudaria a assinatura da linha, o rascunho enviaria a linha
    # nova alheia e o escopo do professor responderia 403.
    it 'renders the mirrored line of another teacher component without any skill input' do
      other_teacher_scope = instance_double(IndividualizedEducationalPlanTeacherComponentPermission,
                                            owns_line?: false)
      IndividualizedEducationalPlanEvaluationMirror.apply(plan.reload)
      assign_form_options(plan)
      assign(:editable_component_scope, other_teacher_scope)

      render partial: 'individualized_educational_plans/form'

      panel = Nokogiri::HTML.fragment(rendered).at_css('#pei-step-5 .iep-component-panel')
      expect(panel.css('.iep-skill-list input, .iep-skill-list .remove_fields')).to be_empty
      expect(panel.css('.iep-skill-add-line')).to be_empty
      expect(panel.at_css('tr.iep-skill-item .iep-skill-text').text).to eq('Planejada')
      expect(panel.css('textarea').map { |field| field['readonly'] }).to all(be_present)
    end

    # A associação vem na ordem do banco e, na seção 5, a linha espelhada chega depois das gravadas:
    # as duas seções ordenam as linhas (e as pills) pelo nome do componente, como o PDF.
    it 'orders the component lines of sections 4 and 5 alphabetically, mirrored lines included' do
      sciences = create(:discipline, description: 'Ciências')
      arts = create(:discipline, description: 'Artes')
      create(:iep_curricular_planning, iep: plan, iep_review_date: review, discipline: sciences, long_term_goal: 'Meta')
      planning.update!(discipline: arts)
      create(:iep_periodic_evaluation, iep: plan, iep_review_date: review, discipline: sciences, period_report: 'Parecer')
      IndividualizedEducationalPlanEvaluationMirror.apply(plan.reload)
      assign_form_options(plan)

      render partial: 'individualized_educational_plans/form'

      document = Nokogiri::HTML.fragment(rendered)
      %w[pei-step-4 pei-step-5].each do |step|
        pills = document.css("##{step} .iep-component-pills a").map { |pill| pill.text.strip }
        titles = document.css("##{step} .iep-component-panel .iep-component-title").map { |title| title.text.strip }
        expect(pills).to eq(%w[Artes Ciências])
        expect(titles).to eq(%w[Artes Ciências])
      end
    end

    it 'renders the skills read only, without inputs, in the view only mode' do
      evaluation = create(:iep_periodic_evaluation, iep: plan, iep_review_date: review, discipline: planning.discipline)
      create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation, description: 'Avaliada',
                                    status: IepSkillStatuses::NOT_ACQUIRED)
      assign_form_options(plan.reload)

      render partial: 'individualized_educational_plans/form', locals: { view_only: true }

      document = Nokogiri::HTML.fragment(rendered)
      expect(document.css('#pei-step-4 .iep-skill-list input, #pei-step-5 .iep-skill-list input')).to be_empty
      expect(document.css('#pei-step-4 .iep-skill-list .remove_fields')).to be_empty
      expect(document.css('#pei-step-5 .iep-skill-list .remove_fields')).to be_empty
      row = document.at_css('#pei-step-5 tr.iep-skill-item')
      expect(row.at_css('.iep-skill-text').text).to eq('Avaliada')
      expect(row.css('td')[3].at_css('.fa-check')).to be_present
    end
  end
end
