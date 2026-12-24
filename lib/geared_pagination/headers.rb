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
          h["Link"] = next_page_link_header if more_records?
        end
      end

      def applicable?
        request.format&.json?
      end

      # A cursor's list can shrink while it's read, leaving records on a page past the page count.
      def more_records?
        page.before_last? || (!page.last? && page.recordset.orders.any? && page.used?)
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
