# Login en deux étapes :
#   1. email + mot de passe (create) : si OK et MFA actif, on mémorise le client "en attente" en session
#   2. code TOTP ou code de secours (verify_otp) : alors seulement la session est ouverte (sign_in)
# Les échecs des deux étapes alimentent le verrouillage Devise (lockable : 5 essais, 15 min).
module Customers
  class SessionsController < Devise::SessionsController
    PENDING_TTL = 5.minutes
    # Compteurs partagés par toutes les copies de l'app (Redis), voir config/initializers/rate_limit_store.rb
    RATE_LIMIT_STORE = Rails.application.config.x.rate_limit_store

    # On authentifie nous-mêmes : la stratégie Warden par paramètres n'est jamais utilisée ici
    skip_before_action :allow_params_authentication!
    before_action :require_no_authentication, only: %i[otp verify_otp]

    rate_limit to: 10, within: 3.minutes, only: %i[create verify_otp], store: RATE_LIMIT_STORE,
               with: -> { redirect_to new_customer_session_path, alert: "Too many attempts. Please wait a few minutes." }

    def create
      email = params.dig(:customer, :email).to_s.strip.downcase
      password = params.dig(:customer, :password).to_s
      customer = Customer.find_for_authentication(email: email)

      unless customer
        Customer.new.password = password # même coût bcrypt : pas de fuite par le temps de réponse
        return login_failed(email)
      end
      return login_failed(email) unless customer.valid_for_authentication? { customer.valid_password?(password) }

      unless customer.active_for_authentication?
        return redirect_to new_customer_session_path,
                           alert: I18n.t("devise.failure.#{customer.inactive_message}")
      end

      if customer.mfa_enabled?
        reset_session # nouvel identifiant de session avant de mémoriser l'état intermédiaire
        session[:otp_customer_id] = customer.id
        session[:otp_expires_at] = PENDING_TTL.from_now.to_i
        redirect_to customer_otp_path
      else
        # Premier login : session ouverte, mais require_mfa! impose l'enrôlement avant tout le reste
        sign_in(:customer, customer)
        redirect_to new_mfa_path, notice: "Signed in. Set up two-factor authentication to finish."
      end
    end

    def otp
      redirect_to new_customer_session_path, alert: "Please sign in again." unless pending_customer
    end

    def verify_otp
      customer = pending_customer
      return redirect_to(new_customer_session_path, alert: "Please sign in again.") unless customer

      if customer.valid_for_authentication? { customer.verify_second_factor!(params[:otp_attempt]) }
        clear_pending_login
        sign_in(:customer, customer)
        redirect_to after_sign_in_path_for(customer), notice: I18n.t("devise.sessions.signed_in")
      elsif customer.access_locked?
        clear_pending_login
        redirect_to new_customer_session_path, alert: "Too many failed attempts. Your account is locked for 15 minutes."
      else
        flash.now[:alert] = "Invalid authentication code."
        render :otp, status: :unprocessable_content
      end
    end

    private

    def login_failed(email)
      self.resource = Customer.new(email: email)
      flash.now[:alert] = I18n.t("devise.failure.invalid", authentication_keys: "Email")
      render :new, status: :unprocessable_content
    end

    def pending_customer
      return if session[:otp_customer_id].blank? || session[:otp_expires_at].to_i < Time.current.to_i

      @pending_customer ||= Customer.find_by(id: session[:otp_customer_id])
    end

    def clear_pending_login
      session.delete(:otp_customer_id)
      session.delete(:otp_expires_at)
    end
  end
end
