# La table "customers" existe déjà (créée par sql/source-init.sql et répliquée par Debezium) :
# on l'étend pour en faire les comptes utilisateurs Devise au lieu de créer une table "users".
class AddAuthenticationToCustomers < ActiveRecord::Migration[8.1]
  def change
    change_table :customers, bulk: true do |t|
      # database_authenticatable / recoverable
      t.string   :encrypted_password, null: false, default: ""
      t.string   :reset_password_token
      t.datetime :reset_password_sent_at

      # confirmable (validation de l'adresse email)
      t.string   :confirmation_token
      t.datetime :confirmed_at
      t.datetime :confirmation_sent_at
      t.string   :unconfirmed_email

      # lockable (verrouillage après 5 échecs, mot de passe ou code MFA)
      t.integer  :failed_attempts, null: false, default: 0
      t.string   :unlock_token
      t.datetime :locked_at

      # MFA TOTP (devise-two-factor) : secret chiffré par Active Record Encryption, codes de secours hachés
      t.text     :otp_secret
      t.integer  :consumed_timestep
      t.boolean  :otp_required_for_login, null: false, default: false
      t.string   :otp_backup_codes, array: true

      t.boolean  :admin, null: false, default: false
      t.datetime :updated_at
    end

    add_index :customers, :reset_password_token, unique: true
    add_index :customers, :confirmation_token,   unique: true
    add_index :customers, :unlock_token,         unique: true

    reversible do |dir|
      dir.up do
        # Clients existants : considérés comme confirmés ; sans mot de passe, ils passent par "mot de passe oublié".
        execute "UPDATE customers SET confirmed_at = created_at, updated_at = created_at"
        change_column_null :customers, :updated_at, false
      end
    end
  end
end
