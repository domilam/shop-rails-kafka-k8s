# Données de démonstration, idempotentes (relancées à chaque démarrage du conteneur web).

PRODUCTS = [
  { sku: "COF-ESP-1K", name: "Espresso coffee beans 1 kg", description: "Dark roast, 100% arabica.", stock_quantity: 40, unit_price: "18.90", tax_rate: "5.5" },
  { sku: "TEA-GRN-100", name: "Organic green tea 100 g", description: "Sencha from Japan, loose leaves.", stock_quantity: 25, unit_price: "7.50", tax_rate: "5.5" },
  { sku: "MUG-CER-35", name: "Ceramic mug 35 cl", description: "Dishwasher safe, matte finish.", stock_quantity: 60, unit_price: "9.90", tax_rate: "20" },
  { sku: "KET-ELC-17", name: "Electric kettle 1.7 L", description: "Stainless steel, temperature control.", stock_quantity: 8, unit_price: "49.00", tax_rate: "20" },
  { sku: "GRD-MAN-01", name: "Manual coffee grinder", description: "Ceramic burrs, adjustable grind.", stock_quantity: 3, unit_price: "34.50", tax_rate: "20" },
  { sku: "BOOK-BRW-01", name: "The home barista (book)", description: "Brewing methods explained step by step.", stock_quantity: 15, unit_price: "24.00", tax_rate: "5.5" },
  { sku: "FLT-PAP-100", name: "Paper filters ×100", description: "Size 4, unbleached.", stock_quantity: 120, unit_price: "3.20", tax_rate: "20" },
  { sku: "SUB-COF-MON", name: "Coffee tasting workshop", description: "Two-hour session in our shop.", stock_quantity: 0, unit_price: "40.00", tax_rate: "10" }
].freeze

PRODUCTS.each do |attributes|
  Product.find_or_create_by!(sku: attributes[:sku]) do |product|
    product.assign_attributes(attributes)
  end
end

# Compte administrateur (MFA à configurer au premier login, comme tout le monde)
admin_email = ENV.fetch("ADMIN_EMAIL", "admin@shop.local")
unless Customer.exists?(email: admin_email)
  password = ENV.fetch("ADMIN_PASSWORD", "ChangeMe-Admin-2026")
  admin = Customer.new(first_name: "Shop", last_name: "Admin", email: admin_email,
                       password: password, password_confirmation: password, admin: true)
  admin.skip_confirmation!
  admin.save!
  puts "Admin account created: #{admin_email} / #{password} (set up MFA at first sign-in)"
end

puts "Seeds: #{Product.count} products, #{Customer.count} customers"
