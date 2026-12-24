# frozen_string_literal: true

module Cricket
  # Safe formula language: numbers, variables, + - * / % ^, comparisons, and/or/not,
  # if(cond, a, b) and the functions below. Angles are in degrees. No Ruby is evaluated.
  class Expression
    D = Math::PI / 180
    LONGEST = 5000 # signs

    # Whole numbers stay whole while they are small. 9^9^9 would keep Ruby busy for minutes, and nothing can stop it.
    POWER = lambda do |a, b|
      raise CricketError, 'The formula divides by zero' if a.zero? && b.negative?

      whole = a.is_a?(Integer) && b.is_a?(Integer) && b >= 0 && a.bit_length * b <= 1000
      whole ? a**b : a.to_f**b
    end
    FUNCTIONS = {
      'sin' => ->(a) { Math.sin(a * D) }, 'cos' => ->(a) { Math.cos(a * D) }, 'tan' => ->(a) { Math.tan(a * D) },
      'asin' => ->(a) { Math.asin(a) / D }, 'acos' => ->(a) { Math.acos(a) / D }, 'atan' => ->(a) { Math.atan(a) / D },
      'atan2' => ->(a, b) { Math.atan2(a, b) / D }, 'sqrt' => ->(a) { Math.sqrt(a) }, 'abs' => ->(a) { a.abs },
      'exp' => ->(a) { Math.exp(a) }, 'sinh' => ->(a) { Math.sinh(a) }, 'cosh' => ->(a) { Math.cosh(a) }, 'tanh' => ->(a) { Math.tanh(a) },
      'ln' => ->(a) { Math.log(a) }, 'log' => ->(a) { Math.log10(a) },
      'round' => ->(a, n = 0) { n.zero? ? a.round : a.round(n.to_i.clamp(-300, 300)) }, 'floor' => ->(a) { a.floor }, 'ceil' => ->(a) { a.ceil },
      'sign' => ->(a) { a <=> 0 }, 'min' => ->(*a) { a.min }, 'max' => ->(*a) { a.max }, 'hypot' => ->(a, b) { Math.hypot(a, b) },
      'clamp' => ->(a, lo, hi) { lo <= hi ? a.clamp(lo, hi) : raise(CricketError, 'clamp(value, low, high) needs the low number before the high one') }, 'lerp' => ->(a, b, t) { a + ((b - a) * t) },
      'mod' => ->(a, b) { b.zero? ? raise(CricketError, 'The formula divides by zero') : a % b }, 'pow' => POWER, 'fract' => ->(a) { a - a.floor },
      'smoothstep' => ->(a, b, x) { next x < a ? 0.0 : 1.0 if a == b; t = ((x - a) / (b - a).to_f).clamp(0.0, 1.0); t * t * (3 - (2 * t)) }
    }.freeze
    CONSTANTS = { 'pi' => Math::PI, 'e' => Math::E, 'true' => true, 'false' => false }.freeze
    TOKEN = /\s*(?:(\d+\.?\d*(?:e[-+]?\d+)?|\.\d+)|([A-Za-z_]\w*)|(<=|>=|==|!=|&&|\|\||[-+*\/%^(),<>!]))/i

    attr_reader :variables

    def self.parse(src) = (@parsed ||= {})[src] ||= new(src)

    def initialize(src)
      @src = src.to_s
      raise CricketError, "This formula is too long. Use at most #{LONGEST} signs" if @src.size > LONGEST

      @tokens = tokenize
      @variables = []
      raise CricketError, 'The formula is empty' if @tokens.empty?

      @tree = parse_or
      raise CricketError, "Did not expect '#{@tokens.first[1]}' in the formula" if @tokens.any?
    end

    def call(vars)
      r = @tree.call(vars)
      raise CricketError, 'The formula has no real answer here' if r.is_a?(Complex) || (r.is_a?(Float) && !r.finite?)
      raise CricketError, 'The answer of the formula is too large to use' if r.is_a?(Integer) && r.bit_length > 1000

      r
    rescue Math::DomainError
      raise CricketError, 'The formula has no real answer here (such as the square root of a negative number)'
    end

    private

    def tokenize
      out = []
      pos = 0
      s = @src.rstrip
      while pos < s.size
        m = TOKEN.match(s, pos)
        raise CricketError, "Cannot read '#{s[pos..].strip[0, 10]}' in the formula" unless m && m.begin(0) == pos

        out << (m[1] ? [:num, m[1]] : m[2] ? [:id, m[2]] : [:op, m[3]])
        pos = m.end(0)
      end
      out
    end

    def op?(*list) = @tokens.first && ((@tokens.first[0] == :op && list.include?(@tokens.first[1])) || (@tokens.first[0] == :id && list.include?(@tokens.first[1])))
    def take = @tokens.shift

    def expect(s)
      raise CricketError, "The formula is missing '#{s}'" unless op?(s)

      take
    end

    def parse_or = chain(:parse_and, '||', 'or')
    def parse_and = chain(:parse_cmp, '&&', 'and')
    def parse_cmp = chain(:parse_sum, '<', '>', '<=', '>=', '==', '!=')
    def parse_sum = chain(:parse_product, '+', '-')
    def parse_product = chain(:parse_unary, '*', '/', '%')

    # Left to right: a - b - c is (a - b) - c.
    def chain(next_level, *ops)
      a = send(next_level)
      a = binary(take[1], a, send(next_level)) while op?(*ops)
      a
    end

    # A method, so that every step keeps its own l and r.
    def binary(op, l, r)
      case op
      when '||', 'or' then ->(v) { truth(l.(v)) || truth(r.(v)) }
      when '&&', 'and' then ->(v) { truth(l.(v)) && truth(r.(v)) }
      when '+' then ->(v) { num(l.(v)) + num(r.(v)) }
      when '-' then ->(v) { num(l.(v)) - num(r.(v)) }
      when '*' then ->(v) { num(l.(v)) * num(r.(v)) }
      when '/' then ->(v) { num(l.(v)) / divisor(r.(v)).to_f }
      when '%' then ->(v) { num(l.(v)) % divisor(r.(v)) }
      else
        o = op.to_sym
        ->(v) { num(l.(v)).public_send(o, num(r.(v))) }
      end
    end

    def divisor(value)
      d = num(value)
      raise CricketError, 'The formula divides by zero' if d.zero?

      d
    end

    def parse_unary
      if op?('-')
        take
        a = parse_unary
        ->(v) { -num(a.(v)) }
      elsif op?('!', 'not')
        take
        a = parse_unary
        ->(v) { !truth(a.(v)) }
      else
        op?('+') && take
        parse_power
      end
    end

    def parse_power
      a = parse_atom
      return a unless op?('^')

      take
      b = parse_unary
      ->(v) { POWER.(num(a.(v)), num(b.(v))) }
    end

    def parse_atom
      kind, s = take
      case kind
      when :num
        n = s.match?(/\A\d+\z/) ? s.to_i : s.to_f
        ->(_) { n }
      when :id
        return parse_call(s) if op?('(')
        return (c = CONSTANTS[s]; ->(_) { c }) if CONSTANTS.key?(s)

        @variables |= [s]
        ->(v) { v.fetch(s) { raise CricketError, "The formula uses '#{s}', which has no value" } }
      else
        raise CricketError, 'The formula ends too early' if s.nil?
        raise CricketError, "Did not expect '#{s}' in the formula" unless s == '('

        a = parse_or
        expect(')')
        a
      end
    end

    def parse_call(name)
      take
      args = []
      until op?(')')
        args << parse_or
        break unless op?(',')

        take
      end
      expect(')')
      if name == 'if'
        raise CricketError, 'if needs three parts: if(condition, yes, no)' unless args.size == 3

        return ->(v) { truth(args[0].(v)) ? args[1].(v) : args[2].(v) }
      end
      fn = FUNCTIONS[name] or raise CricketError, "Unknown function '#{name}'#{Graph.suggest(name, FUNCTIONS.keys)}"
      ok = fn.arity.negative? ? args.size >= -fn.arity - 1 && args.any? : args.size == fn.arity
      raise CricketError, "#{name} got #{args.size} values" unless ok

      ->(v) { fn.call(*args.map { |a| num(a.(v)) }) }
    end

    def num(v) = v.is_a?(Complex) ? raise(CricketError, 'The formula has no real answer here') : v.is_a?(Numeric) ? v : (v == true ? 1 : v == false || v.nil? ? 0 : raise(CricketError, 'The formula can only use numbers'))
    def truth(v) = v.is_a?(Numeric) ? !v.zero? : v ? true : false
  end
end
