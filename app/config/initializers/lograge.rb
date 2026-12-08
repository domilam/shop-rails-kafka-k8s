# Une seule ligne de log par requête HTTP (au lieu de Started / Processing / Completed),
# au format JSON via JsonLogging, avec le correlation_id et le client connecté.
Rails.application.configure do
  config.lograge.enabled = JsonLogging.enabled?
  config.lograge.formatter = Lograge::Formatters::Raw.new   # Hash, mis en JSON par JsonLogging::Formatter
  config.lograge.ignore_actions = ["Rails::HealthController#show"] # sondes /up toutes les 10 s : du bruit
  config.lograge.custom_payload do |controller|
    {
      event: "http_request",
      correlation_id: Current.correlation_id,
      customer_id: (controller.current_customer&.id if controller.respond_to?(:current_customer))
    }
  end
end
