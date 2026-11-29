class Product < ApplicationRecord
  has_many :order_items, dependent: :restrict_with_error

  validates :sku, presence: true, uniqueness: { case_sensitive: false }, length: { maximum: 64 }
  validates :name, presence: true, length: { maximum: 200 }
  validates :stock_quantity, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :unit_price, numericality: { greater_than_or_equal_to: 0 }
  validates :tax_rate, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }

  scope :available, -> { where(active: true) }
  scope :by_name, -> { order(:name) }

  def unit_tax
    Money.tax(unit_price, tax_rate)
  end

  def price_incl_tax
    unit_price + unit_tax
  end

  def in_stock?
    stock_quantity.positive?
  end
end
