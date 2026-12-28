# frozen_string_literal: true

# The test environment uses a null store. Tag an example with :memory_cache to
# give it a real one.
RSpec.configure do |config|
  config.around(:each, :memory_cache) do |example|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rails.cache = original
  end
end
