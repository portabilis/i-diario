require 'rails_helper'

RSpec.describe User, type: :model do
  context 'associations' do
    it { expect(subject).to belong_to(:current_user_role).class_name('UserRole') }

    it { expect(subject).to have_many(:logins) }
    it { expect(subject).to have_many(:synchronizations) }
    it { expect(subject).to have_many(:user_roles) }
    it { expect(subject).to have_and_belong_to_many(:students) }
    it { expect(subject).to have_many(:system_notification_targets) }
    it { expect(subject).to have_many(:system_notifications) }
    it { expect(subject).to have_many(:unread_notifications) }
    
    describe 'system_notifications association optimization' do
      it 'loads system_notifications without includes optimization but maintains functionality' do
        user = create(:user)
        expect(user.system_notifications).to be_an(ActiveRecord::Relation)
      end
      
      it 'maintains unread_notifications functionality after include removal' do
        user = create(:user)
        expect(user.unread_notifications).to be_an(ActiveRecord::Relation)
      end
      
      it 'does not break when accessing through association' do
        user = create(:user)
        expect(user.system_notifications.count).to eq(0)
      end
    end
  end

  context 'validations' do
    it { expect(subject).to_not validate_presence_of(:student) }

    it { expect(subject).to allow_value('').for(:phone) }
    it { expect(subject).to allow_value('(33) 33445566').for(:phone) }
    it { expect(subject).to allow_value('(33) 334445556').for(:phone) }
    it { expect(subject).to_not allow_value('(33) 3344-5565').for(:phone) }
    it { expect(subject).to_not allow_value('(33) 3344-556').for(:phone) }
    it { expect(subject).to_not allow_value('(33) 3344556').for(:phone) }

    it { expect(subject).to allow_value(nil).for(:cpf) }
    it { expect(subject).to allow_value('531.880.033-58').for(:cpf) }
    it { expect(subject).to_not allow_value('531.880.033-5').for(:cpf) }
    it { expect(subject).to_not allow_value('531.880.033-587').for(:cpf) }

    it { expect(subject).to allow_value('admin@example.com').for(:email) }
    it { expect(subject).to_not allow_value('admin@examplecom', 'adminexample.com').for(:email).with_message('use apenas letras (a-z), números e pontos.') }

    context 'when without email and without cpf' do
      it 'should require email or cpf' do
        subject.email = nil
        subject.cpf = nil

        subject.valid?

        expect(subject.errors[:base]).to include('Necessário informar e-mail ou CPF')
      end
    end

    context 'when with email and without cpf' do
      it 'should not require email or cpf' do
        subject.email = 'user@example.com'
        subject.cpf = nil

        subject.valid?

        expect(subject.errors[:base]).not_to include('Necessário informar e-mail ou CPF')
      end
    end

    context 'when without email and with cpf' do
      it 'should not require email or cpf' do
        subject.email = nil
        subject.cpf = Faker::CPF.pretty

        subject.valid?

        expect(subject.errors[:base]).not_to include('Necessário informar e-mail ou CPF')
      end
    end
  end

  describe '#authorize_email_and_sms' do
    it 'have false as default value' do
      expect(subject.authorize_email_and_sms).to eq(false)
    end
  end

  describe '#update_tracked_fields!' do
    it 'for every login it will log the user ip' do
      user = create(:user)
      request = double(remote_ip: '10.0.0.7').as_null_object

      expect { user.update_tracked_fields!(request) }.to change { user.logins.count }.by(1)
      expect(user.logins.last.sign_in_ip).to eq('10.0.0.7')
    end
  end

  describe '#build_permissions!' do
    let(:user) { create(:user) }
    let(:feature) { Features.list.first }

    it 'creates a denied permission for each missing feature' do
      user.build_permissions!

      expect(user.permissions.map(&:feature)).to match_array(Features.list)
      expect(user.permissions.map(&:permission).uniq).to eq([Permissions::DENIED])
    end

    it 'does not duplicate an existing permission' do
      UserPermission.create!(user_id: user.id, feature: feature, permission: Permissions::CHANGE)

      user.build_permissions!
      user.build_permissions!

      permissions = UserPermission.where(user_id: user.id, feature: feature)

      expect(permissions.count).to eq(1)
      expect(permissions.first.permission).to eq(Permissions::CHANGE)
    end
  end

  describe '#build_permissions! when another request creates the same permission first' do
    let(:user) { create(:user) }
    let(:feature) { Features.list.first }

    before do
      # A outra requisição grava a permissão depois que esta já leu a associação: a consulta do
      # find_or_create_by não enxerga a linha e o INSERT esbarra no índice único (user_id, feature).
      user.permissions.to_a
      UserPermission.create!(user_id: user.id, feature: feature, permission: Permissions::CHANGE)

      allow(user.permissions).to receive(:find_by).and_wrap_original do |original, *args|
        args.first == { feature: feature } ? nil : original.call(*args)
      end
    end

    it 'does not raise' do
      expect { user.build_permissions! }.not_to raise_error
    end

    it 'keeps the permission created by the other request' do
      user.build_permissions!

      permissions = UserPermission.where(user_id: user.id, feature: feature)

      expect(permissions.count).to eq(1)
      expect(permissions.first.permission).to eq(Permissions::CHANGE)
    end

    it 'loads every feature, including the one created by the other request' do
      user.build_permissions!

      expect(user.permissions.map(&:feature)).to match_array(Features.list)
    end
  end

  describe '#to_s' do
    context 'without name' do
      before do
        subject.first_name = ''
        subject.email = 'foo@bar.com'
      end

      it 'returns the email' do
        expect(subject.to_s).to eql('foo@bar.com')
      end
    end

    context 'with name' do
      before do
        subject.first_name = 'Foo'
        subject.last_name = 'Bar'
      end

      it 'returns the name' do
        expect(subject.to_s).to eql('Foo Bar')
      end
    end
  end

  describe '#active_for_authentication?' do
    it 'can not authenticate if status is pending' do
      subject.status = UserStatus::PENDING

      expect(subject).to_not be_active_for_authentication
    end

    it 'can authenticate if status is active' do
      subject.status = UserStatus::ACTIVE

      expect(subject).to be_active_for_authentication
    end
  end

  describe '#set_current_user_role!' do
    subject { create(:user) }

    it 'updates the #current_user_role_id' do
      user_role = create(:user_role)
      subject.user_roles << user_role

      expect {
        subject.set_current_user_role!(user_role.id)
      }.to change { subject.current_user_role_id }.from(nil).to(user_role.id)
    end
  end

  describe '#first_access?' do
    context 'when default email domain and created_at before last_password_change' do
      subject do
        create(:user, created_at: '2017-02-28',
        last_password_change: Date.today,
        email: 'user@ambiente.portabilis.com.br')
      end

      it 'returns false' do
        expect(subject.first_access?).to be_falsey
      end
    end

    context 'when last_password_change and created_at with same date' do
      subject do
        create(:user, created_at: Date.today, last_password_change: Date.today)
      end

      it 'returns false' do
        expect(subject.first_access?).to be_falsey
      end
    end

    context 'when last_password_change and created_at with same date and default email domain' do
      subject do
        create(:user, created_at: Date.today,
               last_password_change: Date.today,
               email: 'user@ambiente.portabilis.com.br')
      end

      it 'returns false' do
        expect(subject.first_access?).to be_truthy
      end
    end
  end

  describe '#latest_system_notifications' do
    let(:user) { create(:user) }
    let(:other_user) { create(:user) }

    it 'returns the ten most recent notifications targeted at the user, newest first' do
      notifications = Array.new(11) do |index|
        create(:system_notification, created_at: (11 - index).minutes.ago)
      end
      notifications.each do |notification|
        create(:system_notification_target, system_notification: notification, user: user)
      end

      newer_notification = create(:system_notification, created_at: Time.current)
      create(:system_notification_target, system_notification: newer_notification, user: other_user)

      expect(user.latest_system_notifications.to_a).to eq(notifications.last(10).reverse)
    end

    it 'returns no notifications when the user has no targets' do
      expect(create(:user).latest_system_notifications).to be_empty
    end
  end
end
