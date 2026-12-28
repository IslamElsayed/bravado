# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Brand do
  subject { build(:brand) }

  it { is_expected.to have_many(:cars).dependent(:destroy) }
  it { is_expected.to have_many(:user_preferred_brands).dependent(:destroy) }
  it { is_expected.to validate_presence_of(:name) }
  it { is_expected.to validate_uniqueness_of(:name) }

  it 'can be destroyed while a user prefers it' do
    brand = create(:brand)
    create(:user_preferred_brand, brand: brand)

    expect { brand.destroy! }.to change(UserPreferredBrand, :count).by(-1)
  end
end
