# Calculs monétaires en BigDecimal, arrondis au centime (arrondi commercial).
module Money
  module_function

  def round(amount)
    BigDecimal(amount.to_s).round(2, :half_up)
  end

  def tax(amount, rate_percent)
    round(BigDecimal(amount.to_s) * BigDecimal(rate_percent.to_s) / 100)
  end
end
