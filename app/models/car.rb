# frozen_string_literal: true

class Car < ApplicationRecord
  belongs_to :brand

  # Not stored: Cars::SearchService selects both for the user it searches for.
  attribute :rank_score, :float
  attribute :label, :string

  validates :model, presence: true
  validates :price, presence: true, numericality: { greater_than: 0 }

  scope :with_brand_name_like, lambda { |query|
    joins(:brand).where('brands.name ILIKE ?', "%#{sanitize_sql_like(query)}%")
  }
  scope :priced_from, ->(min) { where(price: min..) }
  scope :priced_up_to, ->(max) { where(price: ..max) }
end
