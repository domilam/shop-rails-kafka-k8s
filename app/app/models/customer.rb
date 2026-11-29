# Compte client = ligne de la table "customers" (déjà présente et répliquée par Debezium).
class Customer < ApplicationRecord
  # two_factor_authenticatable remplace database_authenticatable (mot de passe + TOTP)
  devise :two_factor_authenticatable, :two_factor_backupable,
         :registerable, :recoverable, :validatable, :confirmable, :lockable

  has_many :orders, dependent: :restrict_with_error

  validates :first_name, :last_name, presence: true, length: { maximum: 100 }

  def full_name
    "#{first_name} #{last_name}"
  end

  # Le MFA est obligatoire : tant qu'il n'est pas activé, le client est redirigé vers l'enrôlement.
  def mfa_enabled?
    otp_required_for_login? && otp_secret.present?
  end

  # Code TOTP à 6 chiffres, sinon code de secours (10 caractères hexadécimaux, usage unique).
  def verify_second_factor!(code)
    code = code.to_s.gsub(/\s+/, "")
    return false if code.blank?

    if code.match?(/\A\d{6}\z/)
      validate_and_consume_otp!(code)
    else
      invalidate_otp_backup_code!(code.downcase)
    end
  end

  # Active le MFA avec un secret déjà vérifié ; renvoie les codes de secours en clair (affichés une seule fois).
  def enable_mfa!(secret)
    self.otp_secret = secret
    self.otp_required_for_login = true
    codes = generate_otp_backup_codes!
    save!(validate: false)
    codes
  end

  def regenerate_backup_codes!
    codes = generate_otp_backup_codes!
    save!(validate: false)
    codes
  end
end
