# frozen_string_literal: true

# Maths: numbers in, numbers out. For anything unusual there is the Formula node.
module Cricket
  # Small helpers shared by the maths, list and vector nodes.
  module Values
    module_function

    # A number or a vector, whatever came in.
    def plain(v)
      case v
      when Numeric, V3 then v
      when Frame then v.origin
      else Coerce.number(v)
      end
    end

    # One value for each of n steps: a single value is reused.
    def fit(list, n, label)
      return list if list.size == n
      return Array.new(n, list.first) if list.size == 1

      raise CricketError, "#{label} has #{list.size} values, but #{n} are needed. Use one value, or #{n}"
    end

    # Takes `yes` or `no`, value by value when the condition is itself a list.
    def choose(cond, yes, no)
      return cond ? yes : no unless cond.is_a?(Array)

      n = cond.size
      at = lambda do |v, name|
        next Array.new(n, v) unless v.is_a?(Array)

        fit(v, n, name)
      end
      ys = at.(yes, 'Yes')
      ns = at.(no, 'No')
      cond.each_with_index.map { |c, i| choose(c, ys[i], ns[i]) }
    end

    # Attractor strength: 1 at the centre, fading to 0 at the radius.
    def falloff(distance, radius, kind)
      return distance <= 0 ? 1.0 : 0.0 if radius <= 0

      x = distance / radius.to_f
      case kind
      when 'gaussian' then Math.exp(-4 * x * x)
      when 'inverse' then 1 / (1 + (4 * x * x))
      when 'smooth' then x >= 1 ? 0.0 : (u = 1 - x; u * u * (3 - (2 * u)))
      else x >= 1 ? 0.0 : 1 - x
      end
    end
  end

  FORMULA_INPUTS = %w[x y z a b c d].to_h { |n| [n, n.to_sym] }.freeze
  FALLOFFS = %w[smooth linear gaussian inverse].freeze

  node 'formula', 'Formula', category: 'Maths', keywords: %w[expression equation evaluate function calculate sin cos],
       doc: 'Works out a formula such as "x * 2 + sin(a * 30)". Connect numbers to x, y, z, a, b, c, d; lists are ' \
            'worked through value by value. Angles are in degrees. Knows + - * / % ^, < > <= >= == !=, and, or, not, ' \
            'if(test, yes, no), sin cos tan asin acos atan atan2 sinh cosh tanh sqrt abs exp ln log round floor ceil sign min max ' \
            'hypot clamp lerp mod pow fract smoothstep(from, to, x), pi and e.' do
    input :formula, :text, default: 'x', wire: false
    FORMULA_INPUTS.each_value { |k| input k, :number, required: false }
    output :result, :number
    compute do |i|
      e = Expression.parse(i[:formula])
      vars = {}
      e.variables.each { |n| v = i[FORMULA_INPUTS[n]]; vars[n] = v unless v.nil? }
      e.call(vars)
    end
  end

  node 'add', 'Add', category: 'Maths', keywords: %w[plus sum +],
       doc: 'a + b, for numbers, or for points and vectors.' do
    input :a, :any
    input :b, :any
    output :result, :any
    compute do |i|
      a = Values.plain(i[:a])
      b = Values.plain(i[:b])
      raise CricketError, 'Cannot add a number to a vector' if a.is_a?(V3) != b.is_a?(V3)

      a + b
    end
  end

  node 'subtract', 'Subtract', category: 'Maths', keywords: %w[minus difference -],
       doc: 'a - b, for numbers, or for points and vectors.' do
    input :a, :any
    input :b, :any
    output :result, :any
    compute do |i|
      a = Values.plain(i[:a])
      b = Values.plain(i[:b])
      raise CricketError, 'Cannot subtract a number and a vector' if a.is_a?(V3) != b.is_a?(V3)

      a - b
    end
  end

  node 'multiply', 'Multiply', category: 'Maths', keywords: %w[times product scale *],
       doc: 'a x b, for two numbers, or a vector and a number.' do
    input :a, :any
    input :b, :any
    output :result, :any
    compute do |i|
      a = Values.plain(i[:a])
      b = Values.plain(i[:b])
      raise CricketError, 'Two vectors cannot be multiplied. Use Dot product or Cross product' if a.is_a?(V3) && b.is_a?(V3)

      b.is_a?(V3) ? b * a : a * b
    end
  end

  node 'divide', 'Divide', category: 'Maths', keywords: %w[quotient ratio /],
       doc: 'a / b. The first may also be a vector.' do
    input :a, :any
    input :b, :number
    output :result, :any
    compute do |i|
      raise CricketError, 'Cannot divide by zero' if i[:b].zero?

      Values.plain(i[:a]) / i[:b].to_f
    end
  end

  node 'remap', 'Remap', category: 'Maths', keywords: %w[range scale map domain interpolate],
       doc: 'Moves a number from one range to another: 0.5 in 0..1 becomes 75 in 50..100. The target range may run ' \
            'backwards. See Normalise to use the smallest and largest value of a list as the first range.' do
    input :value, :number
    input :from_low, :number, default: 0
    input :from_high, :number, default: 1
    input :to_low, :number, default: 0
    input :to_high, :number, default: 100
    input :clamp, :bool, default: false, doc: 'Keep the result inside the target range'
    output :result, :number
    compute do |i|
      span = i[:from_high] - i[:from_low]
      raise CricketError, 'From low and From high must differ' if span.zero?

      t = (i[:value] - i[:from_low]) / span.to_f
      t = t.clamp(0.0, 1.0) if i[:clamp]
      i[:to_low] + ((i[:to_high] - i[:to_low]) * t)
    end
  end

  node 'normalise', 'Normalise', category: 'Maths', keywords: %w[normalize remap bounds fit range],
       doc: 'Stretches a whole list so its smallest value becomes Low and its largest High.' do
    input :values, :number, access: :list
    input :low, :number, default: 0
    input :high, :number, default: 1
    output :values, :number, access: :list
    compute do |i|
      a, b = i[:values].minmax
      next [] unless a

      i[:values].map { |v| b == a ? i[:low] : i[:low] + ((i[:high] - i[:low]) * (v - a) / (b - a).to_f) }
    end
  end

  node 'range', 'Range', category: 'Maths', keywords: %w[numbers domain steps between linspace],
       doc: 'A list of Count numbers spread evenly from Start to End, including both.' do
    input :start, :number, default: 0
    input :end, :number, default: 1
    input :count, :int, default: 11, min: 0, doc: 'How many numbers, not how many gaps'
    output :values, :number, access: :list
    compute do |i|
      n = i[:count]
      next [i[:start]].first(n) if n < 2

      Array.new(n) { |k| k == n - 1 ? i[:end] : i[:start] + ((i[:end] - i[:start]) * k / (n - 1).to_f) }
    end
  end

  node 'series', 'Series', category: 'Maths', keywords: %w[numbers count sequence step arithmetic],
       doc: 'A list of Count numbers: Start, Start + Step, Start + 2 x Step and so on.' do
    input :start, :number, default: 0
    input :step, :number, default: 1
    input :count, :int, default: 10, min: 0
    output :values, :number, access: :list
    compute { |i| Array.new(i[:count]) { |k| i[:start] + (i[:step] * k) } }
  end

  node 'random', 'Random numbers', category: 'Maths', keywords: %w[noise chance vary seed],
       doc: 'A list of random numbers between Low and High. The same seed always gives the same numbers, and a longer ' \
            'list starts with the same ones.' do
    input :count, :int, default: 10, min: 0
    input :low, :number, default: 0
    input :high, :number, default: 1
    input :seed, :int, default: 1
    input :whole, :bool, default: false, doc: 'Whole numbers only, Low and High included'
    output :values, :number, access: :list
    compute do |i|
      r = Rng.new(i[:seed])
      if i[:whole]
        lo, hi = [i[:low], i[:high]].minmax
        lo = lo.ceil
        n = hi.floor - lo + 1
        raise CricketError, 'There is no whole number between Low and High' if n < 1

        Array.new(i[:count]) { lo + r.below(n) }
      else
        Array.new(i[:count]) { r.between(i[:low], i[:high]) }
      end
    end
  end

  node 'compare', 'Compare', category: 'Maths', keywords: %w[larger smaller equal greater less test condition],
       doc: 'Compares two values and gives true or false.' do
    input :a, :any
    input :b, :any
    input :op, :text, default: '>', options: ['>', '<', '>=', '<=', '=', '!='], label: 'Test'
    output :result, :bool
    compute do |i|
      a = i[:a]
      b = i[:b]
      if %w[= !=].include?(i[:op])
        same = a.is_a?(Numeric) && b.is_a?(Numeric) ? (a - b).abs < 1e-9 : (a.is_a?(V3) && b.is_a?(V3) ? a.near?(b) : a == b)
        next i[:op] == '=' ? same : !same
      end
      Coerce.number(a).public_send(i[:op], Coerce.number(b))
    end
  end

  node 'logic', 'Logic', category: 'Maths', keywords: %w[and or not xor boolean gate],
       doc: 'Combines true and false values. "not" only looks at a.' do
    input :a, :bool
    input :b, :bool, default: false
    input :op, :text, default: 'and', options: %w[and or xor not], label: 'Test'
    output :result, :bool
    compute do |i|
      case i[:op]
      when 'and' then i[:a] && i[:b]
      when 'or' then i[:a] || i[:b]
      when 'xor' then i[:a] != i[:b]
      else !i[:a]
      end
    end
  end

  node 'switch', 'Switch', category: 'Maths', keywords: %w[if else choose toggle gate],
       doc: 'Gives Yes when the condition is true, otherwise No. A single condition passes on the whole list ' \
            'untouched, so the two may be quite different. A list of conditions chooses value by value.' do
    input :condition, :bool, access: :tree
    input :yes, :any, access: :tree, required: false
    input :no, :any, access: :tree, required: false
    output :result, :any
    compute { |i| Values.choose(i[:condition], i[:yes], i[:no]) }
  end

  node 'noise', 'Noise', category: 'Maths', keywords: %w[perlin smooth random terrain field organic],
       doc: 'Smooth random value between -1 and 1 for a point. Nearby points get similar values, so it suits terrain ' \
            'and organic variation. Most values fall between -0.6 and 0.6.' do
    input :point, :point
    input :scale, :number, default: 1000, doc: 'Size of the blobs in mm. Larger is calmer'
    input :seed, :int, default: 1
    input :octaves, :int, default: 2, min: 1, max: 8, doc: 'Layers of finer detail'
    output :value, :number
    compute do |i|
      raise CricketError, 'Scale must be more than 0' unless i[:scale].positive?

      Noise.at(i[:point], scale: i[:scale], seed: i[:seed], octaves: i[:octaves])
    end
  end

  node 'sum', 'Sum and average', category: 'Maths', keywords: %w[total add mean average],
       doc: 'Adds up a list, and gives its average.' do
    input :values, :number, access: :list
    output :total, :number
    output :average, :number
    compute { |i| s = i[:values].sum; { total: s, average: i[:values].empty? ? 0 : s / i[:values].size.to_f } }
  end

  node 'min_max', 'Smallest and largest', category: 'Maths', keywords: %w[minimum maximum bounds range],
       doc: 'The smallest and largest number of a list, and the difference.' do
    input :values, :number, access: :list
    output :low, :number
    output :high, :number
    output :range, :number
    compute do |i|
      a, b = i[:values].minmax
      raise CricketError, 'The list is empty' unless a

      { low: a, high: b, range: b - a }
    end
  end

  node 'mass_addition', 'Running total', category: 'Maths', keywords: %w[cumulative partial sums accumulate stack],
       doc: 'Adds up a list step by step. Totals has the sum after each value; Starts has the sum before it, which is ' \
            'where each piece begins when pieces of these sizes are laid end to end.' do
    input :values, :number, access: :list
    output :totals, :number, access: :list
    output :starts, :number, access: :list
    compute do |i|
      s = 0
      starts = []
      { totals: i[:values].map { |v| starts << s; s += v }, starts: starts }
    end
  end

  node 'round_to', 'Round', category: 'Maths', keywords: %w[floor ceiling snap step integer],
       doc: 'Rounds to a multiple of Step.' do
    input :value, :number
    input :step, :number, default: 1
    input :direction, :text, default: 'nearest', options: %w[nearest up down]
    output :result, :number
    compute do |i|
      s = i[:step].abs
      raise CricketError, 'Step must not be 0' if s.zero?

      q = i[:value] / s.to_f
      q = case i[:direction]
          when 'up' then (q - 1e-9).ceil
          when 'down' then (q + 1e-9).floor
          else q.round
          end
      s == s.round ? q * s.round : (q * s).round(9)
    end
  end
end
