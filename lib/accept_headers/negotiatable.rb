require "accept_headers/invalid_supported_value"

module AcceptHeaders
  module Negotiatable
    class Error < StandardError; end
    class ParseError < Error; end

    Q_NAME_PATTERN = /\A[ \t]*q[ \t]*\z/i
    QVALUE_PATTERN = /\A[ \t]*(?<q>0(?:\.[0-9]{0,3})?|1(?:\.0{0,3})?)[ \t]*\z/
    SUPPORTED_CONTROL_PATTERN = /[\x00-\x08\x0A-\x1F\x7F]/n

    def initialize(header)
      header = header.b if header && !header.valid_encoding?
      @header = header.dup
    end

    def list
      # clone(freeze: true) and Marshal.load(freeze: true) skip #freeze, so there may be no list to reuse.
      return @list || parse(@header) if frozen?
      @list ||= parse(@header)
    end

    def freeze
      list
      super
    end

    def negotiate(supported)
      best_match(validate_supported_values(supported), list)
    end

    def accept?(other)
      negotiate(other) ? true : false
    end

    def to_s
      list.join(',')
    end

    private
    # Takes the entries because a negotiator frozen without #freeze parses its header on every #list.
    def best_match(supported, entries)
      candidates = supported.each_with_index.map do |support, support_index|
        offer = parse_offer(support)
        matches = entries.each_with_index.select { |part, _| part.match(offer) }
        part, header_index = matches.max_by do |match, _|
          [match.specificity, match.q.zero? ? 1 : 0, match.q]
        end
        next if part.nil? || part.q.zero?
        [support, part, header_index, support_index]
      end.compact
      best = candidates.max_by do |_, part, header_index, support_index|
        [part.q, part.specificity, -header_index, -support_index]
      end
      best && best.first(2)
    end

    def validate_supported_values(supported)
      values = if supported.nil?
        []
      elsif supported.is_a?(Array)
        supported
      else
        [supported]
      end
      values.each do |value|
        unless value.is_a?(String) && value.valid_encoding? && value.encoding.ascii_compatible? &&
            !SUPPORTED_CONTROL_PATTERN.match(value.b) && valid_supported_value?(value)
          raise InvalidSupportedValue, "Invalid supported value: #{value.inspect}"
        end
      end
      values
    end

    def parse_offer(support)
      support.strip
    end

    def no_header
      raise NotImplementedError.new("#no_header is not implemented")
    end

    def parse_item(entry)
      raise NotImplementedError.new("#parse_item(entry) is not implemented")
    end

    def parse(header)
      return no_header unless header
      header = header.dup
      header.sub!(/\A#{self.class::HEADER_PREFIX}\s*/i, '')
      header.strip!
      return [] if header.empty?
      list = []
      split_quoted(header, ',').each do |entry|
        begin
          item = parse_item(entry)
          next if item.nil?
          list << item
        rescue Error
          next
        end
      end
      list.sort_by.with_index { |item, index| [*sort_key(item), index] }
    rescue ParseError
      []
    end

    def sort_key(item)
      [-item.q, *item.specificity.map(&:-@)]
    end

    def split_quoted(value, delimiter)
      parts = []
      part = +"".b
      quoted = false
      escaped = false
      value.b.each_char do |character|
        if escaped
          escaped = false
        elsif quoted && character == "\\"
          escaped = true
        elsif character == '"'
          quoted = !quoted
        elsif !quoted && character == delimiter
          parts << part
          part = +"".b
          next
        end
        part << character
      end
      raise ParseError if quoted || escaped
      parts << part
      parts.map { |segment| segment.force_encoding(value.encoding) }
    end

    def parse_q(header)
      return 1 unless header
      split_quoted(header, ';').each do |parameter|
        name, value = parameter.split('=', 2)
        next unless value && Q_NAME_PATTERN.match(name)
        match = QVALUE_PATTERN.match(value)
        return match ? match[:q].to_f : 0.001
      end
      1
    end
  end
end
