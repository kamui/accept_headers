require_relative "spec_helper"
require "accept_headers/middleware"

class ParsingCostSpec < Minitest::Test
  def test_middleware_does_not_parse_headers_until_they_are_used
    env = { 'HTTP_ACCEPT' => 'text/html', 'HTTP_ACCEPT_ENCODING' => 'gzip', 'HTTP_ACCEPT_LANGUAGE' => 'en' }

    assert_equal 0, count_parses { AcceptHeaders::Middleware.new(->(_) {}).call(env) }
    assert_equal 1, count_parses { 2.times { env['accept_headers.media_types'].list } }
  end

  def test_header_is_parsed_once_across_negotiations
    negotiator = AcceptHeaders::Language::Negotiator.new('en, fr')

    # Each successful negotiation also parses the selected tag to build its result.
    assert_equal 1 + 2, count_parses { 2.times { negotiator.negotiate(%w[de en fr]) } }
  end

  def test_negotiators_frozen_before_first_use_still_negotiate
    negotiator = AcceptHeaders::MediaType::Negotiator.new('text/html').freeze

    assert_equal 'text/html', negotiator.negotiate('text/html').media_range
    assert_equal 0, count_parses { negotiator.list }
  end

  def test_frozen_copies_reuse_a_header_parsed_before_copying
    negotiator = AcceptHeaders::MediaType::Negotiator.new('text/html')
    negotiator.list

    assert_equal 0, count_parses { negotiator.clone(freeze: true).list }
  end

  def test_copies_frozen_before_first_use_parse_the_header_once_per_negotiation
    offers = { AcceptHeaders::MediaType => %w[text/html text/plain], AcceptHeaders::Encoding => %w[gzip br], AcceptHeaders::Language => %w[en fr] }

    offers.each do |type, supported|
      negotiator = type::Negotiator.new(supported.first)
      frozen = negotiator.clone(freeze: true)

      assert_equal count_parses { negotiator.negotiate(supported) }, count_parses { frozen.negotiate(supported) }
    end
  end

  def test_shareable_copies_can_parse_their_header_in_another_ractor
    skip 'Ractor is not available' unless defined?(Ractor)

    # Runs in its own process because starting a Ractor makes TracePoint miss calls in the other tests on Ruby 3.4.
    script = <<-'RUBY'
      [['text/html', AcceptHeaders::MediaType], ['gzip', AcceptHeaders::Encoding], ['en', AcceptHeaders::Language]].each do |value, type|
        negotiator = Ractor.make_shareable(type::Negotiator.new(value).clone(freeze: true))
        ractor = Ractor.new(negotiator, value.dup.freeze) { |shared, offer| "#{shared} #{shared.accept?(offer)}" }
        puts ractor.respond_to?(:value) ? ractor.value : ractor.take
      end
    RUBY
    lib = File.expand_path('../lib', __dir__)
    output = IO.popen([RbConfig.ruby, '-W0', '-I', lib, '-raccept_headers', '-e', script], &:read)

    assert_equal ['text/html;q=1 true', 'gzip;q=1 true', 'en;q=1 true'], output.lines.map(&:chomp)
  end

  def test_negotiators_frozen_without_calling_freeze_still_negotiate
    [['text/html', AcceptHeaders::MediaType], ['gzip', AcceptHeaders::Encoding], ['en', AcceptHeaders::Language]].each do |value, type|
      negotiator = type::Negotiator.new(value)

      [negotiator.clone(freeze: true), Marshal.load(Marshal.dump(negotiator), freeze: true)].each do |frozen|
        assert_predicate frozen, :frozen?
        assert_equal type::Negotiator.new(value).negotiate(value), frozen.negotiate(value)
        assert_equal "#{value};q=1", frozen.to_s
      end
    end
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

  def test_specificity_is_computed_once_per_entry_when_sorting
    header = Array.new(100) { |index| ['a', 'a-b', 'a-b-c'][index % 3] }.join(',')
    calls = count_calls(AcceptHeaders::Language, :specificity) do
      AcceptHeaders::Language::Negotiator.new(header).list
    end

    assert_equal 100, calls
  end

  private

  def count_parses(&block)
    count_calls(AcceptHeaders::Negotiatable, :parse, &block)
  end

  def count_calls(owner, method_name)
    count = 0
    trace = TracePoint.new(:call) do |point|
      count += 1 if point.method_id == method_name && point.defined_class == owner
    end
    trace.enable { yield }
    count
  end
end
