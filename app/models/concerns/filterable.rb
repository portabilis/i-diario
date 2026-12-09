module Filterable
  extend ActiveSupport::Concern

  module ClassMethods
    def filter_from_params(filtering_params)
      results = self.where(nil)
      filtering_params.each do |key, value|
        # 'empty' é o id da opção em branco que os select2 inserem; escolhê-la equivale a não filtrar
        next if value.blank? || value == Select2Input::EMPTY_ELEMENT_ID

        results = results.public_send(key, value)
      end
      results
    end
  end
end
