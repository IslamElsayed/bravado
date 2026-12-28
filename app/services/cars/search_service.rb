# frozen_string_literal: true

module Cars
  # Filters, labels, ranks and pages cars for one user in a single SQL query,
  # so the cost of a request follows the page size rather than the match size.
  class SearchService
    DEFAULT_PER_PAGE = 20
    MAX_PER_PAGE = 100

    BRAND_MATCH = 'upb.brand_id IS NOT NULL'
    PRICE_MATCH = 'users.preferred_price_range @> cars.price::bigint'

    # 0 = perfect_match, 1 = good_match, 2 = no label; the primary sort key.
    LABEL_RANK_SQL = <<~SQL.squish
      CASE WHEN #{BRAND_MATCH} AND #{PRICE_MATCH} THEN 0
           WHEN #{BRAND_MATCH} THEN 1
           ELSE 2
      END
    SQL

    LABEL_SQL = <<~SQL.squish
      CASE #{LABEL_RANK_SQL} WHEN 0 THEN 'perfect_match' WHEN 1 THEN 'good_match' END
    SQL

    # A car without a score sorts as if it scored 0. The id makes the order
    # total, so OFFSET pagination never repeats or skips a car between pages.
    ORDER_SQL = "#{LABEL_RANK_SQL}, COALESCE(rs.rank_score, 0) DESC, cars.price ASC, cars.id ASC".freeze

    def initialize(user, query: nil, price_min: nil, price_max: nil, page: nil, per_page: nil)
      @user = user
      @query = query.presence if query.is_a?(String)
      @price_min = to_integer(price_min)
      @price_max = to_integer(price_max)
      @page = [to_integer(page) || 1, 1].max
      @per_page = (to_integer(per_page) || DEFAULT_PER_PAGE).clamp(1, MAX_PER_PAGE)
    end

    def call
      filtered
        .joins(user_join, preferred_brands_join, rank_scores_join)
        .select('cars.*', "#{LABEL_SQL} AS label", 'rs.rank_score AS rank_score')
        .order(Arel.sql(ORDER_SQL))
        .limit(@per_page)
        .offset((@page - 1) * @per_page)
        .preload(:brand)
        .to_a
    end

    private

    def filtered
      scope = Car.all
      scope = scope.with_brand_name_like(@query) if @query
      scope = scope.priced_from(@price_min) if @price_min
      scope = scope.priced_up_to(@price_max) if @price_max
      scope
    end

    def user_join
      sanitize('INNER JOIN users ON users.id = ?', @user.id)
    end

    def preferred_brands_join
      sanitize('LEFT JOIN user_preferred_brands upb ON upb.brand_id = cars.brand_id AND upb.user_id = ?', @user.id)
    end

    # The service returns at most ten scores per user, so they are joined in as
    # a literal table. With no scores this is unnest(ARRAY[NULL], ARRAY[NULL]),
    # a single NULL row that matches no car.
    def rank_scores_join
      scores = RankScoreService.fetch_rank_scores(@user.id)
      sanitize(
        'LEFT JOIN unnest(ARRAY[?]::bigint[], ARRAY[?]::float[]) AS rs(car_id, rank_score) ON rs.car_id = cars.id',
        scores.keys, scores.values
      )
    end

    def sanitize(sql, *values)
      ActiveRecord::Base.sanitize_sql_array([sql, *values])
    end

    def to_integer(value)
      Integer(value.to_s, 10, exception: false) if value.present?
    end
  end
end
