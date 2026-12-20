# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

# Ruby helpers for the {https://ignav.com/docs/api-reference Ignav flight API}.
module Ignav
  # One purchase per group, one choice per purchase. Accepts both named
  # legs and zero-based leg indexes from the
  # {https://ignav.com/docs/booking-links booking links endpoint}.
  class Checkout
    # The result does not describe a complete set of usable checkouts.
    class InvalidPlan < StandardError; end

    # An HTTP failure. A 404 means no usable links for this itinerary.
    # See the {https://ignav.com/docs/errors error reference}.
    class APIError < StandardError
      # @return [Integer] HTTP status code
      attr_reader :status

      def initialize(status)
        @status = status
        super("Ignav booking link lookup returned HTTP #{status}")
      end
    end

    # A single seller link. Check availability and the total on the seller's site.
    Choice = Data.define(:seller, :fare_name, :url, :specificity) do
      # @return [String] what the traveler may need to do after opening the link
      def instruction
        case specificity
        when "exact_flight" then "Check the preselected flights."
        when "search_results" then "Select the flights from the results."
        else "Check which flights are selected."
        end
      end
    end

    # Pick one of these choices to cover all the legs of this purchase.
    Purchase = Data.define(:legs, :choices) do
      # @return [String] human-readable names, starting at 1 for indexed legs
      def label
        legs.map { |leg| leg.is_a?(Integer) ? "Leg #{leg + 1}" : leg.capitalize }.join(" + ")
      end
    end

    # Fetch links for an itinerary selected by the traveler. Use the
    # {https://ignav.com/docs/authentication same account} as the search.
    # Makes a single request without following redirects or retrying.
    # @param ignav_id [String] the opaque ID from an itinerary
    # @param api_key [String] server-side key
    # @return [Array<Purchase>] one purchase for each group in the response
    # @raise [APIError] for an HTTP failure
    # @raise [InvalidPlan] for invalid JSON or an incomplete purchase plan
    def self.fetch(ignav_id, api_key: ENV.fetch("IGNAV_API_KEY"))
      raise ArgumentError, "Select a flight first" unless ignav_id.is_a?(String) && !ignav_id.strip.empty?
      raise ArgumentError, "Invalid API key" unless api_key.is_a?(String) && api_key.match?(/\A[!-~]+\z/)

      http = Net::HTTP.new("ignav.com", 443, nil)
      http.use_ssl = true
      http.open_timeout = 5
      http.read_timeout = 60
      http.max_retries = 0
      request = Net::HTTP::Post.new("/api/fares/booking-links")
      request["X-Api-Key"] = api_key
      request.content_type = "application/json"
      request.body = JSON.generate(ignav_id: ignav_id)
      response = http.request(request)
      raise APIError.new(response.code.to_i) unless response.code == "200"

      parse(JSON.parse(response.body))
    rescue JSON::ParserError
      raise InvalidPlan, "Invalid booking response", cause: nil
    end

    # Build the complete set of checkouts offline, preserving seller and group order.
    # For a {https://ignav.com/docs/search flexible search}, legs refer to positions
    # in the returned itinerary. Reject missing or duplicated legs.
    # @param response [Hash] JSON-decoded booking response with string keys
    # @return [Array<Purchase>] separate purchases, each with its own alternatives
    # @raise [InvalidPlan] if any leg lacks a purchase or a group lacks usable links
    def self.parse(response)
      trip = response["itinerary"] if response.is_a?(Hash)
      raise InvalidPlan, "Missing itinerary" unless trip.is_a?(Hash)

      indexed = trip.key?("legs")
      field = indexed ? "leg_indexes" : "legs"
      expected = if indexed
                   nonempty(trip["legs"]).each_index.to_a
                 else
                   raise InvalidPlan, "Missing outbound leg" unless trip["outbound"].is_a?(Hash)

                   trip["inbound"] ? %w[outbound inbound] : %w[outbound]
                 end
      purchases = nonempty(response["booking_options"]).map do |group|
        raise InvalidPlan, "Missing purchase" unless group.is_a?(Hash)

        legs = nonempty(group[field])
        choices = nonempty(group["links"]).map { |link| choice(link) }
        Purchase.new(legs.dup.freeze, choices.freeze)
      end
      unless purchases.flat_map(&:legs).tally == expected.tally
        raise InvalidPlan, "Each itinerary leg needs exactly one purchase"
      end
      purchases.freeze
    end

    def self.nonempty(list)
      raise InvalidPlan, "Expected a nonempty list" unless list.is_a?(Array) && !list.empty?

      list
    end

    def self.choice(link)
      seller = link["provider_name"] if link.is_a?(Hash)
      raise InvalidPlan, "Missing seller" unless seller.is_a?(String) && !seller.strip.empty?

      url = link["url"]
      uri = URI.parse(url) if url.is_a?(String)
      unless uri.is_a?(URI::HTTPS) && !uri.host.to_s.empty? && !uri.userinfo && (1..65_535).cover?(uri.port)
        raise InvalidPlan, "Expected an HTTPS seller link"
      end
      Choice.new(seller, link["fare_name"], url.dup.freeze, link["specificity"])
    rescue URI::InvalidURIError
      raise InvalidPlan, "Invalid seller URL", cause: nil
    end
    private_class_method :nonempty, :choice
  end
end
