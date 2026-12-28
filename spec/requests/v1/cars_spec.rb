# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'GET /v1/cars' do
  let(:json) { response.parsed_body }

  before { allow(Cars::RankScoreService).to receive(:fetch_rank_scores).and_return({}) }

  # The worked example from the task statement: seed data, user 1, the
  # recommendation service's sample response, and the expected first page.
  # Ids in the example are seed ids; the test database's sequences are not
  # reset between examples, so they are translated by seed position.
  describe 'the example from the task statement' do
    let(:example_data) { JSON.parse(file_fixture('worked_example.json').read) }

    before do
      Rails.application.load_seed
      car_ids = Car.order(:id).ids
      scores = example_data['recommendations'].to_h { |rec| [car_ids[rec['car_id'] - 1], rec['rank_score']] }
      allow(Cars::RankScoreService).to receive(:fetch_rank_scores).with(User.last.id).and_return(scores)
    end

    it 'returns the expected first page' do
      get '/v1/cars', params: { user_id: User.last.id, page: 1 }

      comparable = ->(car) { car.values_at('model', 'price', 'rank_score', 'label') << car.dig('brand', 'name') }
      expect(response).to have_http_status(:ok)
      expect(json.map(&comparable)).to eq(example_data['response'].map(&comparable))
    end

    it 'filters by part of the brand name' do
      get '/v1/cars', params: { user_id: User.last.id, query: 'Volks' }

      expect(json).not_to be_empty
      expect(json.map { |car| car.dig('brand', 'name') }.uniq).to eq(['Volkswagen'])
    end
  end

  describe 'with a user' do
    let(:user) { create(:user, preferred_price_range: 30_000...40_000) }
    let(:audi) { create(:brand, name: 'Audi') }
    let!(:car) { create(:car, brand: audi, model: 'A4', price: 35_000) }

    before do
      create(:user_preferred_brand, user: user, brand: audi)
      allow(Cars::RankScoreService).to receive(:fetch_rank_scores).with(user.id).and_return(car.id => 0.5)
    end

    it 'renders the documented shape' do
      get '/v1/cars', params: { user_id: user.id }

      expect(json).to eq(
        [{ 'id' => car.id, 'brand' => { 'id' => audi.id, 'name' => 'Audi' }, 'model' => 'A4',
           'price' => 35_000, 'rank_score' => 0.5, 'label' => 'perfect_match' }]
      )
    end

    it 'applies price_min and price_max' do
      create(:car, price: 10_000)
      create(:car, price: 90_000)

      get '/v1/cars', params: { user_id: user.id, price_min: 20_000, price_max: 40_000 }

      expect(json.pluck('id')).to eq([car.id])
    end

    it 'pages with page and per_page' do
      create_list(:car, 4, price: 1_000)

      get '/v1/cars', params: { user_id: user.id, page: 2, per_page: 2 }

      expect(json.size).to eq(2)
    end
  end

  it 'responds 400 without a user_id' do
    get '/v1/cars'

    expect(response).to have_http_status(:bad_request)
    expect(json['error']).to include('user_id')
  end

  it 'responds 404 for an unknown user' do
    get '/v1/cars', params: { user_id: 0 }

    expect(response).to have_http_status(:not_found)
    expect(json['error']).to include('User')
  end
end
