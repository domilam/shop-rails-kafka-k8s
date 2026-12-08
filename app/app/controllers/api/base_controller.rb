module Api
  class BaseController < ApplicationController
    before_action :authenticate_customer! # Devise répond 401 en JSON pour ce format

    # Pas de recopie du corps JSON sous une clé "order" (inutile ici, et source de bruit dans les logs)
    wrap_parameters false

    rescue_from ActiveRecord::RecordNotFound do
      render json: { error: "not_found" }, status: :not_found
    end

    private

    def money(value)
      value.nil? ? nil : format("%.2f", value)
    end
  end
end
