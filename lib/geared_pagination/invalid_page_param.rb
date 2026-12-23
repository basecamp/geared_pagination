module GearedPagination
  # The page param doesn't describe a page: a cursor whose contents aren't the shape this gem encodes,
  # or a param that is neither a cursor nor a page number. The engine maps it to 400 Bad Request.
  class InvalidPageParam < StandardError
  end
end
