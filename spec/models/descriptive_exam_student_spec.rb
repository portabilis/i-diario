# encoding: utf-8
require 'rails_helper'

RSpec.describe DescriptiveExamStudent, type: :model do
  describe "associations" do
    it { should belong_to :descriptive_exam }
    it { should belong_to :student }
  end

  describe "validations" do
    it { should validate_presence_of :student }
    it { should validate_presence_of :descriptive_exam }
  end

  describe '#student_including_discarded' do
    let(:descriptive_exam_student) do
      create(:descriptive_exam_student, descriptive_exam: create(:descriptive_exam, :with_teacher_discipline_classroom))
    end
    let(:student) { descriptive_exam_student.student }

    it 'returns the student while it is kept' do
      expect(descriptive_exam_student.student_including_discarded).to eq(student)
    end

    it 'returns the student after it is discarded' do
      student.discard

      expect(descriptive_exam_student.reload.student_including_discarded).to eq(student)
    end
  end
end
