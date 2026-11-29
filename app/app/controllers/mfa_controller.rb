# Enrôlement de l'application d'authentification (TOTP) et codes de secours.
class MfaController < ApplicationController
  ISSUER = "Shop".freeze
  RATE_LIMIT_STORE = Rails.application.config.x.rate_limit_store # partagé (Redis), voir config/initializers/rate_limit_store.rb

  before_action :authenticate_customer!
  skip_before_action :require_mfa!, only: %i[new create]
  before_action :redirect_if_enabled, only: %i[new create]
  before_action :no_store!

  rate_limit to: 10, within: 3.minutes, only: %i[create backup_codes], store: RATE_LIMIT_STORE,
             with: -> { redirect_to mfa_path, alert: "Too many attempts. Please wait a few minutes." }

  def new
    # Secret en attente conservé dans la session (cookie chiffré) jusqu'à la vérification d'un premier code
    session[:pending_otp_secret] ||= Customer.generate_otp_secret
    prepare_enrollment
  end

  def create
    secret = session[:pending_otp_secret]
    return redirect_to(new_mfa_path) if secret.blank?

    if current_customer.validate_and_consume_otp!(params[:otp_attempt].to_s, otp_secret: secret)
      @backup_codes = current_customer.enable_mfa!(secret)
      session.delete(:pending_otp_secret)
      flash.now[:notice] = "Two-factor authentication is enabled."
      render :backup_codes
    else
      prepare_enrollment
      flash.now[:alert] = "Invalid code. Check that your phone's clock is correct and try again."
      render :new, status: :unprocessable_content
    end
  end

  def show; end

  # Régénération : exige un code TOTP valide (pas un code de secours)
  def backup_codes
    if current_customer.validate_and_consume_otp!(params[:otp_attempt].to_s)
      @backup_codes = current_customer.regenerate_backup_codes!
      flash.now[:notice] = "New backup codes generated. The previous ones no longer work."
      render :backup_codes
    else
      redirect_to mfa_path, alert: "Invalid authentication code."
    end
  end

  private

  def redirect_if_enabled
    redirect_to mfa_path if current_customer.mfa_enabled?
  end

  def prepare_enrollment
    @secret = session[:pending_otp_secret]
    uri = current_customer.otp_provisioning_uri(current_customer.email, issuer: ISSUER, otp_secret: @secret)
    @qr_svg = RQRCode::QRCode.new(uri).as_svg(module_size: 4, standalone: true, use_path: true, viewbox: true)
  end
end
