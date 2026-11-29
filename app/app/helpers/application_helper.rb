module ApplicationHelper
  def eur(amount)
    return "—" if amount.nil?

    number_to_currency(amount, unit: "€", format: "%n %u", separator: ",", delimiter: " ")
  end

  def percent(rate)
    "#{number_with_precision(rate, precision: 2, strip_insignificant_zeros: true, separator: ',')} %"
  end

  STATUS_BADGES = { "pending" => "badge-info", "paid" => "badge-ok", "shipped" => "badge-ok", "cancelled" => "badge-danger" }.freeze

  def status_badge(order)
    tag.span(order.status.humanize, class: "badge #{STATUS_BADGES[order.status]}")
  end
end
