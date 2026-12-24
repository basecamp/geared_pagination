require 'active_support/core_ext/module/deprecation'

module GearedPagination
  class Page
    attr_reader :recordset

    def initialize(portion, from:)
      @portion, @recordset = portion, from
    end

    def number
      @portion.page_number
    end

    def records
      @records ||= @portion.from(recordset.records)
    end


    def used?
      records.load.any?
    end

    def empty?
      records.load.none?
    end


    def first?
      number == 1
    end

    def only?
      recordset.page_count == 1
    end

    def last?
      number == recordset.page_count
    end

    def before_last?
      number < recordset.page_count
    end

    # An offset's page is past the end by its number, so its records needn't load. A cursor's list can grow or
    # shrink while it's read, so only its records tell, and #next_param loads those anyway.
    def past_the_end?
      if recordset.orders.none?
        number > recordset.page_count
      else
        empty?
      end
    end


    def next_param
      @portion.next_param recordset.records
    end

    alias_method :next_number, :next_param
    if GearedPagination.rails_7_1?
      deprecate next_number: "use #next_param instead", deprecator: GearedPagination.deprecator
    else
      deprecate next_number: "use #next_param instead"
    end


    def cache_key
      "page/#{@portion.cache_key}"
    end
  end
end
