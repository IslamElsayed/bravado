# Car market: personalized car search

A Rails API with one endpoint, `GET /v1/cars`, that lists cars for a user,
labelled and ordered by how well each one fits the user's preferred brands
and price range and by a score from an external recommendation service.
It is a take-home assignment; the original brief is reproduced under
[The task](#the-task) at the end.

## Stack

- Ruby 3.4.13 (`.ruby-version`)
- Rails 8.1, API-only (Active Record and Action Controller only)
- PostgreSQL. It is required, not just the default: `users.preferred_price_range`
  is an `int8range` and the search uses range containment (`@>`). CI runs 17.
- [Blueprinter](https://github.com/procore-oss/blueprinter) for the JSON shape
- RSpec, FactoryBot, shoulda-matchers and WebMock for tests; RuboCop for lint

## Setup

```sh
bundle install
cp .env.example .env   # optional, see below
bin/rails db:prepare   # creates the databases, loads the schema and seeds
```

`db:prepare` seeds 40 brands, 186 cars and one user (id 1, prefers Alfa Romeo
and Volkswagen, price range `35_000...40_000`).

Configuration is read from the environment (`.env` is loaded in development
and test):

| Variable | Purpose |
| --- | --- |
| `DATABASE_URL` | e.g. `postgres://postgres:postgres@localhost:5432`; merged over `config/database.yml`, so the database names stay `car_market_development` / `car_market_test` |
| `DATABASE_USERNAME`, `DATABASE_PASSWORD`, `DATABASE_HOST`, `DATABASE_PORT` | the same, as separate variables |
| `RANK_SCORE_API_URL` | the recommendation service. When unset, every car gets `rank_score: null` |

The service URL from the brief
(`https://bravado-images-production.s3.amazonaws.com/recomended_cars.json`) no
longer exists: the bucket returns `404 NoSuchBucket`. With it configured the
API still works, it just logs the failure and returns no scores.

## Running

```sh
bin/rails server
curl 'http://localhost:3000/v1/cars?user_id=1&query=Volks&price_min=35000'
```

### `GET /v1/cars`

| Param | Required | Meaning |
| --- | --- | --- |
| `user_id` | yes | whose preferences and recommendations to use |
| `query` | no | part of a brand name, case-insensitive |
| `price_min`, `price_max` | no | inclusive price bounds, whole numbers |
| `page` | no | page number, default 1 |
| `per_page` | no | page size, default 20, at most 100 |

Values that are not whole numbers are ignored. The response is a JSON array of
`{ id, brand: { id, name }, model, price, rank_score, label }`, where `label` is
`perfect_match`, `good_match` or `null` and the order is label, then
`rank_score` descending (a missing score counts as 0), then price ascending,
then id. A page past the end is an empty array. A missing `user_id` is a `400`
and an unknown one a `404`, both with `{ "error": "..." }`.

## Testing

```sh
RAILS_ENV=test bin/rails db:prepare
bundle exec rspec
bundle exec rubocop
```

The suite never reaches the network: WebMock fails any unstubbed request.
`spec/requests/v1/cars_spec.rb` replays the worked example from the brief
against the real seed data and checks the response matches it.
GitHub Actions (`.github/workflows/ci.yml`) runs RuboCop and RSpec against
PostgreSQL 17 on every push and pull request.

## Design

- `V1::CarsController` resolves the user and passes the filters on; errors are
  mapped to JSON in `ApplicationController`.
- `Cars::SearchService` builds one SQL query that filters, labels, scores,
  orders and pages. The label comes from a join on the user's preferred brands
  plus `preferred_price_range @> price`; the scores are joined in as a literal
  table with `unnest`, since the service returns at most ten per user. Only
  one page of cars is loaded, in two queries (cars, then their brands),
  however many cars match.
- `Cars::RankScoreService` calls the recommendation service with 1s open and
  2s read timeouts. A successful response is cached for a day, matching how
  often the service updates. Any failure (bad status, bad JSON, timeout,
  connection error) is logged, cached for five minutes, and treated as no
  scores, so the search keeps working.
- `Car` has `with_brand_name_like`, `priced_from` and `priced_up_to` scopes,
  and `rank_score` / `label` as non-persisted attributes that the search fills.
- Indexes: `cars (brand_id, price)`, `cars (price)`, and a unique
  `user_preferred_brands (user_id, brand_id)`.

```
app/controllers/v1/cars_controller.rb
app/services/cars/search_service.rb
app/services/cars/rank_score_service.rb
app/blueprints/{car,brand}_blueprint.rb
app/models/{brand,car,user,user_preferred_brand}.rb
db/seeds.rb, db/brands.json, db/cars.json
```

## The task

### Introduction

We want to build a car market platform and provide a personalized selection of cars to our users. There are few main models:

* `Brand(name)` - car brands like Mercedes-Benz, Toyota, Volkswagen, BMW.
* `Car(model_name, brand_id, price)` -  cars for sale.
* `User(email, preferred_price_range)` - our users who want to buy a car.
* `UserPreferredBrand(user_id, brand_id)` - relationship to connect the user and his preferred car brands.

We already prepared rails models and seeds data that you can use but feel free to make any changes here (including model relations, validations, database changes etc).

We also have an external recommendation service with modern AI algorithms. The service provides recommended cars for the user. There is the API endpoint `https://bravado-images-production.s3.amazonaws.com/recomended_cars.json?user_id=<USER_ID>` with the following response schema:

```
[
  {
    car_id: <car id>, # car id from seeds data
    rank_score: <number between 0..1> # the higher, then the car the more relevant to the user
  },
  ...
]
```

The response will contain only the top 10 recommended cars for the user. Like many modern AI algorithms, our service not always work well and sometimes can be unavailable or respond with errors. Also, it's not a real-time solution and has updated data only one time every day.

### Assignment


You need to build API endpoint that will accept the following parameters:

```
{
  "user_id": <user id (required)>
  "query": <car brand name or part of car brand name to filter by (optional)>
  "price_min": <minimum price (optional)>
  "price_max": <maximum price (optional)>
  "page": <page number for pagination (optional, default 1, default page size is 20)>
}
```

The API endpoint should return paginated cars list filtered by params passed with the following rules:

1. Each car should have one of the label:
   * `perfect_match` - cars matched with user preferred car brands ( `user.preferred_brands.include?(car.brand) == true`) and with preferred price (`user.preferred_price_range.include?(car.price) == true`).
   * `good_match` - cars matched only user preferred car brands (`user.preferred_brands.include?(car.brand) == true`).
   * `null` - in other cases
2. Each car should have the `rank_score` field with value from AI service or `null` if there is no data.
3. Cars should be sorted by:
   * `label` (`perfect_match`, `good_match`, `null`)
   * `rank_score` (DESC)
   * `price` (ASC)

Schema of response:
```
[
  {
    "id": <car id>
    "brand": {
      id: <car brand id>,
      name: <car brand name>
    },
    "price": <car price>,
    "rank_score": <rank score>,
    "model": <car model>,
    "label": <perfect_match|good_match|nil>
  },
  ...
]
```

### Example of response

Suppose that the user has preferred brands as `Alfa Romeo` and `Volkswagen` and preferred price `35_000...40_000`. The external recommendation service return for this user following data:
```
[
  { "car_id": 179, "rank_score": 0.945 },
  { "car_id": 5,   "rank_score": 0.4552 },
  { "car_id": 13,  "rank_score": 0.567 },
  { "car_id": 97,  "rank_score": 0.9489 },
  { "car_id": 32,  "rank_score": 0.0967 },
  { "car_id": 176, "rank_score": 0.0353 },
  { "car_id": 177, "rank_score": 0.1657 },
  { "car_id": 36,  "rank_score": 0.7068 },
  { "car_id": 103, "rank_score": 0.4729 }
]
```
Then based on seeds data if you request the API with the following params:
```
{
  "user_id": 1,
  "page": 1
}
```
the response from API should be:
```
[
  {
    "id": 179,
    "brand": {
      "id": 39,
      "name": "Volkswagen"
    },
    "model": "Derby",
    "price": 37230,
    "rank_score": 0.945,
    "label": "perfect_match"
  },
  {
    "id": 5,
    "brand": {
      "id": 2,
      "name": "Alfa Romeo"
    },
    "model": "Arna",
    "price": 39938,
    "rank_score": 0.4552,
    "label": "perfect_match"
  },
  {
    "id": 180,
    "brand": {
      "id": 39,
      "name": "Volkswagen"
    },
    "model": "e-Golf",
    "price": 35131,
    "rank_score": null,
    "label": "perfect_match"
  },
  {
    "id": 181,
    "brand": {
      "id": 39,
      "name": "Volkswagen"
    },
    "model": "Amarok",
    "price": 31743,
    "rank_score": null,
    "label": "good_match"
  },
  {
    "id": 186,
    "brand": {
      "id": 2,
      "name": "Alfa Romeo"
    },
    "model": "Brera",
    "price": 40938,
    "rank_score": null,
    "label": "good_match"
  },
  {
    "id": 97,
    "brand": {
      "id": 20,
      "name": "Lexus"
    },
    "model": "IS 220",
    "price": 39858,
    "rank_score": 0.9489,
    "label": null
  },
  {
    "id": 36,
    "brand": {
      "id": 6,
      "name": "Buick"
    },
    "model": "GL 8",
    "price": 86657,
    "rank_score": 0.7068,
    "label": null
  },
  {
    "id": 13,
    "brand": {
      "id": 3,
      "name": "Audi"
    },
    "model": "90",
    "price": 56959,
    "rank_score": 0.567,
    "label": null
  },
  {
    "id": 103,
    "brand": {
      "id": 22,
      "name": "Lotus"
    },
    "model": "Eclat",
    "price": 48953,
    "rank_score": 0.4729,
    "label": null
  },
  {
    "id": 177,
    "brand": {
      "id": 38,
      "name": "Toyota"
    },
    "model": "Allion",
    "price": 40687,
    "rank_score": 0.1657,
    "label": null
  },
  {
    "id": 32,
    "brand": {
      "id": 6,
      "name": "Buick"
    },
    "model": "Verano",
    "price": 21739,
    "rank_score": 0.0967,
    "label": null
  },
  {
    "id": 176,
    "brand": {
      "id": 37,
      "name": "Suzuki"
    },
    "model": "Kizashi",
    "price": 40181,
    "rank_score": 0.0353,
    "label": null
  },
  {
    "id": 113,
    "brand": {
      "id": 24,
      "name": "Mazda"
    },
    "model": "3",
    "price": 1542,
    "rank_score": null,
    "label": null
  },
  {
    "id": 100,
    "brand": {
      "id": 20,
      "name": "Lexus"
    },
    "model": "RX 300",
    "price": 1972,
    "rank_score": null,
    "label": null
  },
  {
    "id": 184,
    "brand": {
      "id": 40,
      "name": "Volvo"
    },
    "model": "610",
    "price": 3560,
    "rank_score": null,
    "label": null
  },
  {
    "id": 142,
    "brand": {
      "id": 31,
      "name": "Ram"
    },
    "model": "Promaster City",
    "price": 3687,
    "rank_score": null,
    "label": null
  },
  {
    "id": 120,
    "brand": {
      "id": 26,
      "name": "Mercury"
    },
    "model": "Marauder",
    "price": 3990,
    "rank_score": null,
    "label": null
  },
  {
    "id": 109,
    "brand": {
      "id": 23,
      "name": "Maserati"
    },
    "model": "Levante",
    "price": 4243,
    "rank_score": null,
    "label": null
  },
  {
    "id": 89,
    "brand": {
      "id": 16,
      "name": "Infiniti"
    },
    "model": "M25",
    "price": 4372,
    "rank_score": null,
    "label": null
  },
  {
    "id": 164,
    "brand": {
      "id": 35,
      "name": "Smart"
    },
    "model": "Forfour",
    "price": 4391,
    "rank_score": null,
    "label": null
  }
]
```

If you add `"query": "Volks"` parameter to the request then only cars with a brand name that includes `Volks` should be in the response. The same logic for `price_min` and `price_max`.

### Criteria for evaluation

* API endpoint should work fast with growing data in DB
* The code should be decomposed to make changes easily
* Test coverage to be sure that everything works well

### Notes

You can use any gems and make any changes in the repo.

### Attention

Please don't open any PRs in this repository. The best way is just to send an archive with your code to us.
