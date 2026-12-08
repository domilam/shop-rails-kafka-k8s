# Stockage des compteurs du limiteur de débit (rate_limit) des écrans de connexion et MFA.
#
# Avec plusieurs copies de l'app (3 Pods sur Kubernetes), un compteur en mémoire serait propre à
# chaque copie : la limite de 10 tentatives deviendrait 10 PAR POD. Les compteurs sont donc dans
# Redis, partagés par toutes les copies. Sans REDIS_URL (exécution locale isolée) : mémoire du processus.
#
# Si Redis est injoignable : on journalise et on laisse passer (fail open). Choix assumé :
# une panne de Redis ne doit pas empêcher tout le monde de se connecter ; le verrouillage du compte
# après 5 échecs (Devise lockable, en base) continue de protéger chaque compte.
module RateLimitStore
  # Délais courts par défaut : un Redis lent ne doit pas bloquer les connexions (on laisse passer).
  def self.build(redis_url = ENV["REDIS_URL"], connect_timeout: 1, read_timeout: 0.5, write_timeout: 0.5)
    return ActiveSupport::Cache::MemoryStore.new if redis_url.blank?

    ActiveSupport::Cache::RedisCacheStore.new(
      url: redis_url,
      namespace: "rate-limit:#{Rails.env}",   # dev / test / production ne se mélangent pas
      pool: { size: ENV.fetch("RAILS_MAX_THREADS", 3).to_i, timeout: 1 },
      connect_timeout: connect_timeout, read_timeout: read_timeout, write_timeout: write_timeout,
      error_handler: lambda { |method:, returning:, exception:|
        Rails.logger.warn("[rate-limit] Redis unavailable (#{method}): #{exception.class}: #{exception.message}")
      }
    )
  end
end

Rails.application.config.x.rate_limit_store = RateLimitStore.build
