# Flight checkouts for Ruby and Rails

An outbound flight has two sellers. The return flight has one. How many purchases does the traveler need?

In this example the answer is **two**. The outbound sellers are alternatives. The return requires its own checkout. This gem reads the purchase groups in an [Ignav booking response](https://ignav.com/docs/booking-links) so your app can display the choices together.

The [Ruby and Rails guide](https://docs.page/gusgordon/ignav-checkout) includes a complete controller, a seller price comparison and route labels for open-jaw trips.

## Install

Use Ruby 3.3 or newer. Add this line to your Gemfile and run `bundle install`.

```ruby
gem "ignav-checkout", git: "https://github.com/gusgordon/ignav-checkout.git", tag: "v0.1.0", require: "ignav/checkout"
```

## Try the example offline

In a copy of this repository, save the following as `demo.rb` and run `bundle exec ruby demo.rb`. The sample has synthetic data and three placeholder links.

```ruby
require "ignav/checkout"

response = JSON.parse(File.read("examples/round_trip.json"))
purchases = Ignav::Checkout.parse(response)
purchases.each do |purchase|
  puts purchase.label
  purchase.choices.each do |choice|
    puts "  #{choice.seller} · #{choice.instruction}"
  end
end
```

```text
Outbound
  Example Air · Check the preselected flights.
  Example Travel · Select the flights from the results.
Inbound
  Example Air · Check which flights are selected.
```

A single group can cover several legs. For [flexible itineraries](https://ignav.com/docs/search), the API uses indexes starting at zero. The gem preserves them in `purchase.legs` and labels the first leg “Leg 1” for travelers.

## Use a selected flight

After a [flight search](https://ignav.com/docs/solutions/flight-search-apps), keep the itinerary ID with the signed-in traveler's selection on your server. Set `IGNAV_API_KEY` there using the [same Ignav account](https://ignav.com/docs/authentication) as the search. One call to `fetch` makes one [metered lookup](https://ignav.com/pricing) when successful. Call it once after selection, outside the view.

```ruby
purchases = Ignav::Checkout.fetch(selected_itinerary.fetch("ignav_id"))
```

Copy [the Rails partial](https://github.com/gusgordon/ignav-checkout/blob/v0.1.0/examples/_checkouts.html.erb) to `app/views/flights/_checkouts.html.erb`. Pass the result to the view as `@purchases`.

```erb
<%= render "flights/checkouts", purchases: @purchases %>
```

The partial shows all alternatives, keeps the seller URLs intact and leaves the purchase to the traveler. A preselected flight still needs a price, availability and baggage check. No payment or reservation happens here.

## Handle a missing checkout

- An `Ignav::Checkout::APIError` with `status == 404` means the lookup found no usable links. Offer a fresh search. Handle other [HTTP errors](https://ignav.com/docs/errors) by status.
- `Ignav::Checkout::InvalidPlan` means the result cannot be presented as a complete set of checkouts. The gem rejects missing or repeated legs, empty groups and links that lack a usable HTTPS address.
- Network errors reach the caller. The gem never retries a metered lookup or follows a redirect with the API key.

## Run the tests

Run `bundle exec ruby -Ilib test/checkout_test.rb` after `bundle install`. The suite uses local fixtures. No account is required.

MIT license.
