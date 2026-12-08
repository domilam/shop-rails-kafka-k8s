require "test_helper"

# Le limiteur doit compter les tentatives pour TOUTES les copies de l'app, pas pour chacune.
# Deux stores construits séparément simulent deux Pods : ils doivent voir le même compteur.
class RateLimitStoreTest < ActiveSupport::TestCase
  setup do
    @key = "test-#{SecureRandom.hex(4)}"
  end

  test "in-memory counters are per process: the problem with several replicas" do
    pod_a = ActiveSupport::Cache::MemoryStore.new
    pod_b = ActiveSupport::Cache::MemoryStore.new

    assert_equal 1, pod_a.increment(@key, 1, expires_in: 1.minute)
    assert_equal 1, pod_b.increment(@key, 1, expires_in: 1.minute), "each pod starts its own count"
  end

  test "the login controllers use the shared Redis store when REDIS_URL is set" do
    skip "REDIS_URL not set" if ENV["REDIS_URL"].blank?

    assert_kind_of ActiveSupport::Cache::RedisCacheStore, Customers::SessionsController::RATE_LIMIT_STORE
    assert_same Customers::SessionsController::RATE_LIMIT_STORE, MfaController::RATE_LIMIT_STORE
  end

  test "Redis counters are shared between app instances" do
    skip "REDIS_URL not set" if ENV["REDIS_URL"].blank?
    # Délais larges : on teste le partage du compteur, pas la vitesse de Redis (machine de CI chargée)
    pod_a = RateLimitStore.build(ENV["REDIS_URL"], connect_timeout: 5, read_timeout: 5, write_timeout: 5)
    pod_b = RateLimitStore.build(ENV["REDIS_URL"], connect_timeout: 5, read_timeout: 5, write_timeout: 5)

    assert_equal 1, pod_a.increment(@key, 1, expires_in: 1.minute)
    assert_equal 2, pod_b.increment(@key, 1, expires_in: 1.minute)
    assert_equal 3, pod_a.increment(@key, 1, expires_in: 1.minute)
  ensure
    pod_a&.delete(@key)
  end

  test "Redis unreachable: the limiter fails open instead of raising" do
    unreachable = RateLimitStore.build("redis://127.0.0.1:1/0")

    # nil = pas de compteur : rate_limit laisse passer la requête (le verrouillage Devise protège encore)
    assert_nil unreachable.increment(@key, 1, expires_in: 1.minute)
  end
end
