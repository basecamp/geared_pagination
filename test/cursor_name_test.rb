require 'test_helper'
require 'active_support/core_ext/string/inquiry'
require 'geared_pagination/headers'
require 'geared_pagination/recordset'

class GearedPagination::CursorNameTest < ActiveSupport::TestCase
  Request    = Struct.new(:url, :format)
  Controller = Struct.new(:request, :headers)

  setup do
    create_recordings
    GearedPagination.configure { |config| config.cursor_name = :cursor }

    @controller_serving_json = Controller.new(Request.new("http://example.com/recordset.json", "json".inquiry), {})
    @controller_serving_html = Controller.new(Request.new("http://example.com/recordset", "html".inquiry), {})

    @single_page_recordset = GearedPagination::Recordset.new(Recording.all, per_page: 1000)
    @many_page_recordset   = GearedPagination::Recordset.new(Recording.all, per_page: 1)
  end

  teardown do
    GearedPagination.configure { |config| config.cursor_name = :page }
  end

  test "total count with custom cursor name" do
    GearedPagination::Headers.new(page: @many_page_recordset.page(1), controller: @controller_serving_json).apply
    assert_equal Recording.all.count.to_s, @controller_serving_json.headers["X-Total-Count"]
  end

  test "no link for html requests with custom cursor name" do
    GearedPagination::Headers.new(page: @many_page_recordset.page(1), controller: @controller_serving_html).apply
    assert @controller_serving_html.headers["Link"].nil?
  end

  test "no link for json request with single page with custom cursor name" do
    GearedPagination::Headers.new(page: @single_page_recordset.page(1), controller: @controller_serving_json).apply
    assert @controller_serving_json.headers["Link"].nil?
  end

  test "links for json request with multiple pages with custom cursor name" do
    GearedPagination::Headers.new(page: @many_page_recordset.page(1), controller: @controller_serving_json).apply
    assert_equal '<http://example.com/recordset.json?cursor=2>; rel="next"',
      @controller_serving_json.headers["Link"]

    GearedPagination::Headers.new(page: @many_page_recordset.page(2), controller: @controller_serving_json).apply
    assert_equal '<http://example.com/recordset.json?cursor=3>; rel="next"',
      @controller_serving_json.headers["Link"]
  end

  test "link replaces the current cursor with the next one" do
    controller = Controller.new(Request.new("http://example.com/recordset.json?cursor=2&q=ruby", "json".inquiry), {})

    GearedPagination::Headers.new(page: @many_page_recordset.page(2), controller: controller).apply
    assert_equal '<http://example.com/recordset.json?cursor=3&q=ruby>; rel="next"', controller.headers["Link"]
  end

  test "no link for json request with multiple pages on last page with custom cursor name" do
    GearedPagination::Headers.new(page: @many_page_recordset.page(Recording.all.count), controller: @controller_serving_json).apply
    assert @controller_serving_json.headers["Link"].nil?
  end
end

class GearedPagination::CursorNameControllerTest < ActionController::TestCase
  tests RecordingsController

  setup do
    create_recordings
    GearedPagination.configure { |config| config.cursor_name = :cursor }
  end

  teardown do
    GearedPagination.configure { |config| config.cursor_name = :page }
  end

  test "current page is read from the custom cursor param" do
    get :index, params: { cursor: 2 }, format: 'json'
    assert_equal '<http://test.host/recordings.json?cursor=3>; rel="next"', response.headers["Link"]
  end
end
