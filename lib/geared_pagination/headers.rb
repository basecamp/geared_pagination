require 'addressable/uri'
require 'geared_pagination/page'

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

      # An app's own page class answers with +last?+ alone. It may count its pages some other way, and an empty
      # page of its own needn't be the end, as when a search leaves out hits whose records are gone.
      def past_the_end?
        page.instance_of?(Page) && page.past_the_end?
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
