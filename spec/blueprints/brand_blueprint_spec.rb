# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BrandBlueprint do
  it 'renders id and name' do
    brand = create(:brand, name: 'Audi')

    expect(JSON.parse(described_class.render(brand))).to eq('id' => brand.id, 'name' => 'Audi')
  end
end
