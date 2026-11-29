module Admin
  class BaseController < ApplicationController
    layout "admin"
    before_action :authenticate_customer!
    before_action :require_admin!

    private

    def require_admin!
      redirect_to root_path, alert: "Access denied." unless current_customer.admin?
    end
  end
end
