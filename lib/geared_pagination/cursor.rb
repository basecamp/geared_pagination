require 'base64'
require 'active_support/json'
require 'active_support/core_ext/object/acts_like'
require 'geared_pagination/invalid_page_param'

module GearedPagination
  class Cursor
    ATTRIBUTES = %w[ page_number values ]

    class << self
      # A param that isn't a cursor at all (not Base64, not JSON) reads as the first page, as a page number
      # sent to a cursor-paginated action does. A cursor that decodes but isn't the shape #encode writes,
      # or a param that is neither a string nor a page number, raises InvalidPageParam.
      def from_param(key)
        case key
        when nil, Integer then new
        when String       then key.blank? ? new : decode_or_first(key)
        else raise InvalidPageParam, "Expected a cursor or a page number, got #{key.class}"
        end
      end

      def decode(key)
        attributes = ActiveSupport::JSON.decode(Base64.urlsafe_decode64(key))

        if well_formed?(attributes)
          new **attributes.deep_symbolize_keys
        else
          raise InvalidPageParam, "Malformed cursor"
        end
      end

      def encode(page_number: 1, values: {})
        Base64.urlsafe_encode64 ActiveSupport::JSON.encode(page_number: page_number, values: values)
      end

      private
        def decode_or_first(key)
          decode(key)
        rescue ArgumentError, JSON::ParserError
          new
        end

        def well_formed?(attributes)
          attributes.is_a?(Hash) && (attributes.keys - ATTRIBUTES).none? &&
            attributes.fetch("page_number", 1).is_a?(Integer) &&
            well_formed_values?(attributes.fetch("values", {}))
        end

        def well_formed_values?(values)
          values.is_a?(Hash) && values.values.all? { |value| scalar?(value) }
        end

        def scalar?(value)
          case value
          when nil, true, false, String, Integer then true
          when Float then value.finite?
          else value.acts_like?(:time) || value.acts_like?(:date)
          end
        end
    end

    attr_reader :values

    def initialize(page_number: 1, values: {})
      @page_number, @values = page_number, values
    end

    def page_number
      @page_number > 0 ? @page_number : 1
    end

    def fetch(attribute)
      values.fetch(attribute)
    end

    def include?(attribute)
      values.include?(attribute)
    end
  end
end
