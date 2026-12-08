require "test_helper"

class JsonLoggingTest < ActiveSupport::TestCase
  setup do
    @io = StringIO.new
    @logger = JsonLogging.logger(service: "test-service", io: @io)
  end

  teardown { Current.reset }

  test "each log line is a JSON object with time, level, service and message" do
    @logger.info("hello")

    entry = JSON.parse(@io.string.lines.last)
    assert_equal "info", entry["level"]
    assert_equal "test-service", entry["service"]
    assert_equal "hello", entry["message"]
    assert Time.iso8601(entry["time"])
    assert_not entry.key?("correlation_id"), "no correlation id outside a request or a message"
  end

  test "the current correlation id is added to every line" do
    Current.set(correlation_id: "corr-123") { @logger.warn("inside a request") }

    entry = JSON.parse(@io.string.lines.last)
    assert_equal "corr-123", entry["correlation_id"]
    assert_equal "warn", entry["level"]
  end

  test "hash messages become JSON fields" do
    @logger.info(message: "event handled", order_id: "42", result: :processed, ignored: nil)

    entry = JSON.parse(@io.string.lines.last)
    assert_equal "event handled", entry["message"]
    assert_equal "42", entry["order_id"]
    assert_equal "processed", entry["result"]
    assert_not entry.key?("ignored"), "nil fields are dropped"
  end
end
