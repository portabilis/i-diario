class TeachersController < ApplicationController
  # O respond_to da responders soma ao herdado: sem limpar, o HTML do ApplicationController
  # segue aceito e a action cai no template teachers/index, ausente neste projeto.
  clear_respond_to
  respond_to :json

  before_action :verify_requested_format!, only: :index

  rescue_from ActionController::UnknownFormat, with: :respond_not_acceptable

  def index
    if params[:find_by_current_year]
      year = current_school_calendar.try(:year)
    end

    @teachers = apply_scopes(Teacher).order_by_name
    @teachers = @teachers.by_year(year) if year

    respond_with @teachers
  end

  def select2
    teachers = apply_scopes(Teacher).order_by_name.uniq

    render json: teachers, each_serializer: Select2TeachersSerializer, root: 'results'
  end

  private

  def respond_not_acceptable
    head :not_acceptable
  end
end
