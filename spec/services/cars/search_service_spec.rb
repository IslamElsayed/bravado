# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cars::SearchService do
  subject(:results) { described_class.new(user, **params).call }

  let(:user) { create(:user, preferred_price_range: 30_000...40_000) }
  let(:preferred) { create(:brand, name: 'Audi') }
  let(:other) { create(:brand, name: 'Volkswagen') }
  let(:params) { {} }
  let(:rank_scores) { {} }

  before do
    create(:user_preferred_brand, user: user, brand: preferred)
    allow(Cars::RankScoreService).to receive(:fetch_rank_scores).with(user.id).and_return(rank_scores)
  end

  describe 'labels' do
    it 'is perfect_match for a preferred brand in the price range' do
      create(:car, brand: preferred, price: 35_000)

      expect(results.map(&:label)).to eq(['perfect_match'])
    end

    it 'is good_match for a preferred brand outside the price range' do
      create(:car, brand: preferred, price: 40_000) # the range excludes its end

      expect(results.map(&:label)).to eq(['good_match'])
    end

    it 'is nil for any other brand, whatever the price' do
      create(:car, brand: other, price: 35_000)

      expect(results.map(&:label)).to eq([nil])
    end

    it 'only uses the preferences of the user searched for' do
      create(:user_preferred_brand, brand: other)
      create(:car, brand: other, price: 35_000)

      expect(results.map(&:label)).to eq([nil])
    end
  end

  describe 'rank scores' do
    let!(:scored) { create(:car, brand: other) }
    let!(:unscored) { create(:car, brand: other) }
    let(:rank_scores) { { scored.id => 0.75 } }

    it 'comes from the recommendation service, or is nil when it has none' do
      expect(results.to_h { |car| [car.id, car.rank_score] }).to eq(scored.id => 0.75, unscored.id => nil)
    end

    context 'when the service has no scores at all' do
      let(:rank_scores) { {} }

      it 'still returns the cars' do
        expect(results.map(&:rank_score)).to eq([nil, nil])
      end
    end
  end

  describe 'ordering' do
    let!(:perfect_high) { create(:car, brand: preferred, price: 39_000) }
    let!(:perfect_low) { create(:car, brand: preferred, price: 31_000) }
    let!(:perfect_unscored) { create(:car, brand: preferred, price: 35_000) }
    let!(:good) { create(:car, brand: preferred, price: 90_000) }
    let!(:unlabelled_scored) { create(:car, brand: other, price: 80_000) }
    let!(:unlabelled_cheap) { create(:car, brand: other, price: 1_000) }
    let!(:unlabelled_dear) { create(:car, brand: other, price: 2_000) }
    let(:rank_scores) { { perfect_high.id => 0.9, perfect_low.id => 0.1, unlabelled_scored.id => 0.99 } }

    it 'is by label, then rank score descending, then price ascending' do
      expect(results).to eq(
        [perfect_high, perfect_low, perfect_unscored, good, unlabelled_scored, unlabelled_cheap, unlabelled_dear]
      )
    end

    it 'breaks ties by id so pages are stable' do
      same_price = create_list(:car, 3, brand: other, price: 1_000)

      expect(results.last(5).first(4)).to eq([unlabelled_cheap, *same_price])
    end
  end

  describe 'filters' do
    let!(:audi) { create(:car, brand: preferred, price: 20_000) }
    let!(:volkswagen_cheap) { create(:car, brand: other, price: 30_000) }
    let!(:volkswagen_dear) { create(:car, brand: other, price: 50_000) }

    it 'returns every car when none is given' do
      expect(results).to contain_exactly(audi, volkswagen_cheap, volkswagen_dear)
    end

    context 'with a query' do
      let(:params) { { query: 'volks' } }

      it 'keeps cars whose brand name contains it, ignoring case' do
        expect(results).to contain_exactly(volkswagen_cheap, volkswagen_dear)
      end
    end

    context 'with price_min and price_max' do
      let(:params) { { price_min: '30000', price_max: '50000' } }

      it 'keeps cars priced within both, inclusive' do
        expect(results).to contain_exactly(volkswagen_cheap, volkswagen_dear)
      end
    end

    context 'with only price_max' do
      let(:params) { { price_max: 30_000 } }

      it 'keeps cars priced up to it' do
        expect(results).to contain_exactly(audi, volkswagen_cheap)
      end
    end

    context 'with values that are not whole numbers or strings' do
      let(:params) { { query: ['x'], price_min: 'abc', price_max: '' } }

      it 'ignores them' do
        expect(results.size).to eq(3)
      end
    end
  end

  describe 'pagination' do
    before { create_list(:car, 25, brand: other) }

    it 'returns 20 cars per page by default' do
      expect(results.size).to eq(20)
    end

    context 'with a later page' do
      let(:params) { { page: '2' } }

      it 'returns the rest' do
        expect(results.size).to eq(5)
      end
    end

    it 'never repeats a car across pages' do
      pages = (1..3).flat_map { |page| described_class.new(user, page: page, per_page: 10).call }

      expect(pages.map(&:id)).to match_array(Car.ids)
    end

    context 'with a page past the end' do
      let(:params) { { page: 99 } }

      it 'returns no cars' do
        expect(results).to be_empty
      end
    end

    context 'with a page below 1' do
      let(:params) { { page: -3, per_page: 5 } }

      it 'returns the first page' do
        expect(results).to eq(described_class.new(user, per_page: 5).call)
      end
    end

    context 'with a per_page above the maximum' do
      let(:params) { { per_page: 10_000 } }

      it 'caps it' do
        stub_const("#{described_class}::MAX_PER_PAGE", 7)

        expect(results.size).to eq(7)
      end
    end
  end

  it 'loads only one page of cars, with their brands, in a fixed number of queries' do
    create_list(:car, 40, brand: other)

    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
      expect(described_class.new(user, per_page: 5).call.size).to eq(5)
    end

    expect(queries.size).to eq(2) # cars, then their brands
    expect(queries.first).to match(/LIMIT/)
  end
end
