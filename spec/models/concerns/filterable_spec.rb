# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Filterable, type: :model do
  let!(:user) { create(:user) }
  let!(:other_user) { create(:user) }

  describe '.filter_from_params' do
    it 'ignores the select2 empty option instead of filtering by it' do
      expect(User.filter_from_params(status: 'empty')).to include(user, other_user)
    end

    it 'keeps applying the other filters sent with the empty option' do
      expect(User.filter_from_params(status: 'empty', email: user.email)).to contain_exactly(user)
    end
  end
end
