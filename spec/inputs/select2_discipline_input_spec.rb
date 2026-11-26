require 'rails_helper'

RSpec.describe Select2DisciplineInput, type: :view do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  around(:each) { |example| entity.using_connection { example.run } }

  let(:knowledge_area) { create(:knowledge_area, group_descriptors: true) }
  let(:grouper_discipline) do
    create(
      :discipline,
      knowledge_area: knowledge_area,
      grouper: true,
      descriptor: false,
      api_code: "grouper:#{knowledge_area.id}"
    )
  end
  let(:real_discipline) { create(:discipline, knowledge_area: knowledge_area, descriptor: true) }
  let(:discipline_of_another_classroom) do
    create(:discipline, knowledge_area: knowledge_area, descriptor: true)
  end
  let(:teacher) { create(:teacher) }
  let(:classroom) { create(:classroom, :score_type_numeric_and_concept_create_rule) }
  let(:other_classroom) { create(:classroom) }
  let(:user) do
    create(
      :user,
      :with_user_role_teacher,
      admin: false,
      teacher: teacher,
      current_classroom_id: classroom.id,
      current_discipline_id: grouper_discipline.id
    )
  end

  before do
    create(:teacher_discipline_classroom,
           teacher: teacher, discipline: grouper_discipline, classroom: classroom)
    create(:teacher_discipline_classroom,
           teacher: teacher, discipline: real_discipline, classroom: classroom)
    create(:teacher_discipline_classroom,
           teacher: teacher, discipline: discipline_of_another_classroom, classroom: other_classroom)
  end

  def rendered_input(**options)
    builder = SimpleForm::FormBuilder.new(:avaliation, options[:record] || Avaliation.new, view, {})

    Nokogiri::HTML(
      builder.input(:discipline_id, as: :select2_discipline, user: user, **options)
    ).at_css('input')
  end

  def selected_elements(input)
    JSON.parse(input['data-elements']).reject { |element| element['id'] == Select2Input::EMPTY_ELEMENT_ID }
  end

  it 'offers the real disciplines of the area linked to the teacher in the classroom' do
    input = rendered_input(without_grouper: true)

    expect(selected_elements(input).map { |element| element['text'] }).to eq([real_discipline.description])
  end

  it 'does not lock the field on the profile discipline' do
    input = rendered_input(without_grouper: true)

    expect(input['readonly']).to be_nil
  end

  it 'keeps the field locked on the grouper without the without_grouper option' do
    input = rendered_input

    expect(selected_elements(input).map { |element| element['id'] }).to eq([grouper_discipline.id])
    expect(input['readonly']).to eq('readonly')
  end

  context 'with a record saved on a real discipline of the area' do
    let(:record) do
      build_stubbed(:avaliation,
                    classroom: classroom, discipline: real_discipline, teacher_id: teacher.id)
    end

    it 'labels the field with the name of the discipline of the record' do
      input = rendered_input(record: record, without_grouper: true)

      expect(selected_elements(input).map { |element| element['text'] }).to eq([real_discipline.description])
    end

    it 'keeps the field locked on the discipline of the record' do
      input = rendered_input(record: record, without_grouper: true)

      expect(input['readonly']).to eq('readonly')
      expect(input['value']).to eq(real_discipline.id.to_s)
    end
  end
end
