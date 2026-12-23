require 'test_helper'
require 'base64'

class GearedPagination::InvalidPageParamTest < ActionDispatch::IntegrationTest
  setup :create_recordings

  setup do
    @show_exceptions = Rails.application.env_config["action_dispatch.show_exceptions"]
    Rails.application.env_config["action_dispatch.show_exceptions"] = :rescuable
  end

  teardown do
    Rails.application.env_config["action_dispatch.show_exceptions"] = @show_exceptions
  end

  MALFORMED_CURSORS = {
    "null"                        => nil,
    "false"                       => false,
    "true"                        => true,
    "a number"                    => 1,
    "a float"                     => 1.5,
    "a string"                    => "page",
    "an array"                    => [ 1 ],
    "an unknown key"              => { page_number: 2, values: {}, order: "id" },
    "a string page number"        => { page_number: "2" },
    "a float page number"         => { page_number: 2.5 },
    "a null page number"          => { page_number: nil },
    "an array page number"        => { page_number: [ 2 ] },
    "an object page number"       => { page_number: { "$gt" => 0 } },
    "null values"                 => { page_number: 2, values: nil },
    "string values"               => { page_number: 2, values: "number" },
    "array values"                => { page_number: 2, values: [ "number" ] },
    "number values"               => { page_number: 2, values: 1 },
    "an object value"             => { page_number: 2, values: { recorded_at: { "$ne" => nil }, number: 1 } },
    "an array value"              => { page_number: 2, values: { recorded_at: "2020-01-01T01:00:00Z", number: [ 1, 2 ] } },
    "an object integer value"     => { page_number: 2, values: { recorded_at: "2020-01-01T01:00:00Z", number: { a: 1 } } },
    "an integer past 64 bits"     => { page_number: 2, values: { recorded_at: "2020-01-01T01:00:00Z", number: 10**30 } },
    "a numeric string past range" => { page_number: 2, values: { recorded_at: "2020-01-01T01:00:00Z", number: "99999999999999999999999" } },
    "a float past range"          => { page_number: 2, values: { recorded_at: "2020-01-01T01:00:00Z", number: 1e300 } }
  }

  MALFORMED_CURSORS.each do |shape, contents|
    test "a cursor holding #{shape} is a bad request" do
      get ordered_recordings_path(format: :json), params: { page: cursor(contents) }
      assert_response :bad_request
    end
  end

  test "a page param that isn't a string is a bad request" do
    [ "page[]=x", "page[a]=1", "page[a][b]=1" ].each do |query|
      get "#{ordered_recordings_path(format: :json)}?#{query}"
      assert_response :bad_request, query

      get "#{recordings_path(format: :json)}?#{query}"
      assert_response :bad_request, query
    end
  end

  test "a param that isn't a cursor reads as the first page, as before" do
    [ "2", "aGVsbG8K", "\\o/ not base64", "////", "" ].each do |param|
      get ordered_recordings_path(format: :json), params: { page: param }
      assert_response :ok, param
      assert_equal Recording.order(recorded_at: :desc, number: :desc).limit(15).pluck(:number), response.parsed_body.pluck("number"), param
    end
  end

  test "a well-formed cursor still pages" do
    get ordered_recordings_path(format: :json), params: { page: cursor(page_number: 2, values: { recorded_at: "2020-01-01T01:45:00Z", number: 106 }) }
    assert_response :ok
    assert_equal (76..105).to_a.reverse, response.parsed_body.pluck("number")
  end

  test "a cursor holding an object follows a column whose values are objects" do
    Recording.find_each { |recording| recording.update! metadata: { "n" => recording.number.to_s.rjust(3, "0") } }
    recordset = GearedPagination::Recordset.new(Recording.all, ordered_by: { metadata: :asc, id: :asc }, per_page: 10)

    first = recordset.page(nil)
    assert_kind_of Hash, JSON.parse(Base64.urlsafe_decode64(first.next_param)).dig("values", "metadata")
    assert_equal (11..20).to_a, recordset.page(first.next_param).records.map(&:number)
  end

  test "a cursor holding an object or array for a string column is a bad request" do
    recordset = GearedPagination::Recordset.new(Recording.all, ordered_by: { name: :asc, id: :asc })

    [ [], [ "a" ], {}, { "a" => 1 } ].each do |value|
      assert_raises GearedPagination::InvalidPageParam, value.inspect do
        recordset.page(cursor(page_number: 2, values: { name: value, id: 1 })).records.to_a
      end
    end
  end

  test "a cursor value reaches the query as a quoted value of the attribute's type" do
    get ordered_recordings_path(format: :json), params: { page: cursor(page_number: 2, values: { recorded_at: "2099-01-01T00:00:00Z", number: "1 OR 1=1" }) }
    assert_response :ok
    assert_equal 30, response.parsed_body.size
    assert_equal 120, Recording.count
  end

  test "a page number past every page is an empty page" do
    get ordered_recordings_path(format: :json), params: { page: cursor(page_number: 10**30) }
    assert_response :ok

    get recordings_path(format: :json), params: { page: "99999999999999999999999" }
    assert_response :ok
    assert_empty response.parsed_body
  end

  test "any JSON a client sends is a page or a bad request" do
    random = Random.new(20261222)

    500.times do
      contents = random_json(random)
      get ordered_recordings_path(format: :json), params: { page: cursor(contents) }
      assert_includes [ 200, 400 ], response.status, contents.inspect
    end
  end

  test "any string a client sends is a page or a bad request" do
    random = Random.new(20261222)

    500.times do
      param = random.bytes(random.rand(1..24)).then { |bytes| random.rand < 0.5 ? Base64.urlsafe_encode64(bytes) : bytes.force_encoding("UTF-8").scrub }
      get ordered_recordings_path(format: :json), params: { page: param }
      assert_includes [ 200, 400 ], response.status, param.inspect
    end
  end

  private
    def cursor(contents)
      Base64.urlsafe_encode64(JSON.generate(contents))
    end

    def random_json(random, depth = 0)
      scalars = [ nil, true, false, 0, -1, 2, 2**64, -(2**64), 1.5, 1e300, "", "x", "2020-01-01T00:00:00Z", "99999999999999999999999" ]

      case depth < 3 ? random.rand(4) : 0
      when 0 then scalars.sample(random: random)
      when 1 then Array.new(random.rand(3)) { random_json(random, depth + 1) }
      else
        keys = %w[ page_number values recorded_at number id x ]
        keys.sample(random.rand(1..3), random: random).to_h { |key| [ key, random_json(random, depth + 1) ] }
      end
    end
end
