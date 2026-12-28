# frozen_string_literal: true

require 'net/http'

module Cars
  # Client for the external recommendation service. It is unreliable and only
  # refreshes once a day, so results are cached for a day and every failure
  # degrades to "no scores" (cached briefly) instead of failing the search.
  class RankScoreService
    SUCCESS_TTL = 1.day
    FAILURE_TTL = 5.minutes

    OPEN_TIMEOUT = 1
    READ_TIMEOUT = 2

    TRANSPORT_ERRORS = [
      SocketError, IOError, SystemCallError,
      Net::OpenTimeout, Net::ReadTimeout, Net::ProtocolError,
      OpenSSL::SSL::SSLError
    ].freeze

    class << self
      # Returns { car_id => rank_score } for the user, possibly empty.
      def fetch_rank_scores(user_id)
        Rails.cache.fetch("rank_scores/#{user_id}", expires_in: SUCCESS_TTL) do |_key, options|
          load(user_id) || begin
            options.expires_in = FAILURE_TTL
            {}
          end
        end
      end

      private

      def load(user_id)
        url = ENV.fetch('RANK_SCORE_API_URL', nil)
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

        to_scores(body)
      rescue JSON::ParserError => e
        log_failure("invalid JSON: #{e.message}")
      end

      # Entries without a usable car_id and rank_score are skipped.
      def to_scores(entries)
        entries.each_with_object({}) do |entry, scores|
          next unless entry.is_a?(Hash)

          car_id = Integer(entry['car_id'], exception: false)
          rank_score = Float(entry['rank_score'], exception: false)
          scores[car_id] = rank_score if car_id && rank_score
        end
      end

      def log_failure(reason)
        Rails.logger.error("Failed to fetch rank scores: #{reason}")
        nil
      end
    end
  end
end
