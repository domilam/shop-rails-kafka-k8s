# Pages de la boutique : simples coquilles dans lesquelles les composants React sont montés.
class ShopController < ApplicationController
  before_action :authenticate_customer!

  def index; end

  def orders; end
end
