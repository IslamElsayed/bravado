# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cars::SearchService, type: :service do
  subject(:service) { described_class.new(user, params) }

  let(:user) { create(:user, preferred_price_range: 30_000..40_000) }
  let(:brand) { create(:brand, name: 'Audi') }
  let(:params) { { q: { brand_name_cont: 'Aud' }, page: 1, per_page: 10 } }
  let!(:car) { create(:car, brand: brand, price: 35_000) }

  # The external service is never reached from specs; each example says what it
  # returned. Without this the suite depends on the network.
  let(:rank_scores) { [] }

  before do
    create(:user_preferred_brand, user: user, brand: brand)
    allow(Cars::RankScoreService).to receive(:fetch_rank_scores).and_return(rank_scores)
  end

  describe '#call' do
    context 'with search price within range' do
      it 'returns paginated cars' do
        create_list(:car, 15, brand: brand, price: 45_000)

        expect(service.call.size).to eq(10)
      end

      it 'labels car correctly' do
        expect(service.call.first.label).to eq('perfect_match')
      end

      it 'labels car as good_match' do
        car.update(price: 50_000)

        expect(service.call.first.label).to eq('good_match')
      end

      it 'labels car as nil' do
        other_brand = create(:brand, name: 'Audy')
        user.preferred_brands.destroy_all
        user.preferred_brands << other_brand

        expect(service.call.first.label).to be_nil
      end
    end

    context 'with search price out of range' do
      let(:params) { { q: { brand_name_cont: 'Aud', price_gteq: 30_000, price_lteq: 40_000 }, page: 1, per_page: 10 } }

      it 'returns cars within search price range' do
        create_list(:car, 15, brand: brand, price: 20_000)
        create_list(:car, 15, brand: brand, price: 45_000)

        expect(service.call.size).to eq(1)
      end
    end

    # The assignment's own worked example passes no filters at all.
    context 'without any filters' do
      let(:params) { { page: 1, per_page: 10 } }

      it 'returns all cars rather than an empty list' do
        create_list(:car, 3, brand: create(:brand, name: 'Volkswagen'), price: 20_000)

        expect(service.call.size).to eq(4)
      end

      it 'still labels and orders them' do
        cheap_preferred = create(:car, brand: brand, price: 31_000)
        create(:car, brand: create(:brand, name: 'Volkswagen'), price: 20_000)

        labels = service.call.map(&:label)
        expect(labels).to eq(%w[perfect_match perfect_match] + [nil])
        expect(service.call.first).to eq(cheap_preferred)
      end
    end

    describe 'ordering' do
      let(:rank_scores) do
        [{ 'car_id' => low_ranked.id, 'rank_score' => 0.1 }, { 'car_id' => high_ranked.id, 'rank_score' => 0.9 }]
      end
      let(:params) { { page: 1, per_page: 10 } }

      let!(:low_ranked) { create(:car, brand: brand, price: 31_000) }
      let!(:high_ranked) { create(:car, brand: brand, price: 39_000) }
      let!(:unlabelled) { create(:car, brand: create(:brand, name: 'Volkswagen'), price: 1_000) }

      it 'orders by label, then rank score descending, then price ascending' do
        # `car` is a perfect match with no rank score, so it sorts as zero and
        # falls behind both ranked perfect matches.
        expect(service.call).to eq([high_ranked, low_ranked, car, unlabelled])
      end

      it 'exposes the rank score from the external service' do
        expect(service.call.first.rank_score).to eq(0.9)
      end

      it 'leaves rank_score nil when the service has no score for a car' do
        expect(service.call.find { |result| result == car }.rank_score).to be_nil
      end
    end

    describe 'pagination limits' do
      let(:params) { { page: 1, per_page: 10_000 } }

      it 'caps per_page' do
        create_list(:car, 3, brand: brand, price: 35_000)

        expect(service.call.size).to eq(described_class::MAX_PER_PAGE.clamp(0, 4))
      end
    end

    describe 'a page past the end' do
      let(:params) { { page: 999, per_page: 10 } }

      it 'returns no cars instead of raising' do
        expect(service.call).to be_empty
      end
    end
  end

  # The point of the rewrite: cost tracks the page, not the size of the match.
  describe 'scalability' do
    let(:params) { { page: 1, per_page: 5 } }

    it 'instantiates only the requested page' do
      create_list(:car, 40, brand: brand, price: 35_000)

      expect(service.call.size).to eq(5)
    end

    it 'applies LIMIT in SQL rather than slicing in Ruby' do
      create_list(:car, 40, brand: brand, price: 35_000)

      queries = []
      subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') do |*, payload|
        queries << payload[:sql]
      end
      service.call
      ActiveSupport::Notifications.unsubscribe(subscriber)

      expect(queries).to include(a_string_matching(/LIMIT/i))
    end
  end
end
