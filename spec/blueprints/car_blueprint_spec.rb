# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CarBlueprint do
  it 'renders the fields the API documents' do
    brand = create(:brand, name: 'Audi')
    car = create(:car, brand: brand, model: 'A4', price: 35_000)
    car.assign_attributes(rank_score: 0.9, label: 'perfect_match')

    expect(JSON.parse(described_class.render(car))).to eq(
      'id' => car.id,
      'brand' => { 'id' => brand.id, 'name' => 'Audi' },
      'model' => 'A4',
      'price' => 35_000,
      'rank_score' => 0.9,
      'label' => 'perfect_match'
    )
  end
end
