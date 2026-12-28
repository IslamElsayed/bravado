# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Car do
  it { is_expected.to belong_to(:brand) }
  it { is_expected.to validate_presence_of(:model) }
  it { is_expected.to validate_presence_of(:price) }
  it { is_expected.to validate_numericality_of(:price).is_greater_than(0) }

  it 'does not store rank_score or label' do
    expect(described_class.column_names).not_to include('rank_score', 'label')
    expect(build(:car)).to have_attributes(rank_score: nil, label: nil)
  end

  describe '.with_brand_name_like' do
    let!(:volkswagen) { create(:car, brand: create(:brand, name: 'Volkswagen')) }

    before { create(:car, brand: create(:brand, name: 'Volvo')) }

    it 'matches part of the brand name, ignoring case' do
      expect(described_class.with_brand_name_like('volks')).to contain_exactly(volkswagen)
    end

    it 'treats LIKE wildcards in the query literally' do
      expect(described_class.with_brand_name_like('Vo%o')).to be_empty
    end
  end

  describe 'price scopes' do
    let!(:cheap) { create(:car, price: 10_000) }
    let!(:mid) { create(:car, price: 20_000) }
    let!(:dear) { create(:car, price: 30_000) }

    it 'includes the bounds' do
      expect(described_class.priced_from(20_000)).to contain_exactly(mid, dear)
      expect(described_class.priced_up_to(20_000)).to contain_exactly(cheap, mid)
    end
  end
end
