class RolesController < ApplicationController
  has_scope :page, default: 1
  has_scope :per, default: 10

  def index
    @roles = apply_scopes(Role.includes(:author).ordered)

    authorize @roles
  end

  def new
    @role = Role.new
    @role.author = current_user

    authorize @role

    @role.build_permissions!

    fetch_permissions
  end

  def create
    @role = Role.new(role_params)
    @role.author = current_user

    authorize @role

    if @role.save
      respond_with @role, location: roles_path
    else
      @active_permissions_tab = true

      render :new
    end
  end

  def edit
    @role = Role.where(id: params[:id]).includes(:permissions)

    if [AccessLevel::PARENT, AccessLevel::STUDENT].exclude?(@role.first.access_level)
      @role = @role.includes(user_roles: [:user, :unity])
    end

    @role = @role.first

    authorize @role

    paginate_user_roles

    @role.build_permissions!

    fetch_permissions
  end

  def update
    @role = Role.find(params[:id])

    authorize @role

    paginate_user_roles
    fetch_permissions

    if @role.update(role_params)
      respond_with @role, location: roles_path
    else
      flash[:alert] = []
      flash[:alert] << @role.errors.full_messages.to_sentence

      redirect_to edit_role_path(@role)
    end
  end

  def destroy
    @role = Role.find(params[:id])

    authorize @role

    @role.destroy

    respond_with @role, location: roles_path
  end

  def history
    @role = Role.find params[:id]

    authorize @role

    respond_with @role
  end

  private

  def users
    @users ||= User.ordered
  end
  helper_method :users

  def unities
    @unities ||= Unity.ordered
  end
  helper_method :unities

  def role_params
    attributes = params.require(:role).permit(
      :name, :access_level,
      permissions_attributes: %i[id feature permission],
      user_roles_attributes: %i[id user_id unity_id _destroy]
    )

    if attributes[:user_roles_attributes].present?
      attributes[:user_roles_attributes] = assignable_user_roles_attributes(attributes[:user_roles_attributes])
    end

    attributes
  end

  # O accepts_nested_attributes_for procura o vínculo por id dentro da associação do papel e levanta
  # RecordNotFound quando o id é de outro papel, derrubando a tela antes da validação. Só o vínculo
  # que já pertence ao papel é atribuível por id, e papel novo não tem nenhum.
  #
  # O formulário manda os vínculos indexados ("0", "1"...) e o accepts_nested_attributes_for aceita
  # esse formato, mas não um Parameters embrulhado num array: os índices viram nome de atributo e o
  # UserRole levanta UnknownAttributeError. Por isso a coleção é convertida para array antes do filtro.
  def assignable_user_roles_attributes(user_roles_attributes)
    own_user_role_ids = @role&.user_roles&.pluck(:id) || []
    collection = user_roles_attributes.respond_to?(:values) ? user_roles_attributes.values : user_roles_attributes

    Array.wrap(collection).select do |attributes|
      attributes[:id].blank? || own_user_role_ids.include?(attributes[:id].to_i)
    end
  end

  def paginate_user_roles
    page = params[:users_page]&.to_i
    sequence = params[:sequence]&.to_i

    @sequence = [nil, 1].include?(page) ? -1 : (page * 10) - (sequence + 2)
    @active_users_tab = to_boolean(params[:active_users_tab]) || false

    @user_roles = @role.user_roles.page(page).per(10)
    @user_roles = @user_roles.user_name(params[:user_name]) if (@user_name = params[:user_name])
    @user_roles = @user_roles.unity_name(params[:unity_name]) if (@unity_name = params[:unity_name])
  end

  def fetch_permissions
    @active_permissions_tab = to_boolean(params[:active_permissions_tab]) || false
    @active_permissions_tab = true if params[:active_permissions_tab].blank? && params[:active_users_tab].blank?

    @permissions = @role.new_record? ? @role.permissions : access_level_permissions(@role)
  end

  def access_level_permissions(role)
    role.permissions.select { |permission|
      permission.access_level_has_feature?(role.access_level)
    }
  end

  def to_boolean(param)
    ActiveRecord::Type::Boolean.new.cast(param)
  end
end
