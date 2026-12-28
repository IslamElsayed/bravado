# frozen_string_literal: true

require 'rails_helper'

RSpec.describe UserPreferredBrand do
  subject { build(:user_preferred_brand) }

  it { is_expected.to belong_to(:user) }
  it { is_expected.to belong_to(:brand) }
  it { is_expected.to validate_uniqueness_of(:brand_id).scoped_to(:user_id) }
end
