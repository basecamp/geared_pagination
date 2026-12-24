require 'test_helper'
require 'active_support/core_ext/string/inquiry'
require 'geared_pagination/headers'
require 'geared_pagination/recordset'

class GearedPagination::HeadersTest < ActiveSupport::TestCase
  Request    = Struct.new(:url, :format)
  Controller = Struct.new(:request, :headers)

  # Records from somewhere other than Active Record, with only what offset pagination calls.
  SearchResults = Struct.new(:count) do
    def offset(*) = self
    def limit(*) = self
    def unscope(*) = self
    def each(&) = [].each(&)
  end

  # A page that counts nothing, so it can only answer +last?+.
  class UncountedPage < GearedPagination::Page
    def initialize(number, records:, last:)
      @number, @records, @last = number, records, last
    end

    attr_reader :number, :records

    def last? = @last
    def next_param = number + 1
    def recordset = Struct.new(:records_count).new(3)
  end

  setup do
    create_recordings

    @controller_serving_json = Controller.new(Request.new("http://example.com/recordset.json", "json".inquiry), {})
    @controller_serving_html = Controller.new(Request.new("http://example.com/recordset", "html".inquiry), {})

    @single_page_recordset = GearedPagination::Recordset.new(Recording.all, per_page: 1000)
    @many_page_recordset   = GearedPagination::Recordset.new(Recording.all, per_page: 1)
  end

  test "total count" do
    GearedPagination::Headers.new(page: @many_page_recordset.page(1), controller: @controller_serving_json).apply
    assert_equal Recording.all.count.to_s, @controller_serving_json.headers["X-Total-Count"]
  end

  test "no link for html requests" do
    GearedPagination::Headers.new(page: @many_page_recordset.page(1), controller: @controller_serving_html).apply
    assert @controller_serving_html.headers["Link"].nil?
  end

  test "no link for json request with single page" do
    GearedPagination::Headers.new(page: @single_page_recordset.page(1), controller: @controller_serving_json).apply
    assert @controller_serving_json.headers["Link"].nil?
  end

  test "links for json request with multiple pages" do
    GearedPagination::Headers.new(page: @many_page_recordset.page(1), controller: @controller_serving_json).apply
    assert_equal '<http://example.com/recordset.json?page=2>; rel="next"',
      @controller_serving_json.headers["Link"]

    GearedPagination::Headers.new(page: @many_page_recordset.page(2), controller: @controller_serving_json).apply
    assert_equal '<http://example.com/recordset.json?page=3>; rel="next"',
      @controller_serving_json.headers["Link"]
  end

  test "no link for json request with multiple pages on last page" do
    GearedPagination::Headers.new(page: @many_page_recordset.page(Recording.all.count), controller: @controller_serving_json).apply
    assert @controller_serving_json.headers["Link"].nil?
  end

  test "link keeps every value of a repeated param" do
    controller = Controller.new(Request.new("http://example.com/recordset.json?ids%5B%5D=1&ids%5B%5D=2&page=1&q=a", "json".inquiry), {})
    GearedPagination::Headers.new(page: @many_page_recordset.page(1), controller: controller).apply
    assert_equal '<http://example.com/recordset.json?ids%5B%5D=1&ids%5B%5D=2&q=a&page=2>; rel="next"',
      controller.headers["Link"]
  end

  test "no link for json request past the last page" do
    GearedPagination::Headers.new(page: @many_page_recordset.page(Recording.all.count + 1), controller: @controller_serving_json).apply
    assert_nil @controller_serving_json.headers["Link"]
  end

  test "link for json request past the page count while a shrinking cursor list still has records" do
    page = GearedPagination::Recordset.new(Recording.all, ordered_by: { number: :asc }, per_page: 40).page(nil)
    page = GearedPagination::Recordset.new(Recording.all, ordered_by: { number: :asc }, per_page: 40).page(page.next_param)
    third_page_param = page.next_param
    Recording.where(number: ..80).delete_all

    page = GearedPagination::Recordset.new(Recording.all, ordered_by: { number: :asc }, per_page: 40).page(third_page_param)
    GearedPagination::Headers.new(page: page, controller: @controller_serving_json).apply
    assert_equal (81..120).to_a, page.records.map(&:number)
    assert_equal %(<http://example.com/recordset.json?page=#{CGI.escape(page.next_param)}>; rel="next"),
      @controller_serving_json.headers["Link"]

    page = GearedPagination::Recordset.new(Recording.all, ordered_by: { number: :asc }, per_page: 40).page(page.next_param)
    controller = Controller.new(Request.new("http://example.com/recordset.json", "json".inquiry), {})
    GearedPagination::Headers.new(page: page, controller: controller).apply
    assert_empty page.records
    assert_nil controller.headers["Link"]
  end

  test "no link past the last page of records that aren't an Active Record relation" do
    recordset = GearedPagination::Recordset.new(SearchResults.new(2), per_page: 1)
    GearedPagination::Headers.new(page: recordset.page(3), controller: @controller_serving_json).apply
    assert_nil @controller_serving_json.headers["Link"]
  end

  test "a page class of the app's own needs only last?" do
    GearedPagination::Headers.new(page: UncountedPage.new(2, records: [ 1 ], last: false), controller: @controller_serving_json).apply
    assert_equal '<http://example.com/recordset.json?page=3>; rel="next"', @controller_serving_json.headers["Link"]

    controller = Controller.new(Request.new("http://example.com/recordset.json", "json".inquiry), {})
    GearedPagination::Headers.new(page: UncountedPage.new(3, records: [ 1 ], last: true), controller: controller).apply
    assert_nil controller.headers["Link"]
  end

  test "link from an empty page of the app's own that isn't the last" do
    GearedPagination::Headers.new(page: UncountedPage.new(2, records: [], last: false), controller: @controller_serving_json).apply
    assert_equal '<http://example.com/recordset.json?page=3>; rel="next"', @controller_serving_json.headers["Link"]
  end

  test "an offset's records aren't loaded within the page count" do
    [ 1, 2, Recording.count ].each do |number|
      page = @many_page_recordset.page(number)
      GearedPagination::Headers.new(page: page, controller: @controller_serving_json).apply
      assert_not page.records.loaded?, "Loaded page #{number}"
    end
  end

  test "link from an offset's page past the page count that still has records" do
    assert_equal Recording.count, @many_page_recordset.page_count
    2.times { |i| Recording.create!(number: 1_000 + i) }
    GearedPagination::Headers.new(page: @many_page_recordset.page(Recording.count), controller: @controller_serving_json).apply
    assert_not_nil @controller_serving_json.headers["Link"]
  end

  test "no link past the last page of a page an app wraps" do
    page = SimpleDelegator.new(@many_page_recordset.page(Recording.count + 1))
    GearedPagination::Headers.new(page: page, controller: @controller_serving_json).apply
    assert_nil @controller_serving_json.headers["Link"]
  end

  test "no link from an empty cursor page within the page count, which would start the list over" do
    page = GearedPagination::Recordset.new(Recording.all, ordered_by: { number: :asc }, per_page: 40).page(nil)
    second_page_param = page.next_param
    Recording.where(number: 41..).update_all("number = -number")

    page = GearedPagination::Recordset.new(Recording.all, ordered_by: { number: :asc }, per_page: 40).page(second_page_param)
    GearedPagination::Headers.new(page: page, controller: @controller_serving_json).apply
    assert_operator page.number, :<, page.recordset.page_count
    assert_empty page.records
    assert_nil @controller_serving_json.headers["Link"]
  end
end
