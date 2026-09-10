# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cars::RankScoreService, type: :service do
  subject(:fetch) { described_class.fetch_rank_scores(user_id) }

  let(:user_id) { 1 }
  let(:api_url) { 'https://recommendations.test/cars.json' }
  let(:request_url) { "#{api_url}?user_id=#{user_id}" }
  let(:scores) { [{ 'car_id' => 1, 'rank_score' => 0.9 }] }

  before do
    stub_const('ENV', ENV.to_h.merge('RANK_SCORE_API_URL' => api_url))
    Rails.cache.clear
  end

  context 'when the service responds' do
    before { stub_request(:get, request_url).to_return(status: 200, body: scores.to_json) }

    it 'returns the scores as given' do
      expect(fetch).to eq(scores)
    end

    it 'caches them for a day, so a search does not call out every time' do
      expect(Rails.cache).to receive(:write).with(anything, scores, expires_in: described_class::SUCCESS_TTL)

      fetch
    end

    # The test environment uses a null store, so this example supplies a real
    # one -- otherwise it would prove nothing.
    it 'does not call out again while cached' do
      with_memory_cache do
        described_class.fetch_rank_scores(user_id)
        described_class.fetch_rank_scores(user_id)
      end

      expect(a_request(:get, request_url)).to have_been_made.once
    end
  end

  # Every failure degrades to "no scores": search still works, the cars simply
  # come back with a null rank_score.
  shared_examples 'degrades to no scores' do
    it 'returns an empty list' do
      expect(fetch).to eq([])
    end

    it 'caches the failure only briefly' do
      expect(Rails.cache).to receive(:write).with(anything, [], expires_in: described_class::FAILURE_TTL)

      fetch
    end
  end

  context 'when the service returns a server error' do
    before { stub_request(:get, request_url).to_return(status: 500, body: '') }

    include_examples 'degrades to no scores'
  end

  context 'when the service returns not found' do
    before { stub_request(:get, request_url).to_return(status: 404, body: '') }

    include_examples 'degrades to no scores'
  end

  context 'when the body is not valid JSON' do
    before { stub_request(:get, request_url).to_return(status: 200, body: 'not json') }

    include_examples 'degrades to no scores'
  end

  context 'when the body is JSON but not a list' do
    before { stub_request(:get, request_url).to_return(status: 200, body: '{"error":"nope"}') }

    include_examples 'degrades to no scores'
  end

  context 'when the connection times out' do
    before { stub_request(:get, request_url).to_timeout }

    include_examples 'degrades to no scores'
  end

  # The failure that used to escape the service entirely and 500 the request.
  context 'when the host cannot be resolved' do
    before { stub_request(:get, request_url).to_raise(SocketError.new('getaddrinfo: nodename nor servname provided')) }

    include_examples 'degrades to no scores'
  end

  context 'when the API url is not configured' do
    before { stub_const('ENV', ENV.to_h.merge('RANK_SCORE_API_URL' => nil)) }

    it 'returns an empty list without attempting a request' do
      expect(fetch).to eq([])
      expect(a_request(:get, //)).not_to have_been_made
    end
  end

  describe 'timeouts' do
    it 'bounds the outbound call so a hung service cannot hold a request thread' do
      expect(described_class::OPEN_TIMEOUT).to be_positive
      expect(described_class::READ_TIMEOUT).to be_positive
    end
  end
  def with_memory_cache
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    yield
  ensure
    Rails.cache = original
  end
end
