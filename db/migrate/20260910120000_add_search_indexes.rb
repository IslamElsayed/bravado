# frozen_string_literal: true

class AddSearchIndexes < ActiveRecord::Migration[6.1]
  def change
    # Car search filters on brand and orders by price; the existing
    # single-column price index only serves price-only filters.
    add_index :cars, %i[brand_id price]

    # The labelling join must not multiply rows, and a user preferring the same
    # brand twice is meaningless.
    add_index :user_preferred_brands, %i[user_id brand_id], unique: true
  end
end
