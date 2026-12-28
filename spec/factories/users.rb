# frozen_string_literal: true

FactoryBot.define do
  factory :user do
    sequence(:email) { |n| "user#{n}@example.com" }
    preferred_price_range { 30_000..40_000 }
  end
end
