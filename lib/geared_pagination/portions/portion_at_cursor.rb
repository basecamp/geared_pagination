require 'geared_pagination/ratios'
require 'geared_pagination/cursor'
require 'geared_pagination/invalid_page_param'
require 'active_support/core_ext/array'

module GearedPagination
  class PortionAtCursor
    attr_reader :cursor, :orders, :ratios
    delegate :page_number, to: :cursor

    def initialize(cursor: Cursor.new, ordered_by:, per_page: Ratios.new)
      @cursor, @orders, @ratios = cursor, ordered_by, per_page
    end

    def from(scope)
      @froms ||= {}
      @froms[scope] ||= begin
        if scope.order_values.none? && scope.limit_value.nil?
          selection_from(scope).order(orderings).limit(limit)
        else
          raise ArgumentError, "Can't paginate relation with ORDER BY or LIMIT clauses (got #{scope.to_sql})"
        end
      end
    end

    def next_param(scope)
      Cursor.encode page_number: page_number + 1, values: from(scope).last&.slice(*attributes) || {}
    end


    def cache_key
      "#{page_number}:#{ratios.cache_key}"
    end

    private
      def selection_from(scope)
        Selection.new(scope, orders).from(cursor)
      end

      def orderings
        orders.map { |order| [ order.attribute, order.direction ] }.to_h
      end

      def limit
        ratios[page_number]
      end

      def attributes
        orders.collect(&:attribute)
      end


      class Selection
        attr_reader :scope, :orders

        def initialize(scope, orders)
          @scope, @orders = scope, orders
        end

        def from(cursor)
          if condition = condition_on(cursor)
            scope.where(condition)
          else
            scope.all
          end
        end

        private
          delegate :table, to: :scope

          def condition_on(cursor)
            conditions_on(cursor).reduce { |left, right| left.or(right) }
          end

          def conditions_on(cursor)
            if orders.all? { |order| cursor.include?(order.attribute) }
              ensure_serializable cursor
              matches.collect { |match| match.condition_on(table, cursor) }
            else
              []
            end
          end

          # A cursor value the attribute's type can't take to the database (an integer past its column's range,
          # an object for a timestamp) would fail when the query is built, so it is refused as a malformed page
          # param instead.
          def ensure_serializable(cursor)
            if order = orders.find { |order| !serializable?(order.attribute, cursor.fetch(order.attribute)) }
              raise InvalidPageParam, "Cursor value for #{order.attribute} doesn't fit its type"
            end
          end

          def serializable?(attribute, value)
            type = type_for(attribute)
            type.serializable?(value) && database_value?(value, type.serialize(value))
          rescue ArgumentError, TypeError, RangeError
            false
          end

          def type_for(attribute)
            table.able_to_type_cast? ? table.type_for_attribute(attribute) : ActiveModel::Type.default_value
          end

          # An array or object becomes a database value only for a type that takes one, as a PostgreSQL array
          # or jsonb column does. A scalar type casts it to nil, or leaves it as it is, which can't be quoted.
          def database_value?(value, serialized)
            !container?(serialized) && (!container?(value) || !serialized.nil?)
          end

          def container?(value)
            value.is_a?(Hash) || value.is_a?(Array)
          end

          def matches
            orders.size.downto(1).collect { |i| Match.new(orders[i - 1], orders.take(i - 1)) }
          end
      end

      class Match
        attr_reader :head, :tail

        def initialize(head, tail)
          @head, @tail = head, tail
        end

        def condition_on(table, cursor)
          conditions_on(table, cursor).reduce { |left, right| left.and(right) }
        end

        private
          def conditions_on(table, cursor)
            predicates.collect { |predicate| predicate.condition_on(table, cursor.fetch(predicate.attribute)) }
          end

          def predicates
            tail.collect { |order| Equal.new(order) }.including(Inequal.new(head))
          end
      end

      class Predicate
        attr_reader :order
        delegate :attribute, to: :order

        def initialize(order)
          @order = order
        end

        def condition_on(table, value)
          raise NotImplementedError
        end
      end

      class Equal < Predicate
        def condition_on(table, value)
          table[attribute].eq(value)
        end
      end

      class Inequal < Predicate
        def condition_on(table, value)
          if order.asc?
            table[attribute].gt(value)
          else
            table[attribute].lt(value)
          end
        end
      end
  end
end
