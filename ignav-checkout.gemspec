# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "ignav-checkout"
  spec.version = "0.1.0"
  spec.summary = "Turn Ignav booking links into complete sets of traveler checkouts."
  spec.authors = ["Gus Gordon"]
  spec.license = "MIT"
  spec.homepage = "https://github.com/gusgordon/ignav-checkout"
  spec.files = %w[lib/ignav/checkout.rb examples/_checkouts.html.erb README.md LICENSE]
  spec.required_ruby_version = ">= 3.3"
end
