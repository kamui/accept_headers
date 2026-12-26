require_relative "spec_helper"
require "accept_headers/middleware"

class ParsingCostSpec < Minitest::Test
  def test_middleware_does_not_parse_headers_until_they_are_used
    env = { 'HTTP_ACCEPT' => 'text/html', 'HTTP_ACCEPT_ENCODING' => 'gzip', 'HTTP_ACCEPT_LANGUAGE' => 'en' }

    assert_equal 0, count_parses { AcceptHeaders::Middleware.new(->(_) {}).call(env) }
    assert_equal 1, count_parses { 2.times { env['accept_headers.media_types'].list } }
  end

  def test_changing_the_header_string_does_not_affect_a_negotiator
    header = +'text/html'
    negotiator = AcceptHeaders::MediaType::Negotiator.new(header)
    header.replace('image/png')

    assert_equal ['text/html'], negotiator.list.map(&:media_range)
  end

  def test_supported_media_types_are_not_reparsed_for_each_header_entry
    small, large = [1, 100].map do |size|
      header = Array.new(size) { |index| "text/t#{index}" }.join(',')
      negotiator = AcceptHeaders::MediaType::Negotiator.new(header)
      count_parses { negotiator.negotiate(['text/t0', 'text/html']) }
    end

    assert_equal small, large
  end

  def test_equally_preferred_entries_keep_header_order
    names = Array.new(100) { |index| "e#{(index * 37) % 100}" }

    assert_equal names, AcceptHeaders::Encoding::Negotiator.new(names.join(',')).list.map(&:encoding)
    assert_equal %w[* gzip], AcceptHeaders::Encoding::Negotiator.new('*, gzip').list.map(&:encoding)
  end

  private

  def count_parses
    count = 0
    trace = TracePoint.new(:call) do |point|
      count += 1 if point.method_id == :parse && point.defined_class == AcceptHeaders::Negotiatable
    end
    trace.enable { yield }
    count
  end
end
