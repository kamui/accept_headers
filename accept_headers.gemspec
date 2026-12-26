# coding: utf-8
lib = File.expand_path('../lib', __FILE__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require 'accept_headers/version'

Gem::Specification.new do |spec|
  spec.name          = "accept_headers"
  spec.version       = AcceptHeaders::VERSION
  spec.authors       = ["Jack Chu"]
  spec.email         = ["kamuigt@gmail.com"]
  spec.summary       = %q{A ruby library that does content negotiation and parses and sorts http accept headers.}
  spec.description   = %q{A ruby library that parses HTTP accept headers and negotiates media types, content codings, and languages using RFC 9110 and RFC 4647 Basic Filtering.}
  spec.homepage      = ""
  spec.license       = "MIT"

  spec.metadata      = { "rubygems_mfa_required" => "true" }

  spec.files         = IO.popen(%w[git ls-files -z -- lib CHANGELOG.md LICENSE.txt README.md], chdir: __dir__) { |files| files.read.split("\x0") }
  spec.require_paths = ["lib"]

  spec.required_ruby_version = '>= 2.4.0'

  spec.add_development_dependency "rake", "~> 13.0"

  spec.add_development_dependency "minitest", "~> 5.11"
  spec.add_development_dependency "guard"
  spec.add_development_dependency "guard-minitest"
end
