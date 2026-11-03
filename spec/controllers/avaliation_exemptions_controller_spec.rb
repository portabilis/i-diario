require 'rails_helper'

RSpec.describe AvaliationExemptionsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  # A dispensa vem pelo id da requisição: sem o alcance da turma, o id trocado edita, apaga e lê
  # dispensa de turma de outro professor
  describe 'classroom reach of the avaliation exemption' do
    let!(:avaliation) { create(:avaliation, :with_teacher_discipline_classroom) }
    let!(:avaliation_exemption) do
      create(:classrooms_grade, classroom: avaliation.classroom)

      create(
        :avaliation_exemption,
        avaliation: Avaliation.find(avaliation.id),
        student: create(:student),
        teacher_id: avaliation.teacher_id
      )
    end

    before { allow(controller).to receive(:require_allow_to_modify_prev_years).and_return(true) }

    def teacher_user(teacher_record)
      create(
        :user,
        :with_user_role_teacher,
        admin: false,
        teacher: teacher_record,
        current_unity_id: avaliation.classroom.unity_id,
        current_school_year: avaliation.classroom.year,
        current_classroom_id: avaliation.classroom_id,
        current_discipline_id: avaliation.discipline_id
      ).tap do |created_user|
        create(
          :role_permission,
          role: created_user.user_roles.first.role,
          feature: 'avaliation_exemptions',
          permission: Permissions::CHANGE
        )
      end
    end

    def sign_in_teacher(teacher_record)
      allow(controller).to receive(:current_teacher).and_return(teacher_record)
      allow(controller).to receive(:current_teacher_id).and_return(teacher_record.id)

      sign_in(teacher_user(teacher_record))
    end

    context 'when the current teacher has no link to the classroom' do
      let(:teacher_without_link) { create(:teacher) }

      before { sign_in_teacher(teacher_without_link) }

      it 'denies reading the exemption' do
        get :edit, params: { locale: 'pt-BR', id: avaliation_exemption.id }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the history of the exemption' do
        get :history, params: { locale: 'pt-BR', id: avaliation_exemption.id }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the update and keeps the reason of the exemption' do
        expect do
          put :update, params: {
            locale: 'pt-BR',
            id: avaliation_exemption.id,
            avaliation_exemption: { reason: 'outro motivo' }
          }
        end.not_to change { avaliation_exemption.reload.reason }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the destruction of the exemption' do
        exemption_id = avaliation_exemption.id

        expect do
          delete :destroy, params: { locale: 'pt-BR', id: exemption_id }
        end.not_to change(AvaliationExemption, :count)

        expect(AvaliationExemption.exists?(exemption_id)).to eq(true)
        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end
    end

    context 'when the current teacher is linked to the classroom' do
      before { sign_in_teacher(Teacher.find(avaliation.teacher_id)) }

      it 'returns the history of the exemption' do
        get :history, params: { locale: 'pt-BR', id: avaliation_exemption.id }

        expect(response).to have_http_status(:ok)
      end
    end
  end
end
