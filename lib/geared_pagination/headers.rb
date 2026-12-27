require 'addressable/uri'

module GearedPagination
  class Headers
    def initialize(page:, controller:)
      @page, @controller = page, controller
    end

    def apply
      controller.headers.update(headers) if applicable?
    end

    private
      attr_reader :page, :controller
      delegate :request, to: :controller

      def headers
        Hash.new.tap do |h|
          h["X-Total-Count"] = page.recordset.records_count.to_s
          h["Link"] = next_page_link_header unless page.last? || past_the_end?
        end
      end

      def applicable?
        request.format&.json?
      end

      # Without records, there's nothing after either. They're only asked for when the page's number can't tell:
      # past the page count, which can miss some, or at a cursor, whose list can grow or shrink while it's read
      # and whose records #next_param loads anyway. Any other page may not have loaded its records, as for a 304.
      #
      # A page that counts some other way than by a Recordset is an app's own, and only its +last?+ is asked: an
      # empty one needn't be the end, as when a search leaves out hits whose records are gone.
      def past_the_end?
        page.recordset.is_a?(Recordset) && (cursor? || past_the_count?) && page.records.each.none?
      end

      def cursor?
        page.recordset.orders.any?
      end

      def past_the_count?
        page.number > page.recordset.page_count
      end

      def next_page_link_header
        link_header(rel: :next, page: page.next_param).to_s
      end

      def link_header(rel:, page:)
        %{<#{uri(page: page)}>; rel="#{rel}"}
      end

      def uri(page:)
        Addressable::URI.parse(request.url).tap do |uri|
          # Pairs, not a hash, which would keep only the last value of a repeated param like ids[].
          uri.query_values = (uri.query_values(Array) || []).reject { |name, _| name == "page" } << [ "page", page ]
        end.to_s
      end
  end
end
