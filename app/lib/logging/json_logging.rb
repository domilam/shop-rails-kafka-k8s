# Logs JSON structurés (une ligne = un objet JSON), activés par LOG_FORMAT=json.
# Chaque ligne porte : time, level, service, correlation_id (si connu) et le message ou les champs fournis.
#   {"time":"2026-12-08T10:00:00.123Z","level":"info","service":"web","correlation_id":"…","message":"…"}
# Un outil comme Datadog indexe ces champs : on filtre par correlation_id pour suivre une commande
# à travers web, Kafka et order-notifier.
#
# Chargé tôt (config/application.rb), avant l'autoload : le logger est créé au démarrage de Rails.
require "json"
require "logger"
require "time"

module JsonLogging
  def self.enabled?
    ENV["LOG_FORMAT"] == "json"
  end

  # Logger JSON sur la sortie standard (lue par Docker / Kubernetes / l'agent Datadog)
  def self.logger(service:, io: $stdout)
    logger = ActiveSupport::Logger.new(io)
    logger.formatter = Formatter.new(service: service)
    ActiveSupport::TaggedLogging.new(logger)
  end

  class Formatter < ::Logger::Formatter
    def initialize(service:)
      super()
      @service = service
    end

    def call(severity, time, _progname, message)
      entry = { time: time.utc.iso8601(3), level: severity.downcase, service: @service }
      correlation_id = current_correlation_id
      entry[:correlation_id] = correlation_id if correlation_id
      entry.merge!(payload_for(message))
      "#{JSON.generate(entry)}\n"
    rescue StandardError => e
      # Un log ne doit jamais faire planter l'application
      "#{JSON.generate(time: time.utc.iso8601(3), level: severity.downcase, service: @service,
                       message: message.to_s, log_error: e.class.name)}\n"
    end

    private

    # Hash (lograge, consommateur) : champs fusionnés ; texte : champ "message"
    def payload_for(message)
      case message
      when Hash then message.compact
      when Exception then { message: message.message, error: message.class.name }
      else { message: message.to_s.strip }
      end
    end

    def current_correlation_id
      Current.correlation_id if Object.const_defined?(:Current) && Current.respond_to?(:correlation_id)
    rescue NameError
      nil
    end
  end
end
