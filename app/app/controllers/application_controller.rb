class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Correlation id = identifiant de la requête (en-tête X-Request-Id reçu, sinon généré par Rails,
  # et renvoyé dans la réponse). Il suit ensuite l'opération dans l'outbox, Kafka et les consommateurs.
  prepend_before_action { Current.correlation_id = request.request_id }

  before_action :configure_permitted_parameters, if: :devise_controller?
  before_action :require_mfa!

  private

  # MFA obligatoire : un client connecté sans MFA activé ne peut que terminer l'enrôlement ou se déconnecter.
  def require_mfa!
    return unless customer_signed_in?
    return if current_customer.mfa_enabled?
    return if devise_controller? && controller_name != "registrations"

    if request.format.json?
      render json: { error: "mfa_setup_required" }, status: :forbidden
    else
      redirect_to new_mfa_path, alert: "Please set up two-factor authentication to continue."
    end
  end

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up, keys: %i[first_name last_name])
    devise_parameter_sanitizer.permit(:account_update, keys: %i[first_name last_name])
  end

  # Les pages qui affichent des secrets (QR code, codes de secours) ne doivent pas rester en cache
  def no_store!
    response.headers["Cache-Control"] = "no-store"
  end
end
