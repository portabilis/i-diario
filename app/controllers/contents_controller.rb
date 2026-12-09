class ContentsController < ApplicationController
  # O respond_to da responders soma ao herdado: sem limpar, o HTML do ApplicationController
  # segue aceito e a action cai no template contents/index, ausente neste projeto.
  clear_respond_to
  respond_to :json

  before_action :verify_requested_format!

  rescue_from ActionController::UnknownFormat, with: :respond_not_acceptable

  def index
    @contents = Content.none
    if params[:fetch_for_discipline_records]
      teacher = current_teacher
      classroom = Classroom.find(params[:classroom_id])
      discipline = Discipline.find(params[:discipline_id])
      date = params[:date]
      return unless teacher && classroom && discipline && date
      @contents = ContentsForDisciplineRecordFetcher.new(teacher, classroom, discipline, date).fetch
    elsif params[:fetch_for_knowledge_area_records]
      teacher = current_teacher
      classroom = Classroom.find(params[:classroom_id])
      knowledge_areas = KnowledgeArea.find(params[:knowledge_area_ids])
      date = params[:date]
      return unless teacher && classroom && knowledge_areas && date
      @contents = ContentsForKnowledgeAreaRecordFetcher.new(teacher, classroom, knowledge_areas, date).fetch
    elsif !params[:merge_objectives_by_code] || params[:filter][:by_description]
      @contents = apply_scopes(Content).by_teacher_id(current_teacher.id)
    elsif params[:filter][:start_with_description]
      @contents = Content.by_teacher_id(current_teacher.id).start_with_description(params[:filter][:start_with_description])
    end

    if params[:merge_objectives_by_code]
      @contents = @contents + ObjectivesToContentFetcher.fetch(params[:merge_objectives_by_code])
      @contents = @contents.map(&:description).uniq.sort.map{|description| { description: description }}
    end

    respond_with(@contents)
  end

  private

  def respond_not_acceptable
    head :not_acceptable
  end
end
