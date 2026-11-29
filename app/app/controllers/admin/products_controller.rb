module Admin
  class ProductsController < BaseController
    before_action :set_product, only: %i[edit update destroy]

    def index
      @products = Product.order(:name)
    end

    def new
      @product = Product.new(tax_rate: 20, active: true)
    end

    def create
      @product = Product.new(product_params)
      if @product.save
        redirect_to admin_products_path, notice: "Product created."
      else
        render :new, status: :unprocessable_content
      end
    end

    def edit; end

    def update
      if @product.update(product_params)
        redirect_to admin_products_path, notice: "Product updated."
      else
        render :edit, status: :unprocessable_content
      end
    end

    # Un produit déjà commandé n'est pas supprimé (historique des commandes) : on le désactive.
    def destroy
      if @product.destroy
        redirect_to admin_products_path, notice: "Product deleted."
      else
        @product.update!(active: false)
        redirect_to admin_products_path, notice: "Product has orders: it was deactivated instead of deleted."
      end
    end

    private

    def set_product
      @product = Product.find(params[:id])
    end

    def product_params
      params.expect(product: %i[sku name description stock_quantity unit_price tax_rate active])
    end
  end
end
