# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cars::RankScoreService do
  subject(:fetch) { described_class.fetch_rank_scores(user_id) }

  let(:user_id) { 1 }
  let(:api_url) { 'https://recommendations.test/cars.json' }
  let(:request_url) { "#{api_url}?user_id=#{user_id}" }

  before { stub_const('ENV', ENV.to_h.merge('RANK_SCORE_API_URL' => api_url)) }

  context 'when the service responds' do
    before do
      body = [{ car_id: 1, rank_score: 0.9 }, { car_id: '2', rank_score: '0.25' }]
      stub_request(:get, request_url).to_return(status: 200, body: body.to_json)
    end

    it 'returns the scores keyed by car id' do
      expect(fetch).to eq(1 => 0.9, 2 => 0.25)
    end

    it 'caches them for a day', :memory_cache do
      2.times { described_class.fetch_rank_scores(user_id) }
      expect(a_request(:get, request_url)).to have_been_made.once

      travel(described_class::SUCCESS_TTL + 1.second) { described_class.fetch_rank_scores(user_id) }
      expect(a_request(:get, request_url)).to have_been_made.twice
    end
  end

  it 'skips entries without a usable car_id or rank_score' do
    body = [{ car_id: 1, rank_score: 0.5 }, { car_id: nil, rank_score: 0.4 }, { car_id: 3 }, 'junk', 7]
    stub_request(:get, request_url).to_return(status: 200, body: body.to_json)

    expect(fetch).to eq(1 => 0.5)
  end

  # Every failure degrades to "no scores": search still works, the cars come
  # back with a null rank_score, and the service is asked again soon.
  shared_examples 'degrades to no scores' do
    it 'returns no scores' do
      expect(fetch).to eq({})
    end

    it 'caches the failure for five minutes only', :memory_cache do
      2.times { described_class.fetch_rank_scores(user_id) }
      expect(a_request(:get, request_url)).to have_been_made.once

      travel(described_class::FAILURE_TTL + 1.second) { described_class.fetch_rank_scores(user_id) }
      expect(a_request(:get, request_url)).to have_been_made.twice
    end
  end

  context 'when the service returns a server error' do
    before { stub_request(:get, request_url).to_return(status: 500, body: '') }

    it_behaves_like 'degrades to no scores'
  end

  context 'when the service returns not found' do
    before { stub_request(:get, request_url).to_return(status: 404, body: '') }

    it_behaves_like 'degrades to no scores'
  end

  context 'when the body is not valid JSON' do
    before { stub_request(:get, request_url).to_return(status: 200, body: 'not json') }

    it_behaves_like 'degrades to no scores'
  end

  context 'when the body is JSON but not a list' do
    before { stub_request(:get, request_url).to_return(status: 200, body: '{"error":"nope"}') }

    it_behaves_like 'degrades to no scores'
  end

  context 'when the connection times out' do
    before { stub_request(:get, request_url).to_timeout }

    it_behaves_like 'degrades to no scores'
  end

  context 'when the host cannot be resolved' do
    before { stub_request(:get, request_url).to_raise(SocketError.new('getaddrinfo: nodename nor servname provided')) }

    it_behaves_like 'degrades to no scores'
  end

  context 'when the API url is not configured' do
    before { stub_const('ENV', ENV.to_h.except('RANK_SCORE_API_URL')) }

    it 'returns no scores without making a request' do
      expect(fetch).to eq({})
      expect(a_request(:get, //)).not_to have_been_made
    end
  end

  it 'bounds the request with open and read timeouts' do
    allow(Net::HTTP).to receive(:start).and_call_original
    stub_request(:get, request_url).to_return(status: 200, body: '[]')

    fetch

    expect(Net::HTTP).to have_received(:start)
      .with('recommendations.test', 443, hash_including(open_timeout: 1, read_timeout: 2))
  end
end
