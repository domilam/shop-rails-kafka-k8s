Rails.application.routes.draw do
  # Comptes clients (Devise) : /account/sign_up, /account/sign_in, /account/confirmation, /account/password...
  devise_for :customers, path: "account", controllers: { sessions: "customers/sessions" }

  # Deuxième étape du login : code TOTP ou code de secours
  devise_scope :customer do
    get  "account/sign_in/otp", to: "customers/sessions#otp", as: :customer_otp
    post "account/sign_in/otp", to: "customers/sessions#verify_otp"
  end

  # Enrôlement MFA (obligatoire) et régénération des codes de secours
  resource :mfa, only: %i[new create show], controller: "mfa", path: "account/mfa" do
    post :backup_codes
  end

  # API JSON consommée par les composants React (même origine, cookie de session + jeton CSRF)
  namespace :api do
    resources :products, only: :index
    resources :orders, only: %i[index show create]
  end

  # Back-office en vues Rails
  namespace :admin do
    root "orders#index"
    resources :products, except: :show
    resources :orders, only: %i[index show update]
    resources :customers, only: :index
  end

  get "orders", to: "shop#orders", as: :my_orders
  get "up" => "rails/health#show", as: :rails_health_check
  root "shop#index"
end
