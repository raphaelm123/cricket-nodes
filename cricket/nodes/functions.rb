# frozen_string_literal: true

require_relative '../core/gallery'

# Ready-made functions: waves, easing and the usual functions of a calculator. The Formula node can do
# all of this too; these are quicker to find and to drive with sliders.
module Cricket
  module Functions
    D = Math::PI / 180
    TRIG = {
      'sine' => ->(x) { Math.sin(x * D) }, 'cosine' => ->(x) { Math.cos(x * D) }, 'tangent' => ->(x) { Functions.tangent(x) },
      'arc sine' => ->(x) { Functions.within(x) { Math.asin(x) / D } }, 'arc cosine' => ->(x) { Functions.within(x) { Math.acos(x) / D } },
      'arc tangent' => ->(x) { Math.atan(x) / D }
    }.freeze
    ONE = {
      'square root' => ->(x) { Functions.positive(x, 'square root') { Math.sqrt(x) } }, 'square' => ->(x) { x * x }, 'cube' => ->(x) { x**3 }, 'cube root' => ->(x) { Math.cbrt(x) },
      'absolute' => ->(x) { x.abs }, 'negative' => ->(x) { -x }, 'one divided by' => ->(x) { x.zero? ? raise(CricketError, 'Cannot divide by zero') : 1.0 / x },
      'exponential' => ->(x) { Math.exp(x) }, 'natural log' => ->(x) { Functions.above(x) { Math.log(x) } }, 'log 10' => ->(x) { Functions.above(x) { Math.log10(x) } },
      'sign' => ->(x) { x <=> 0 }, 'fraction' => ->(x) { x - x.floor }, 'degrees to radians' => ->(x) { x * D }, 'radians to degrees' => ->(x) { x / D }
    }.freeze
    # Each goes from -1 to 1 and repeats every 1.
    WAVES = {
      'sine' => ->(t) { Math.sin(t * 2 * Math::PI) }, 'cosine' => ->(t) { Math.cos(t * 2 * Math::PI) },
      'triangle' => ->(t) { u = (t + 0.25) % 1.0; 1 - (4 * (u - 0.5).abs) }, 'square' => ->(t) { (t % 1.0) < 0.5 ? 1.0 : -1.0 },
      'sawtooth' => ->(t) { (2 * (t % 1.0)) - 1 }, 'bumps' => ->(t) { (2 * Math.sin(t * Math::PI).abs) - 1 }
    }.freeze
    # 0..1 in. Those in the first group go from 0 to 1, those in the second rise and fall again.
    SHAPES = {
      'straight' => ->(t, _) { t }, 'smooth' => ->(t, k) { a = t**k; (s = a + ((1 - t)**k)).zero? ? t : a / s },
      'slow start' => ->(t, k) { t**k }, 'slow end' => ->(t, k) { 1 - ((1 - t)**k) },
      'overshoot' => ->(t, k) { u = t - 1; (u * u * (((k + 1) * u) + k)) + 1 },
      'spring' => ->(t, k) { t.zero? || t == 1 ? t : 1 - (Math.exp(-5 * t) * Math.cos(t * 2 * Math::PI * k)) },
      'bounce' => ->(t, _) { Functions.bounce(t) }, 'hill' => ->(t, k) { t.zero? || t == 1 ? 0.0 : Math.sin(t * Math::PI)**(k / 2.0) },
      'parabola' => ->(t, _) { 4 * t * (1 - t) }, 'bell' => ->(t, k) { Math.exp(-((t - 0.5)**2) * 8 * k) }, 'peak' => ->(t, k) { (1 - (2 * (t - 0.5).abs))**(k / 2.0) }
    }.freeze

    module_function

    def tangent(x)
      raise CricketError, "The tangent of #{x.round(3)} degrees has no answer" if ((x - 90) % 180).abs < 1e-9

      Math.tan(x * D)
    end

    def within(x) = x.abs <= 1 + 1e-9 ? yield : raise(CricketError, 'An arc sine or arc cosine only takes numbers from -1 to 1')
    def positive(x, name) = x >= 0 ? yield : raise(CricketError, "A #{name} needs a number that is not negative")
    def above(x) = x.positive? ? yield : raise(CricketError, 'A logarithm needs a number above 0')

    def bounce(t)
      n = 7.5625
      d = 2.75
      return n * t * t if t < 1 / d
      return (n * ((t - (1.5 / d))**2)) + 0.75 if t < 2 / d
      return (n * ((t - (2.25 / d))**2)) + 0.9375 if t < 2.5 / d

      (n * ((t - (2.625 / d))**2)) + 0.984375
    end

    # Straight between the values, or with a smooth bend through them.
    def between(values, t, smooth)
      return values[0] if values.size == 1

      x = t.clamp(0.0, 1.0) * (values.size - 1)
      i = [x.floor, values.size - 2].min
      u = x - i
      b, c = values[i, 2]
      return b + ((c - b) * u) unless smooth

      a = i.zero? ? (b * 2) - c : values[i - 1]
      d = values[i + 2] || (c * 2) - b
      ((b * 2) + ((c - a) * u) + (((a * 2) - (b * 5) + (c * 4) - d) * (u * u)) + (((b * 3) - (c * 3) + d - a) * (u**3))) * 0.5
    end
  end

  module Functions
    TRIG_LOOK = Gallery.plain(TRIG, 'sine' => 'Angle in, -1 to 1 out: opposite side divided by the longest', 'cosine' => 'Angle in, -1 to 1 out: side beside the angle divided by the longest', 'tangent' => 'Angle in, steepness out: rise divided by run',
                                    'arc sine' => 'Number in, angle out', 'arc cosine' => 'Number in, angle out', 'arc tangent' => 'Steepness in, angle out') do |n|
      from, to = { 'sine' => [0, 360], 'cosine' => [0, 360], 'tangent' => [-80, 80], 'arc tangent' => [-6, 6] }.fetch(n, [-1, 1])
      Gallery.graph(from.to_f, to.to_f) { |x| TRIG[n].(x) }
    end
    ONE_LOOK = Gallery.plain(ONE, 'square root' => '9 becomes 3', 'square' => '3 becomes 9', 'cube' => '3 becomes 27', 'cube root' => '27 becomes 3', 'absolute' => '-3 becomes 3', 'negative' => '3 becomes -3', 'one divided by' => '4 becomes 0.25',
                                  'exponential' => '1 becomes 2.718', 'natural log' => '2.718 becomes 1', 'log 10' => '1000 becomes 3', 'sign' => '-5 becomes -1, 5 becomes 1', 'fraction' => '3.7 becomes 0.7',
                                  'degrees to radians' => '180 becomes 3.142', 'radians to degrees' => '3.142 becomes 180') do |n|
      from, to = { 'square root' => [0, 4], 'natural log' => [0.05, 4], 'log 10' => [0.05, 4], 'one divided by' => [0.25, 4], 'fraction' => [0, 2.99] }.fetch(n, [-2, 2])
      Gallery.graph(from.to_f, to.to_f) { |x| ONE[n].(x) }
    end
    WAVES_LOOK = Gallery.plain(WAVES, 'sine' => 'Starts in the middle', 'cosine' => 'Starts at the top', 'triangle' => 'Straight up and down', 'square' => 'High, then low', 'sawtooth' => 'Rises, then drops', 'bumps' => 'Bounces off the bottom') { |n| Gallery.graph(0.0, 2.0) { |x| WAVES[n].(x) } }
    SHAPES_LOOK = Gallery.plain(SHAPES, 'straight' => 'No change', 'smooth' => 'Soft start and end', 'slow start' => 'Then faster', 'slow end' => 'Fast first', 'overshoot' => 'Goes a little too far and comes back', 'spring' => 'Swings to rest', 'bounce' => 'Like a ball that drops',
                                        'hill' => 'Up and down again', 'parabola' => 'The path of a ball', 'bell' => 'Soft hill in the middle', 'peak' => 'Sharp point in the middle') { |n| Gallery.graph { |x| SHAPES[n].(x, 2.0) } }
  end

  node 'trig', 'Sine, cosine, tangent', category: 'Maths', keywords: %w[sin cos tan asin acos atan trigonometry angle arc],
       doc: 'The sine, cosine or tangent of an angle in degrees, and their opposites, which give an angle back.' do
    input :x, :number, required: true, label: 'Value', doc: 'Degrees. For the arc functions a number from -1 to 1'
    input :function, :text, default: 'sine', gallery: Functions::TRIG_LOOK, wire: false
    output :result, :number
    compute { |i| Functions::TRIG[i[:function]].(i[:x]) }
  end

  node 'number_wave', 'Wave of numbers', category: 'Maths', keywords: %w[sine cosine triangle square sawtooth oscillate ripple period],
       doc: 'Turns steadily rising numbers into a wave: heights, sizes, angles. One full wave every "wavelength". Connect Range, Series or a distance.' do
    input :x, :number, required: true, label: 'Value'
    input :shape, :text, default: 'sine', gallery: Functions::WAVES_LOOK, wire: false
    input :wavelength, :number, default: 10, doc: 'How far the value goes for one full wave'
    input :height, :number, default: 1, doc: 'How far it goes up and down from the middle'
    input :middle, :number, default: 0
    input :shift, :number, default: 0, step: 0.05, doc: 'Moves the wave along: 0.25 = a quarter of a wave'
    output :result, :number
    compute do |i|
      raise CricketError, 'The wavelength cannot be 0' if i[:wavelength].zero?

      i[:middle] + (i[:height] * Functions::WAVES[i[:shape]].((i[:x] / i[:wavelength].to_f) + i[:shift]))
    end
  end

  node 'ripples', 'Ripples', category: 'Maths', keywords: %w[water rings interference drops wave concentric],
       doc: 'The height at each point of rings that spread from one or more centres, like drops in water. Move a grid up by it, or size things with it.' do
    input :points, :point, required: true
    input :centres, :point, access: :list, default: [[0, 0, 0]]
    input :wavelength, :number, default: 1000, min: 0.001, label: 'Wavelength', doc: 'Distance between two rings'
    input :height, :number, default: 100
    input :fade, :number, default: 0, min: 0, doc: 'Distance at which a ring has lost half its height. 0 = never'
    input :shift, :number, default: 0, step: 0.05, doc: 'Moves the rings outwards: 1 = one whole ring'
    output :height, :number
    compute do |i|
      i[:centres].sum(0.0) do |c|
        d = i[:points].distance(c)
        i[:height] * Math.cos(((d / i[:wavelength].to_f) - i[:shift]) * 2 * Math::PI) * (i[:fade].positive? ? 0.5**(d / i[:fade]) : 1)
      end
    end
  end

  node 'ease', 'Shape a value', category: 'Maths', keywords: %w[graph mapper ease easing gaussian bell parabola power bounce spring smooth sigmoid],
       doc: 'Bends an even 0..1 into a well-known shape: slow start, bell, bounce and more. Use Curve editor to draw your own.' do
    input :t, :number, required: true, label: 'Value 0..1', doc: 'Outside 0..1 the nearest end is used'
    input :shape, :text, default: 'smooth', gallery: Functions::SHAPES_LOOK, wire: false
    input :strength, :number, default: 2, min: 0.1, max: 20, step: 0.1, doc: '2 is normal. Higher is stronger, or more swings for a spring'
    input :low, :number, default: 0
    input :high, :number, default: 1
    output :result, :number
    compute { |i| i[:low] + ((i[:high] - i[:low]) * Functions::SHAPES[i[:shape]].(i[:t].clamp(0.0, 1.0).to_f, i[:strength])) }
  end

  node 'function', 'Function of a number', category: 'Maths', keywords: %w[sqrt root square cube abs absolute negative log ln exp reciprocal radians degrees sign fraction],
       doc: 'One of the usual functions of a calculator: roots, logarithms, absolute value and so on.' do
    input :x, :number, required: true, label: 'Value'
    input :function, :text, default: 'square root', gallery: Functions::ONE_LOOK, wire: false
    output :result, :number
    compute { |i| Functions::ONE[i[:function]].(i[:x]) }
  end

  node 'power', 'Power', category: 'Maths', keywords: %w[exponent ^ raise square],
       doc: 'a to the power b. 2 squares it, 0.5 takes the square root.' do
    input :a, :number, required: true
    input :b, :number, default: 2, label: 'Power'
    output :result, :number
    compute do |i|
      r = i[:a]**i[:b]
      raise CricketError, 'This power has no real answer' if r.is_a?(Complex) || (r.is_a?(Float) && !r.finite?)

      r.is_a?(Rational) ? r.to_f : r
    rescue ZeroDivisionError
      raise CricketError, '0 cannot be raised to a negative power'
    end
  end

  node 'remainder', 'Remainder', category: 'Maths', keywords: %w[modulo modulus mod % every nth alternate odd even repeat],
       doc: 'What is left after dividing, for patterns that repeat: every third item has remainder 0 when divided by 3.' do
    input :a, :number, required: true
    input :b, :number, default: 2, label: 'Divide by'
    output :remainder, :number
    output :times, :int, doc: 'How many whole times it fits'
    compute do |i|
      raise CricketError, 'Cannot divide by zero' if i[:b].zero?

      { remainder: i[:a] % i[:b], times: i[:a].div(i[:b]) }
    end
  end

  node 'blend_numbers', 'Blend between numbers', category: 'Maths', keywords: %w[interpolate lerp mix data between smooth],
       doc: 'Reads a list of numbers as one smooth run: 0 gives the first, 1 the last, 0.5 halfway. Turns five sizes into fifty.' do
    input :values, :number, access: :list, required: true
    input :t, :number, default: 0.5, label: 'Place 0..1', step: 0.01
    input :smooth, :bool, default: true, doc: 'Off = straight between the values'
    output :result, :number
    compute do |i|
      raise CricketError, 'There are no numbers to blend' if i[:values].empty?

      Functions.between(i[:values], i[:t], i[:smooth])
    end
  end

  node 'fibonacci', 'Fibonacci numbers', category: 'Maths', keywords: %w[golden ratio sequence growth series],
       doc: 'Each number is the sum of the two before it: 1, 1, 2, 3, 5, 8.' do
    input :count, :int, default: 10, min: 1, max: 70
    input :first, :number, default: 1
    input :second, :number, default: 1
    output :numbers, :number, access: :list
    compute do |i|
      a = [i[:first], i[:second]]
      a << (a[-1] + a[-2]) while a.size < i[:count]
      a.first(i[:count])
    end
  end

  node 'spread', 'Statistics', category: 'Maths', keywords: %w[median deviation variance average middle statistics],
       doc: 'The middle value of a list and how far the values spread round their average.' do
    input :values, :number, access: :list, required: true
    output :median, :number
    output :average, :number
    output :deviation, :number, label: 'Standard deviation'
    compute do |i|
      v = i[:values].sort
      raise CricketError, 'There are no numbers' if v.empty?

      n = v.size
      mean = v.sum / n.to_f
      { median: n.odd? ? v[n / 2] : (v[(n / 2) - 1] + v[n / 2]) / 2.0, average: mean, deviation: Math.sqrt(v.sum { |x| (x - mean)**2 } / n) }
    end
  end
end
