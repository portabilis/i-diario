require 'rails_helper'

RSpec.describe PedagogicalTrackingsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }
  # A tela só abre a partir de 2020 (before_action minimum_year); o ambiente de teste
  # roda com a data congelada em um ano anterior.
  let(:year) { 2026 }
  let(:first_day) { Date.new(year, 2, 1) }
  let(:last_day) { Date.new(year, 12, 15) }
  let(:school_calendar) { instance_double(SchoolCalendar, first_day: first_day, last_day: last_day) }
  let(:calculator) { instance_double(PedagogicalTrackingCalculator, calculate_teachers_data: []) }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    allow(controller).to receive(:current_user_school_year).and_return(year)
    allow(controller).to receive(:current_school_calendar).and_return(school_calendar)
    allow(PedagogicalTrackingCalculator).to receive(:new).and_return(calculator)
    request.env['REQUEST_PATH'] = ''
  end

  # A data do modal de professores vem do campo de texto do filtro. Sem saneamento no
  # controller, uma data inexistente derruba a requisição em vez de usar o período padrão.
  describe 'GET #teachers' do
    context 'when the informed dates do not exist' do
      it 'falls back to the school calendar dates' do
        get :teachers, params: { locale: 'pt-BR', format: :json, start_date: '31/06/2026', end_date: 'invalid' }

        expect(response).to have_http_status(:ok)
        expect(calculator).to have_received(:calculate_teachers_data).with(
          hash_including(start_date: first_day, end_date: last_day)
        )
      end
    end

    context 'when the informed dates are valid' do
      it 'uses the informed dates' do
        get :teachers, params: {
          locale: 'pt-BR',
          format: :json,
          start_date: Date.new(year, 3, 1).to_s,
          end_date: Date.new(year, 3, 31).to_s
        }

        expect(response).to have_http_status(:ok)
        expect(calculator).to have_received(:calculate_teachers_data).with(
          hash_including(start_date: Date.new(year, 3, 1), end_date: Date.new(year, 3, 31))
        )
      end
    end
  end

  # O filtro de busca da tela também chega pela URL: um texto no lugar do hash é
  # ausência de filtro, não erro.
  describe 'GET #index' do
    context 'when the search and the filter are scalar values' do
      it 'opens the page treating both as absence of filter' do
        allow(calculator).to receive(:calculate_index_data).and_return(start_date: first_day, end_date: last_day)

        get :index, params: { locale: 'pt-BR', search: 'abc', filter: 'abc' }

        expect(response).to have_http_status(:ok)
        expect(controller.params[:search]).to be_a(ActionController::Parameters).and be_empty
        expect(controller.params[:filter]).to be_a(ActionController::Parameters).and be_empty
      end
    end
  end
end
