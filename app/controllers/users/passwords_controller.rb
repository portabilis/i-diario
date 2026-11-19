class Users::PasswordsController < Devise::PasswordsController
  def update
    password = params[:user][:password]
    token = params[:user][:reset_password_token]
    if weak_password?(password)
      flash[:error] = I18n.t('errors.general.weak_password')
      redirect_to edit_user_password_path(reset_password_token: token)
    else
      super
      track_login
    end
  end

  private

  # A senha redefinida entra direto (sign_in_after_reset_password), sem o callback de autenticação
  def track_login
    return unless resource.errors.empty? && warden.authenticated?(resource_name)

    ProductAnalytics::LoginTracker.call(resource, metodo: 'redefinicao_de_senha')
  end
end
