require 'rails_helper'

RSpec.describe ApplicationController do
  context 'password verification' do
    application = ApplicationController.new

    it 'weak_password' do
      weak_password = 'admin12345'
      password = application.instance_eval { weak_password?(weak_password) }
      expect(password).to eq(true)
    end

    it 'strong_password' do
      strong_password = '$Admin12345'
      password = application.instance_eval { weak_password?(strong_password) }
      expect(password).to eq(false)
    end
  end

  context 'filter scope allowlist' do
    subject(:allowed) { ApplicationController.filter_scope_allowed?(scope, filter_name) }

    let(:scope) { LearningObjectivesAndSkill.all }

    context 'with a query scope of the model' do
      let(:filter_name) { 'by_step' }

      it { is_expected.to be true }
    end

    context 'with a scope of the model that does not use the by_ prefix' do
      let(:filter_name) { 'different_than' }
      let(:scope) { Classroom.all }

      it { is_expected.to be true }
    end

    context 'with the pagination scopes' do
      %w[page per].each do |pagination_scope|
        context "with #{pagination_scope}" do
          let(:filter_name) { pagination_scope }
          let(:scope) { LearningObjectivesAndSkill.page(1) }

          it { is_expected.to be true }
        end
      end
    end

    context 'with the content scope that does not use the by_ prefix' do
      let(:filter_name) { 'start_with_description' }
      let(:scope) { Content.all }

      it { is_expected.to be true }
    end

    context 'with the listing scope that does not use the by_ prefix' do
      let(:filter_name) { 'scheduled' }
      let(:scope) { instance_double(ActiveRecord::Relation, respond_to?: true) }

      it { is_expected.to be true }
    end

    %w[where order update_all delete_all destroy_all].each do |relation_method|
      context "with the relation method #{relation_method}" do
        let(:filter_name) { relation_method }

        it { is_expected.to be false }
      end
    end

    context 'with a by_ name the relation does not respond to' do
      let(:filter_name) { 'by_inexistent_scope' }

      it { is_expected.to be false }
    end

    context 'with a symbol name' do
      let(:filter_name) { :where }

      it { is_expected.to be false }
    end
  end

  context 'generic filter' do
    subject(:filtered) { ApplicationController.apply_filter_scopes(ApplicationController.new, scope, filters) }

    let(:scope) { LearningObjectivesAndSkill.all }

    # O literal fica escrito no spec de propósito: o handler JS do select2 usa o mesmo valor,
    # e é este exemplo que acusa se a constante mudar sem o front acompanhar.
    context 'with the select2 empty option' do
      let(:filters) { { 'by_step' => 'empty' } }

      it 'does not filter by it' do
        expect(filtered.to_sql).to eq(scope.to_sql)
      end
    end

    context 'with the select2 empty option and another filter' do
      let(:filters) { { 'by_step' => 'empty', 'by_grade' => 'first_year' } }

      it 'keeps applying the other filter' do
        expect(filtered.to_sql).to eq(scope.by_grade('first_year').to_sql)
      end
    end

    context 'with a regular value' do
      let(:filters) { { 'by_step' => 'child_school' } }

      it 'applies the filter' do
        expect(filtered.to_sql).to eq(scope.by_step('child_school').to_sql)
      end
    end
  end

  context 'text search' do
    subject(:searched) { ApplicationController.apply_text_search(ApplicationController.new, scope, 'term') }

    context 'with a model that does not define search' do
      let(:scope) { Content.all }

      it 'ignores the term' do
        expect(searched.to_sql).to eq(scope.to_sql)
      end
    end

    context 'with a model that defines search' do
      let(:scope) { Student.all }

      it 'searches and limits the result' do
        expect(searched.to_sql).to eq(Student.all.search('term').limit(10).to_sql)
      end
    end
  end

  context 'email validation for notifications' do
    application = ApplicationController.new

    it 'returns false for blank email' do
      result = application.instance_eval { valid_email_for_notification?('') }
      expect(result).to eq(false)
    end

    it 'returns false for nil email' do
      result = application.instance_eval { valid_email_for_notification?(nil) }
      expect(result).to eq(false)
    end

    it 'returns false for @ambiente.portabilis email' do
      result = application.instance_eval { valid_email_for_notification?('test@ambiente.portabilis') }
      expect(result).to eq(false)
    end

    it 'returns true for valid email' do
      result = application.instance_eval { valid_email_for_notification?('user@example.com') }
      expect(result).to eq(true)
    end
  end
end
