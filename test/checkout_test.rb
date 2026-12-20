# frozen_string_literal: true

require "minitest/autorun"
require "minitest/mock"
require "ignav/checkout"

class CheckoutTest < Minitest::Test
  Checkout = Ignav::Checkout

  def setup
    @data = JSON.parse(File.read(File.expand_path("../examples/round_trip.json", __dir__)))
    @options = @data.fetch("booking_options")
  end

  def test_each_group_is_one_purchase
    out, back = Checkout.parse(@data)
    assert_equal %w[Outbound Inbound], [out.label, back.label]
    assert_equal ["Example Air", "Example Travel"], out.choices.map(&:seller)
    assert_equal "Economy", out.choices.first.fare_name
    assert_match(/preselected/, out.choices.first.instruction)
    assert_match(/from the results/, out.choices.last.instruction)
    assert_match(/which flights/, back.choices.first.instruction)
    assert_equal "https://air.example/checkout?fare=demo&party=2", out.choices.first.url
  end

  def test_indexed_legs_can_share_one_purchase
    @data["itinerary"] = {"legs" => Array.new(3) { {"segments" => []} }}
    @options.each { |group| group.delete("legs") }
    @options.first["leg_indexes"] = [0, 2]
    @options.last["leg_indexes"] = [1]
    purchases = Checkout.parse(@data)
    assert_equal [[0, 2], [1]], purchases.map(&:legs)
    assert_equal ["Leg 1 + Leg 3", "Leg 2"], purchases.map(&:label)
    @options.last["leg_indexes"] = [3]
    assert_raises(Checkout::InvalidPlan) { Checkout.parse(@data) }
  end

  def test_a_missing_or_duplicate_leg_cannot_look_complete
    @options.pop
    assert_raises(Checkout::InvalidPlan) { Checkout.parse(@data) }
    @options.first["legs"] = %w[outbound inbound]
    assert_equal ["Outbound + Inbound"], Checkout.parse(@data).map(&:label)
    @options.first["legs"] << "inbound"
    assert_raises(Checkout::InvalidPlan) { Checkout.parse(@data) }
  end

  def test_an_unusable_checkout_rejects_the_whole_plan
    links = @options.last["links"]
    bad_urls = [nil, "javascript:void(0)", "https:/missing", "bad url",
                "https://user@seller.example", "https://", "https://:443", "https://seller.example:90000"]
    bad_urls.each do |url|
      links.first["url"] = url
      assert_raises(Checkout::InvalidPlan) { Checkout.parse(@data) }
    end
    links.clear
    assert_raises(Checkout::InvalidPlan) { Checkout.parse(@data) }
  end

  def fetch(code, body)
    http = Net::HTTP.new("ignav.com", 443, nil)
    reply = Struct.new(:code, :body).new(code, body)
    respond = lambda do |request|
      assert http.use_ssl?
      assert_equal 0, http.max_retries
      assert_equal "POST", request.method
      assert_equal "/api/fares/booking-links", request.path
      assert_equal "offline", request["X-Api-Key"]
      assert_equal "application/json", request.content_type
      assert_equal({"ignav_id" => "chosen"}, JSON.parse(request.body))
      reply
    end
    builder = lambda do |host, port, proxy|
      assert_equal ["ignav.com", 443, nil], [host, port, proxy]
      http
    end
    Net::HTTP.stub(:new, builder) do
      http.stub(:request, respond) { Checkout.fetch("chosen", api_key: "offline") }
    end
  end

  def test_lookup_uses_the_selected_id
    assert_equal Checkout.parse(@data), fetch("200", JSON.generate(@data))
    assert_raises(ArgumentError) { Checkout.fetch("chosen", api_key: "bad\nkey") }
    assert_raises(ArgumentError) { Checkout.fetch(" ", api_key: "offline") }
  end

  def test_failures_exclude_the_api_response
    %w[302 404 503].each do |code|
      error = assert_raises(Checkout::APIError) { fetch(code, "hidden") }
      assert_equal code.to_i, error.status
      refute_includes error.message, "hidden"
    end
    error = assert_raises(Checkout::InvalidPlan) { fetch("200", "hidden") }
    assert_nil error.cause
  end
end
