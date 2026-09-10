# frozen_string_literal: true

module Cars
  # Personalized car search.
  #
  # Labelling, ranking, ordering and pagination all happen in one SQL
  # statement, so the cost of a request is proportional to the page size rather
  # than to the number of cars that match the filters. Only the rows that are
  # actually returned are ever instantiated.
  class SearchService
    include Pagy::Backend

    DEFAULT_PAGE = 1
    DEFAULT_PER_PAGE = 20
    MAX_PER_PAGE = 100

    # A car is a `perfect_match` when its brand is one the user prefers and its
    # price falls inside their preferred range, and a `good_match` when only the
    # brand matches. `preferred_price_range` is an `int8range`, so containment is
    # the range operator rather than a pair of comparisons.
    MATCHES_BRAND = 'upb.brand_id IS NOT NULL'
    MATCHES_PRICE = 'users.preferred_price_range @> cars.price::int8'

    LABEL_SQL = <<~SQL.squish
      CASE WHEN #{MATCHES_BRAND} AND #{MATCHES_PRICE} THEN 'perfect_match'
           WHEN #{MATCHES_BRAND} THEN 'good_match'
      END AS computed_label
    SQL

    LABEL_PRIORITY_SQL = <<~SQL.squish
      CASE WHEN #{MATCHES_BRAND} AND #{MATCHES_PRICE} THEN 0
           WHEN #{MATCHES_BRAND} THEN 1
           ELSE 2
      END AS label_priority
    SQL

    # `COALESCE` rather than `NULLS LAST`: a car with no rank score sorts as if
    # it scored zero, which is what comparing `nil.to_f` used to do.
    ORDER_SQL = 'label_priority ASC, COALESCE(rs.rank_score, 0) DESC, cars.price ASC'

    # Zero rows, but with the column types the join needs.
    EMPTY_RANK_SCORES = <<~SQL.squish
      LEFT JOIN (SELECT NULL::bigint AS car_id, NULL::float AS rank_score WHERE FALSE) rs
             ON rs.car_id = cars.id
    SQL

    def initialize(user, params)
      @user = user
      @params = params
    end

    def call
      filtered = filtered_scope
      _pagy, cars = pagy(ranked_scope(filtered), page: page, items: per_page, count: filtered.count(:all))
      expose_computed_columns(cars)
    rescue Pagy::OverflowError
      []
    end

    private

    def filtered_scope
      Car.ransack(search_params).result
    end

    def ranked_scope(scope)
      scope.joins(user_join, preferred_brands_join, rank_scores_join)
           .preload(:brand)
           .select('cars.*', LABEL_SQL, LABEL_PRIORITY_SQL, 'rs.rank_score::float AS computed_rank_score')
           .order(Arel.sql(ORDER_SQL))
    end

    # The single `users` row carries the preferred price range into the query.
    def user_join
      sanitize(['INNER JOIN users ON users.id = ?', @user.id])
    end

    def preferred_brands_join
      sanitize(
        ['LEFT JOIN user_preferred_brands upb ON upb.brand_id = cars.brand_id AND upb.user_id = ?', @user.id]
      )
    end

    # The recommendation service returns at most ten cars per user, so the
    # scores are small enough to join in as a literal table.
    def rank_scores_join
      return EMPTY_RANK_SCORES if rank_scores.empty?

      sanitize(
        ['LEFT JOIN unnest(ARRAY[?]::bigint[], ARRAY[?]::float[]) AS rs(car_id, rank_score) ON rs.car_id = cars.id',
         rank_scores.keys, rank_scores.values]
      )
    end

    def rank_scores
      @rank_scores ||= RankScoreService.fetch_rank_scores(@user.id).each_with_object({}) do |score, scores|
        car_id = score['car_id']
        rank_score = score['rank_score']
        scores[car_id.to_i] = rank_score.to_f if car_id.present? && rank_score.present?
      end
    end

    # `rank_score` and `label` are plain accessors on `Car`, so the values the
    # query computed are copied onto them. This runs over one page of results,
    # never the whole match set.
    def expose_computed_columns(cars)
      cars.each do |car|
        car.rank_score = car[:computed_rank_score]
        car.label = car[:computed_label]
      end
    end

    def search_params
      {
        brand_name_cont: @params.dig(:q, :brand_name_cont),
        price_gteq: @params.dig(:q, :price_gteq),
        price_lteq: @params.dig(:q, :price_lteq)
      }
    end

    def page
      [@params[:page].presence.to_i, DEFAULT_PAGE].max
    end

    # Capped, so a request cannot ask for the whole table in one page.
    def per_page
      requested = @params[:per_page].presence&.to_i || DEFAULT_PER_PAGE
      requested.clamp(1, MAX_PER_PAGE)
    end

    def sanitize(statement)
      ActiveRecord::Base.sanitize_sql_array(statement)
    end
  end
end
