# frozen_string_literal: true

# Pagination runs against ActiveRecord relations so the database applies
# LIMIT/OFFSET. The array extra is deliberately not loaded: paginating an array
# would mean loading every matching row first.
require 'pagy/extras/overflow'

Pagy::DEFAULT[:overflow] = :empty_page
