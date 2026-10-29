require 'rails_helper'

RSpec.describe SystemNotificationTarget, :type => :model do
  context "Validations" do
    it { should validate_presence_of :system_notification }
    it { should validate_presence_of :user }
  end

  describe ".read!" do
    it "marks as read only the unread targets in the current scope" do
      user = create(:user)
      unread = create(:system_notification_target, user: user)
      already_read = create(:system_notification_target, user: user, read: true)
      other_user_unread = create(:system_notification_target)

      expect(user.system_notification_targets.read!).to eq(1)

      expect(unread.reload.read).to be(true)
      expect(already_read.reload.read).to be(true)
      expect(other_user_unread.reload.read).to be(false)
    end
  end
end
