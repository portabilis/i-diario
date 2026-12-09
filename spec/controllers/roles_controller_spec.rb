require 'rails_helper'

RSpec.describe RolesController, :type => :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user_with_user_role) }
  let(:user_role) { user.user_roles.first }
  let(:unity) { create(:unity) }
  let(:role_permission) { create(:role_permission, role: user_role.role) }

  let(:params) {
    {
      locale: 'pt-BR',
      role: {
        name: 'test',
        access_level: 'administrator'
      }
    }
  }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  # O formulário de papéis manda os vínculos de usuário indexados por posição ("0", "1"...), e não
  # uma lista: é o formato que a tela envia no create e no update.
  def indexed_user_role_attributes(user_role)
    {
      '0' => {
        id: user_role.id.to_s,
        user_id: user_role.user_id.to_s,
        unity_id: user_role.unity_id.to_s
      }
    }
  end

  # Vínculo sem unidade é válido para papel fora de professor e servidor; users.fullname é
  # preenchido por trigger a partir de first_name e last_name.
  def create_user_role_without_unity(role, first_name, last_name)
    user = create(:user, first_name: first_name, last_name: last_name)
    create(:user_role, role: role, unity: nil, user: user)
  end

  # As permissões da tela também vão indexadas por posição, com o id da permissão do papel.
  def indexed_permission_attributes(role_permission)
    {
      '0' => {
        id: role_permission.id.to_s,
        feature: role_permission.feature,
        permission: role_permission.permission
      }
    }
  end

  before do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    request.env['REQUEST_PATH'] = ''
  end

  shared_context 'with rendered views' do
    render_views

    # O layout referencia os pacotes do webpack, que não são compilados no ambiente de teste.
    # O ApplicationController captura Exception e redireciona para a raiz; sem repassar o erro,
    # uma falha da view vira redirect silencioso e o exemplo mede o redirect em vez da falha.
    before do
      allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
      allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
      allow(controller).to receive(:error_generic) { |exception| raise exception }
    end
  end

  context "pt-BR routes" do
    it "routes to index" do
      expect(get: "permissoes").to route_to(
        controller: "roles",
        action: "index",
        locale: "pt-BR"
      )
    end

    it "routes to show" do
      expect(get: "permissoes/1").to route_to(
        controller: "roles",
        action: "show",
        id: "1",
        locale: "pt-BR"
      )
    end

    it "routes to new" do
      expect(get: "permissoes/novo").to route_to(
        controller: "roles",
        action: "new",
        locale: "pt-BR"
      )
    end

    it "routes to create" do
      expect(post: "permissoes").to route_to(
        controller: "roles",
        action: "create",
        locale: "pt-BR"
      )
    end

    it "routes to edit" do
      expect(get: "permissoes/1/editar").to route_to(
        action: "edit",
        controller: "roles",
        locale: "pt-BR",
        id: "1"
      )
    end

    it "routes to update" do
      expect(put: "permissoes/1").to route_to(
        action: "update",
        controller: "roles",
        locale: "pt-BR",
        id: "1"
      )
    end
  end

  describe 'POST #create' do
    context 'without success' do
      it 'fails to create and renders the new template' do
        post :create, params: params.merge(role: { permissions_attributes: nil })
        expect(response).to render_template(:new)
      end
    end

    context 'with success' do
      it 'creates and redirects to daily frequency edit page' do
        post :create, params: params
        expect(response).to redirect_to /#{roles_path}/
      end
    end

    context 'when validation fails for an access level that has users' do
      include_context 'with rendered views'

      before do
        post :create, params: params.merge(role: { name: '', access_level: 'administrator' })
      end

      it 'renders the new template' do
        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:new)
      end

      it 'does not render the users tab' do
        expect(Nokogiri::HTML(response.body).css('#li-users')).to be_empty
      end
    end

    context 'when a permission does not belong to the access level' do
      include_context 'with rendered views'

      let(:incompatible_permission_params) do
        {
          locale: 'pt-BR',
          role: {
            name: 'test',
            access_level: 'teacher',
            permissions_attributes: [{ feature: 'ieducar_api_configurations', permission: 'change' }]
          }
        }
      end

      before do
        post :create, params: incompatible_permission_params
      end

      it 'renders the new template' do
        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:new)
      end

      it 'shows the validation message of the permission rule' do
        expect(Nokogiri::HTML(response.body).text).to include(
          'Funcionalidade API de integração não pertence ao nível de acesso Professor.'
        )
      end
    end

    context 'when a user role of another role is sent' do
      include_context 'with rendered views'

      let(:other_user_role) { create(:user_role) }
      let(:foreign_user_role_attributes) do
        { id: other_user_role.id, user_id: other_user_role.user_id, unity_id: other_user_role.unity_id }
      end
      let(:invalid_role_params) do
        {
          locale: 'pt-BR',
          role: {
            name: '',
            access_level: 'administrator',
            user_roles_attributes: [foreign_user_role_attributes]
          }
        }
      end

      before do
        post :create, params: invalid_role_params
      end

      it 'renders the new template instead of the generic error page' do
        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:new)
      end

      it 'shows the validation message of the name' do
        expect(Nokogiri::HTML(response.body).text).to include('não pode ficar em branco')
      end
    end

    context 'when the form sends a user role of another role indexed by position' do
      include_context 'with rendered views'

      let(:other_user_role) { create(:user_role) }
      let(:other_role_id) { other_user_role.role_id }
      let(:other_user_role_id) { other_user_role.id }
      let(:indexed_role_params) do
        {
          locale: 'pt-BR',
          role: {
            name: '',
            access_level: 'administrator',
            user_roles_attributes: indexed_user_role_attributes(other_user_role)
          }
        }
      end

      before do
        post :create, params: indexed_role_params
      end

      it 'renders the new template instead of the generic error page' do
        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:new)
      end

      it 'keeps the user role in the role it belongs to' do
        expect(UserRole.find(other_user_role_id).role_id).to eq(other_role_id)
      end
    end

    context 'when the user roles are sent as a single hash without index' do
      include_context 'with rendered views'

      let(:other_user_role) { create(:user_role) }
      let(:single_user_role_params) do
        {
          locale: 'pt-BR',
          role: {
            name: '',
            access_level: 'administrator',
            user_roles_attributes: {
              id: other_user_role.id.to_s,
              user_id: other_user_role.user_id.to_s,
              unity_id: other_user_role.unity_id.to_s
            }
          }
        }
      end

      before do
        post :create, params: single_user_role_params
      end

      it 'renders the new template and keeps the user role in the role it belongs to' do
        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:new)
        expect(UserRole.find(other_user_role.id).role_id).to eq(other_user_role.role_id)
      end
    end

    context 'when a permission of another role is sent' do
      include_context 'with rendered views'

      let(:other_permission) { create(:role_permission, role: create(:role, access_level: AccessLevel::TEACHER)) }
      let!(:other_permission_role_id) { other_permission.role_id }
      let(:foreign_permission_params) do
        {
          locale: 'pt-BR',
          role: {
            name: '',
            access_level: 'administrator',
            permissions_attributes: indexed_permission_attributes(other_permission)
          }
        }
      end

      before do
        post :create, params: foreign_permission_params
      end

      it 'renders the new template instead of the generic error page' do
        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:new)
      end

      it 'keeps the permission in the role it belongs to' do
        expect(RolePermission.find(other_permission.id).role_id).to eq(other_permission_role_id)
      end
    end
  end

  describe 'GET #edit' do
    context 'with rendered views' do
      include_context 'with rendered views'

      it 'renders the users tab' do
        get :edit, params: { locale: 'pt-BR', id: user_role.role.id }

        expect(Nokogiri::HTML(response.body).css('#li-users')).not_to be_empty
      end
    end

    # O filtro de unidade em branco não pode descartar o vínculo sem unidade: joins(:unity)
    # é um INNER JOIN.
    context 'when the user roles of the role have no unity' do
      let(:administrator_role) { create(:role, :administrator) }
      let!(:matching_user_role) { create_user_role_without_unity(administrator_role, 'Filtrado', 'Sem Unidade') }
      let!(:other_user_role) { create_user_role_without_unity(administrator_role, 'Outro', 'Vinculo') }

      it 'filters by user name when the unity filter is blank' do
        get :edit, params: { locale: 'pt-BR', id: administrator_role.id, user_name: 'Filtrado', unity_name: '' }

        expect(assigns(:user_roles)).to contain_exactly(matching_user_role)
      end

      it 'lists every user role when both filters are blank' do
        get :edit, params: { locale: 'pt-BR', id: administrator_role.id, user_name: '', unity_name: '' }

        expect(assigns(:user_roles)).to contain_exactly(matching_user_role, other_user_role)
      end
    end

    # Com o campo preenchido, o filtro de unidade vale: o vínculo da outra unidade não volta.
    context 'when the unity filter is filled' do
      let(:unity_role) { create(:role, :administrator) }
      let!(:matching_user_role) do
        create(:user_role, role: unity_role, unity: create(:unity, name: 'Escola Alfa'),
                           user: create(:user, first_name: 'Filtrada'))
      end
      let!(:other_user_role) do
        create(:user_role, role: unity_role, unity: create(:unity, name: 'Escola Beta'),
                           user: create(:user, first_name: 'Outra'))
      end

      it 'returns only the user role of the filtered unity' do
        get :edit, params: { locale: 'pt-BR', id: unity_role.id, user_name: '', unity_name: 'Escola Alfa' }

        expect(assigns(:user_roles)).to contain_exactly(matching_user_role)
      end
    end
  end

  describe 'PUT #update' do
    it 'updates when params are correct' do
      put :update, params: params.merge(id: user_role.role.id)
      expect(Role.find(user_role.role.id)).to have_attributes(name: 'test')
    end

    it 'does not update and returns error when params are wrong' do
      put :update, params: params.merge(id: user_role.role.id, role: { permissions_attributes: { feature: 'roles' } })
      expect(response).to have_http_status(302)
    end

    context 'when a user role of another role is sent' do
      let(:other_user_role) { create(:user_role) }
      let!(:other_role_id) { other_user_role.role_id }
      let(:foreign_user_role_attributes) do
        { id: other_user_role.id, user_id: other_user_role.user_id, unity_id: other_user_role.unity_id }
      end

      it 'ignores the foreign user role instead of raising' do
        put :update, params: {
          locale: 'pt-BR',
          id: user_role.role.id,
          role: { name: 'test', user_roles_attributes: [foreign_user_role_attributes] }
        }

        expect(Role.find(user_role.role.id).name).to eq('test')
        expect(other_user_role.reload.role_id).to eq(other_role_id)
      end
    end

    context 'when a permission of another role is sent' do
      let(:other_permission) { create(:role_permission, role: create(:role, access_level: AccessLevel::TEACHER)) }
      let!(:other_permission_role_id) { other_permission.role_id }

      before do
        allow(controller).to receive(:error_generic) { |exception| raise exception }
      end

      it 'ignores the foreign permission instead of raising' do
        put :update, params: {
          locale: 'pt-BR',
          id: user_role.role.id,
          role: { name: 'test', permissions_attributes: indexed_permission_attributes(other_permission) }
        }

        expect(Role.find(user_role.role.id).name).to eq('test')
        expect(RolePermission.find(other_permission.id).role_id).to eq(other_permission_role_id)
      end
    end

    context 'when the form sends the user roles indexed by position' do
      let(:role_id) { user_role.role.id }
      let(:user_role_id) { user_role.id }
      let(:indexed_role_params) do
        {
          locale: 'pt-BR',
          id: role_id,
          role: { name: 'test', user_roles_attributes: indexed_user_role_attributes(user_role) }
        }
      end

      it 'updates the role and keeps the user role' do
        put :update, params: indexed_role_params

        expect(response).to have_http_status(302)
        expect(Role.find(role_id).name).to eq('test')
        expect(UserRole.find(user_role_id).role_id).to eq(role_id)
      end
    end

    context 'when the user role id does not match the record it points to' do
      let(:role_id) { user_role.role.id }
      let(:user_role_id) { user_role.id }

      before do
        allow(controller).to receive(:error_generic) { |exception| raise exception }

        put :update, params: {
          locale: 'pt-BR',
          id: role_id,
          role: { name: 'test', user_roles_attributes: { '0' => { id: "#{user_role_id}abc" } } }
        }
      end

      it 'updates the role instead of raising' do
        expect(response).to have_http_status(302)
        expect(Role.find(role_id).name).to eq('test')
        expect(UserRole.find(user_role_id).role_id).to eq(role_id)
      end
    end
  end
end
