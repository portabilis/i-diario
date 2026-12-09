require 'rails_helper'

RSpec.describe IeducarApiExamPosting, :type => :model do
  context "Associations" do
    it { should belong_to :ieducar_api_configuration }
    it { should belong_to :school_calendar_step }
    it { should belong_to :author }
    it { should belong_to :classroom }
  end

  describe 'automatic postings' do
    it 'requires a classroom' do
      posting = build(:ieducar_api_exam_posting, automatic: true, classroom: nil)

      expect(posting).not_to be_valid
      expect(posting.errors[:classroom]).to be_present
    end

    it 'accepts a manual posting without a classroom' do
      expect(build(:ieducar_api_exam_posting, automatic: false, classroom: nil)).to be_valid
    end
  end

  describe 'scopes' do
    let!(:manual_posting) { create(:ieducar_api_exam_posting, automatic: false) }
    let!(:automatic_posting) { create(:ieducar_api_exam_posting, automatic: true, classroom: create(:classroom)) }

    it '.automatic returns only the postings triggered by the frequency registration' do
      expect(described_class.automatic).to contain_exactly(automatic_posting)
    end

    it '.manual returns only the postings triggered from the screen' do
      expect(described_class.manual).to contain_exactly(manual_posting)
    end
  end

  context "Validations" do
    it { should validate_presence_of :ieducar_api_configuration }
    it { should validate_presence_of :school_calendar_step }
  end

  describe "#add_error!" do
    it "saves the respective error" do
      subject = create(:ieducar_api_exam_posting)

      message = 'Erro qualquer'
      full_error_message = 'Exception X'

      subject.add_error!(message, full_error_message)

      expect(subject.full_error_message).to eq full_error_message
      expect(subject.error_message).to eq message
    end
  end

  describe "#mark_as_completed!" do
    it "should mark synchronization as completed" do
      subject = create(:ieducar_api_exam_posting, status: ApiSynchronizationStatus::STARTED)

      subject.mark_as_completed! 'Envio concluído'

      subject.reload
      expect(subject.status).to eq ApiSynchronizationStatus::COMPLETED
      expect(subject.message).to eq 'Envio concluído'
    end
  end
end
