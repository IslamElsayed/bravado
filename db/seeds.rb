# frozen_string_literal: true

brands_data = JSON.parse(Rails.root.join('db/brands.json').read)
cars_data = JSON.parse(Rails.root.join('db/cars.json').read)

brands = brands_data.to_h do |brand_item|
  [brand_item['name'], Brand.create!(name: brand_item['name'])]
end

cars_data.each do |car_item|
  Car.create!(
    model: car_item['model'],
    brand: brands.fetch(car_item['brand_name']),
    price: car_item['price']
  )
end

User.create!(
  email: 'example@mail.com',
  preferred_price_range: 35_000...40_000,
  preferred_brands: [brands.fetch('Alfa Romeo'), brands.fetch('Volkswagen')]
)
