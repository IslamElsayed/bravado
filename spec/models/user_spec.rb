# frozen_string_literal: true

require 'rails_helper'

RSpec.describe User do
  it { is_expected.to have_many(:user_preferred_brands).dependent(:destroy) }
  it { is_expected.to have_many(:preferred_brands).through(:user_preferred_brands).source(:brand) }

  it 'stores the preferred price range as a range' do
    user = create(:user, preferred_price_range: 35_000...40_000)

    expect(user.reload.preferred_price_range).to eq(35_000...40_000)
  end
end
