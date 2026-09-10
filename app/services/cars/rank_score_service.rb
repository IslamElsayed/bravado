# frozen_string_literal: true

require 'net/http'
require 'json'

module Cars
  # Recommendations from the external ranking service.
  #
  # The service is documented as unreliable and as refreshing only once a day,
  # so results are cached for a day and every failure degrades to "no scores"
  # rather than propagating. Search must not depend on it being reachable.
  class RankScoreService
    SUCCESS_TTL = 1.day
    # Failures are cached only briefly, so one blip does not blank a user's
    # scores until tomorrow.
    FAILURE_TTL = 5.minutes

    OPEN_TIMEOUT = 1
    READ_TIMEOUT = 2

    # Without these a slow or black-holed endpoint holds a request thread until
    # the OS gives up, which exhausts the pool and takes down search for
    # everyone, including users whose scores are already cached.
    TRANSPORT_ERRORS = [
      SocketError, IOError, SystemCallError,
      Net::OpenTimeout, Net::ReadTimeout, Net::ProtocolError,
      OpenSSL::SSL::SSLError
    ].freeze

    class << self
      def fetch_rank_scores(user_id)
        cache_key = "rank_scores/#{user_id}"
        cached = Rails.cache.read(cache_key)
        return cached if cached

        scores = load(user_id)
        Rails.cache.write(cache_key, scores || [], expires_in: scores ? SUCCESS_TTL : FAILURE_TTL)
        scores || []
      end

      private

      # An array of scores, or nil when the service could not be consulted.
      def load(user_id)
        url = base_url
        return log_failure('RANK_SCORE_API_URL is not configured') if url.blank?

        parse(request(url, user_id))
      rescue *TRANSPORT_ERRORS => e
        log_failure("#{e.class}: #{e.message}")
      end

      def request(url, user_id)
        uri = URI.parse(url)
        uri.query = URI.encode_www_form(user_id: user_id)

        Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                                            open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
          http.get(uri.request_uri)
        end
      end

      def parse(response)
        return log_failure("#{response.code} #{response.message}") unless response.is_a?(Net::HTTPSuccess)

        body = JSON.parse(response.body)
        return log_failure("expected an array, got #{body.class}") unless body.is_a?(Array)

        body
      rescue JSON::ParserError => e
        log_failure("invalid JSON: #{e.message}")
      end

      def base_url
        ENV.fetch('RANK_SCORE_API_URL', nil)
      end

      # Always nil, so callers can treat it as "no scores available".
      def log_failure(reason)
        Rails.logger.error("Failed to fetch rank scores: #{reason}")
        nil
      end
    end
  end
end
