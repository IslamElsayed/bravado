# frozen_string_literal: true

FactoryBot.define do
  factory :car do
    brand
    model { 'A4' }
    price { 35_000 }
  end
end
