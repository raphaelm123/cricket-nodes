# frozen_string_literal: true

require_relative '../core/gallery'

# Formulas, curves, surfaces and deformations that everybody knows by name, to choose from a picture instead of typing them.
module Cricket
  module ReadyMade
    module_function

    D = Math::PI / 180

    def sin(a) = Math.sin(a * D)
    def cos(a) = Math.cos(a * D)
    def tan(a) = Math.tan(a * D)
    def arc(v) = Math.acos(v.clamp(-1.0, 1.0)) / D

    def need(test, text)
      raise CricketError, text unless test
    end

    def above(value, what) = need(value.positive?, "#{what} must be more than 0")

    # ---- sums ----------------------------------------------------------------------

    TRI = 'M5 33H35V9Z'
    ROUND = 'M20 5A15 15 0 1 1 19.9 5Z'
    ARCH = 'M4 30A20 20 0 0 1 36 30Z'
    SUMS = Gallery.new do |g|
      s = 'Slopes and triangles'
      g.add('diagonal of a rectangle', s, 'Corner to corner, by Pythagoras', path: 'M5 9H35V31H5ZM5 31L35 9', a: ['Width', 400, 'mm'], b: ['Height', 300, 'mm']) { |a, b| Math.hypot(a, b) }
      g.add('height of a slope', s, 'How far a slope rises over a distance', path: "#{TRI}M31 33V29H35", a: ['Distance', 3000, 'mm'], b: ['Slope', 30, '°']) { |a, b| need(b.abs < 89.99, 'The slope must be less than 90'); a * tan(b) }
      g.add('length of a slope', s, 'The length along a slope, such as a rafter', path: "#{TRI}M8 29L33 6", a: ['Distance', 3000, 'mm'], b: ['Slope', 30, '°']) { |a, b| need(b.abs < 89.99, 'The slope must be less than 90'); a / cos(b) }
      g.add('angle of a slope', s, 'From the height and the distance, in degrees', path: "#{TRI}M14 33A9 9 0 0 0 12 27", a: ['Distance', 3000, 'mm'], b: ['Height', 1000, 'mm']) { |a, b| Math.atan2(b, a) / D }
      g.add('slope in percent', s, '45° is 100 %. Rules for wheelchair ramps mostly allow 5 to 8 %', path: 'M5 33H35V17ZM7 17L16 6M8 7A2 2 0 1 0 8.1 7M15 13A2 2 0 1 0 15.1 13', a: ['Slope', 5, '°']) { |a| need(a.abs < 89.99, 'The slope must be less than 90'); tan(a) * 100 }
      g.add('third side of a triangle', s, 'From two sides and the angle between them', path: 'M5 32H35L16 8ZM12 32A8 8 0 0 0 9 26', a: ['Side', 300, 'mm'], b: ['Other side', 400, 'mm'], c: ['Angle between', 60, '°']) { |a, b, c| Math.sqrt([(a * a) + (b * b) - (2 * a * b * cos(c)), 0.0].max) }
      g.add('angle in a triangle', s, 'From three sides: the angle opposite the first', path: 'M5 32H35L16 8ZM13 13A7 7 0 0 0 20 14', a: ['Side opposite', 500, 'mm'], b: ['Second side', 400, 'mm'], c: ['Third side', 300, 'mm']) do |a, b, c|
        above(b, 'Second side')
        above(c, 'Third side')
        need(a <= b + c && b <= a + c && c <= a + b, 'These sides do not meet in a triangle')
        arc(((b * b) + (c * c) - (a * a)) / (2 * b * c))
      end
      s = 'Circles and arches'
      g.add('length round a circle', s, 'The circumference', path: "#{ROUND}M8 6A19 19 0 0 1 33 6", a: ['Diameter', 100, 'mm']) { |a| Math::PI * a }
      g.add('diameter from the length round', s, 'Measure round a pipe or a tree with a tape', path: "#{ROUND}M5 20H35", a: ['Length round', 314.16, 'mm']) { |a| a / Math::PI }
      g.add('length of an arc', s, 'Along the curve', path: 'M6 28A17 17 0 0 1 34 28M6 28L20 36L34 28', a: ['Radius', 500, 'mm'], b: ['Angle', 90, '°']) { |a, b| a * b * D }
      g.add('chord of an arc', s, 'Straight from one end to the other', path: "#{ARCH}", a: ['Radius', 500, 'mm'], b: ['Angle', 90, '°']) { |a, b| 2 * a * sin(b / 2) }
      g.add('radius of an arch', s, 'From how wide and how high it is', path: "#{ARCH}M20 30V17", a: ['Width', 3000, 'mm'], b: ['Height', 500, 'mm']) { |a, b| above(b, 'Height'); ((a * a / 4) + (b * b)) / (2 * b) }
      g.add('height of an arch', s, 'From how wide it is and its radius', path: "#{ARCH}M20 30V17M17 20L20 17L23 20", a: ['Width', 3000, 'mm'], b: ['Radius', 2500, 'mm']) { |a, b| need(b >= a / 2, 'The radius must be at least half the width'); b - Math.sqrt((b * b) - (a * a / 4)) }
      g.add('side of a polygon', s, 'In a circle through its corners', path: 'M20 5L34 13V27L20 35L6 27V13Z', a: ['Radius', 500, 'mm'], b: ['Number of sides', 6]) { |a, b| need(b >= 3, 'A polygon has at least 3 sides'); 2 * a * Math.sin(Math::PI / b) }
      g.add('radius of a polygon', s, 'Of the circle through its corners, for sides of a given length', path: 'M20 5L34 13V27L20 35L6 27V13ZM20 20L34 13', a: ['Side', 500, 'mm'], b: ['Number of sides', 6]) { |a, b| need(b >= 3, 'A polygon has at least 3 sides'); a / (2 * Math.sin(Math::PI / b)) }
      g.add('how many fit round a circle', s, 'Things of a given width side by side, rounded down', path: 'M20 5V11M20 29V35M5 20H11M29 20H35M9.500 9.500L13.500 13.500M30.500 9.500L26.500 13.500M9.500 30.500L13.500 26.500M30.500 30.500L26.500 26.500', a: ['Diameter', 1000, 'mm'], b: ['Width of one', 100, 'mm']) { |a, b| above(b, 'Width of one'); (Math::PI * a / b + 1e-9).floor }
      s = 'Areas, volumes and weight'
      g.add('area of a circle', s, 'In the square of your unit', path: "#{ROUND}M8 14L14 8M6 21L21 6M9 29L29 9M18 34L34 18", a: ['Diameter', 100, 'mm']) { |a| Math::PI * a * a / 4 }
      g.add('area of a triangle', s, 'From its three sides', path: 'M5 32H35L16 8ZM12 30L20 16M20 30L25 21', a: ['First side', 300, 'mm'], b: ['Second side', 400, 'mm'], c: ['Third side', 500, 'mm']) do |a, b, c|
        need(a <= b + c && b <= a + c && c <= a + b, 'These sides do not meet in a triangle')
        h = (a + b + c) / 2
        Math.sqrt([h * (h - a) * (h - b) * (h - c), 0.0].max)
      end
      g.add('volume of a cylinder', s, 'A round bar, a tank, a column', path: 'M8 10A12 4 0 1 1 32 10A12 4 0 1 1 8 10V30A12 4 0 0 0 32 30V10', a: ['Diameter', 100, 'mm'], b: ['Height', 1000, 'mm']) { |a, b| Math::PI * a * a / 4 * b }
      g.add('volume of a cone', s, 'With a flat round base', path: 'M8 30L20 6L32 30A12 4 0 1 1 8 30A12 4 0 1 1 32 30', a: ['Diameter', 100, 'mm'], b: ['Height', 1000, 'mm']) { |a, b| Math::PI * a * a / 12 * b }
      g.add('volume of a ball', s, 'A full sphere', path: "#{ROUND}M5 20A15 5 0 0 0 35 20", a: ['Diameter', 100, 'mm']) { |a| Math::PI * (a**3) / 6 }
      g.add('litres in a box', s, 'Sizes in mm give litres', path: 'M6 14L20 7L34 14V28L20 35L6 28ZM6 14L20 21L34 14M20 21V35', a: ['Length', 1000, 'mm'], b: ['Width', 500, 'mm'], c: ['Height', 400, 'mm']) { |a, b, c| a * b * c / 1e6 }
      g.add('weight', s, 'Steel 7850, aluminium 2700, concrete 2400, oak 700, plywood 600', path: 'M12 14H28L33 34H7ZM16 14A4 4 0 1 1 24 14', a: ['Volume', 1_000_000, 'mm³'], b: ['Density', 7850, 'kg/m³']) { |a, b| a * b / 1e9 }
      g.add('weight of a tube', s, 'Round tube, in kg', path: "#{ROUND}M20 10A10 10 0 1 1 19.9 10Z", a: ['Outside diameter', 48.3, 'mm'], b: ['Wall', 3, 'mm'], c: ['Length', 1000, 'mm'], d: ['Density', 7850, 'kg/m³']) { |a, b, c, d| need(b * 2 <= a, 'The wall is thicker than half the diameter'); Math::PI * (a - b) * b * c * d / 1e9 }
      s = 'Stairs and spacing'
      g.add('number of steps', s, 'So that no step is higher than you allow', path: 'M5 34V27H13V20H21V13H29V6H35', a: ['Height to climb', 2800, 'mm'], b: ['Highest step', 180, 'mm']) { |a, b| above(b, 'Highest step'); (a / b - 1e-9).ceil }
      g.add('comfortable tread', s, 'Two steps up plus one tread make 630 mm', path: 'M5 30H16V20H27V10H35M16 34H27M18 32L16 34L18 36M25 32L27 34L25 36', a: ['Height of a step', 175, 'mm']) { |a| 630 - (2 * a) }
      g.add('number of gaps', s, 'So that no gap is wider than you allow, as between balusters', path: 'M6 8V32M15.300 8V32M24.600 8V32M34 8V32M8 20H13', a: ['Length', 3000, 'mm'], b: ['Widest gap', 100, 'mm'], c: ['Thickness of a post', 0, 'mm']) { |a, b, c| above(b + c, 'Widest gap'); [((a + c) / (b + c) - 1e-9).ceil, 1].max }
      g.add('gap between equal things', s, 'The clear space left between them, with one at each end', path: 'M5 10H11V30H5ZM17 10H23V30H17ZM29 10H35V30H29Z', a: ['Length', 3000, 'mm'], b: ['How many', 10], c: ['Thickness of one', 40, 'mm']) { |a, b, c| need(b >= 2, 'At least 2 are needed'); (a - (b * c)) / (b - 1) }
      g.add('golden ratio', s, 'The shorter side that goes with a longer one', path: 'M4 10H36V30H4ZM24 10V30', a: ['Longer side', 1000, 'mm']) { |a| a / 1.618033988749895 }
      s = 'Percent and units'
      g.add('percent of', s, '20 percent of 150 is 30', path: 'M9 31L31 9M12 9A4 4 0 1 0 12.1 9M28 23A4 4 0 1 0 28.1 23', a: ['Percent', 20, '%'], b: ['Of', 150]) { |a, b| a * b / 100 }
      g.add('how many percent', s, '30 is 20 percent of 150', path: 'M9 31L31 9M12 9A4 4 0 1 0 12.1 9M28 23A4 4 0 1 0 28.1 23M5 36H12', a: ['Part', 30], b: ['Whole', 150]) { |a, b| need(!b.zero?, 'Whole must not be 0'); a / b * 100 }
      g.add('add percent', s, 'Waste, tax or a margin on top', path: 'M9 31L31 9M12 9A4 4 0 1 0 12.1 9M28 23A4 4 0 1 0 28.1 23M34 3V9M31 6H37', a: ['Value', 100], b: ['Percent', 10, '%']) { |a, b| a * (1 + (b / 100)) }
      ruler = 'M4 14H36V26H4ZM10 14V20M16 14V18M22 14V20M28 14V18'
      g.add('inches to mm', s, '1 inch is 25.4 mm', path: ruler, a: ['Inches', 1, '"']) { |a| a * 25.4 }
      g.add('mm to inches', s, '25.4 mm is 1 inch', path: ruler, a: ['Millimetres', 25.4, 'mm']) { |a| a / 25.4 }
      g.add('feet and inches to mm', s, '1 foot is 304.8 mm', path: ruler, a: ['Feet', 1, "'"], b: ['Inches', 0, '"']) { |a, b| (a * 304.8) + (b * 25.4) }
      g.add('metres to mm', s, '1 m is 1000 mm', path: ruler, a: ['Metres', 1, 'm']) { |a| a * 1000 }
      g.add('mm² to m²', s, 'For areas that Cricket measures', path: 'M7 7H33V33H7ZM20 7V33M7 20H33', a: ['Area', 1_000_000, 'mm²']) { |a| a / 1e6 }
      g.add('mm³ to m³', s, 'For volumes that Cricket measures', path: 'M6 14L20 7L34 14V28L20 35L6 28ZM6 14L20 21L34 14M20 21V35', a: ['Volume', 1_000_000_000, 'mm³']) { |a| a / 1e9 }
    end

    # What a sum gives, to show it with its unit.
    UNITS = Hash.new('mm').merge('angle of a slope' => '°', 'slope in percent' => '%', 'angle in a triangle' => '°', 'how many fit round a circle' => '', 'number of steps' => '', 'number of gaps' => '',
                                 'area of a circle' => 'mm²', 'area of a triangle' => 'mm²', 'volume of a cylinder' => 'mm³', 'volume of a cone' => 'mm³', 'volume of a ball' => 'mm³', 'litres in a box' => 'litres',
                                 'weight' => 'kg', 'weight of a tube' => 'kg', 'percent of' => '', 'how many percent' => '%', 'add percent' => '', 'mm to inches' => '"', 'mm² to m²' => 'm²', 'mm³ to m³' => 'm³').freeze

    # ---- lists of numbers -------------------------------------------------------------

    # t runs from 0 to 1, k is the place in the list, n how many there are. Each gives 0 to 1.
    PATTERNS = Gallery.new do |g|
      wave = ->(x) { (1 - Math.cos(x * 2 * Math::PI)) / 2 }
      times = { a: ['How often', 3] }
      power = { a: ['Strength', 2] }
      pic = ->(*args, &f) { Gallery.graph { |t| f.(t, 0, 2, *args) } }
      make = lambda do |name, group, note, asks = {}, &f|
        g.add(name, group, note, path: pic.(*asks.values.map { |v| v[1] }, &f), **asks, &f)
      end
      s = 'From low to high'
      make.('even steps', s, 'A straight line from Low to High') { |t| t }
      make.('slow start', s, 'Hardly changes at first, then faster', power) { |t, _, _, a| t**a.clamp(0.05, 50) }
      make.('slow end', s, 'Fast at first, then flattens out', power) { |t, _, _, a| 1 - ((1 - t)**a.clamp(0.05, 50)) }
      make.('soft start and end', s, 'An S shape', power) { |t, _, _, a| a = a.clamp(0.05, 50); t < 0.5 ? ((2 * t)**a) / 2 : 1 - (((2 - (2 * t))**a) / 2) }
      make.('stairs', s, 'A few equal levels', a: ['Levels', 4]) { |t, _, _, a| a = [a.round, 1].max; a == 1 ? 0.0 : [(t * a).floor, a - 1].min / (a - 1.0) }
      make.('each times as large', s, 'Grows by the same factor each time, like 1, 2, 4, 8', a: ['Last is so many times the first', 16]) { |t, _, _, a| a = a.clamp(1.0001, 1e9); ((a**t) - 1) / (a - 1) }
      s = 'Up and down'
      make.('arch', s, 'Highest in the middle') { |t| 1 - ((2 * t) - 1)**2 }
      make.('half round', s, 'A half circle: steep at the ends') { |t| Math.sqrt([1 - (((2 * t) - 1)**2), 0.0].max) }
      make.('bell', s, 'A soft hill in the middle', a: ['How narrow', 3]) { |t, _, _, a| Math.exp(-(((t - 0.5) * 2 * a)**2)) }
      make.('valley', s, 'Lowest in the middle') { |t| ((2 * t) - 1)**2 }
      make.('tent', s, 'Straight up, then straight down') { |t| 1 - ((2 * t) - 1).abs }
      s = 'Again and again'
      make.('waves', s, 'Smooth up and down', times) { |t, _, _, a| wave.(t * a) }
      make.('zigzag', s, 'Straight up and down', times) { |t, _, _, a| 1 - (((t * a % 1) * 2) - 1).abs }
      make.('saw', s, 'Rises, then drops', times) { |t, _, _, a| (t * a) % 1 }
      make.('on and off', s, 'Low, high, low, high', times) { |t, _, _, a| (t * a) % 1 < 0.5 ? 0.0 : 1.0 }
      make.('bouncing', s, 'Bumps that never go below Low', times) { |t, _, _, a| Math.sin(t * a * Math::PI).abs }
      make.('waves that grow', s, 'Small at first', times) { |t, _, _, a| 0.5 + (Math.sin(t * a * 2 * Math::PI) * t / 2) }
      make.('waves that fade', s, 'Like a plucked string', times) { |t, _, _, a| 0.5 + (Math.sin(t * a * 2 * Math::PI) * ((1 - t)**2) / 2) }
      make.('heartbeat', s, 'Flat with sharp beats', times) { |t, _, _, a| x = ((t * a) % 1) - 0.5; 0.25 + (0.75 * Math.exp(-((x * 14)**2))) - (0.25 * Math.exp(-(((x - 0.14) * 16)**2))) }
      s = 'Irregular'
      g.add('every other one', s, 'Low, high, low, high, one by one', path: Gallery.graph(0, 7, 7) { |k| k.round % 2 }) { |_, k| (k % 2).to_f }
      g.add('random', s, 'Any value. Another seed gives other numbers', path: Gallery.graph(0, 14, 14) { |k| ((k.round * 7919) % 97) / 97.0 }, a: ['Seed', 1]) { |_, k, _, a| Rng.new((a.round * 100_003) + k).between(0.0, 1.0) }
      g.add('rolling hills', s, 'Random but smooth', path: Gallery.graph { |t| Noise.at(V3[t * 3000, 0, 0], scale: 1000, seed: 4, octaves: 2) }, a: ['How many hills', 4], b: ['Seed', 1]) { |t, _, _, a, b| ((Noise.at(V3[t * a * 1000, 0, 0], scale: 1000, seed: b.round, octaves: 2) * 0.8) + 0.5).clamp(0.0, 1.0) }
    end

    # ---- curves -------------------------------------------------------------------------

    # Each gives points for t from 0 to 1. closed: the end meets the start.
    CURVES = Gallery.new do |g|
      turn = 2 * Math::PI
      make = lambda do |name, group, note, closed, asks = {}, &f|
        nums = asks.values.map { |v| v[1].to_f }
        pts = Array.new(301) { |k| f.(k / 300.0, *nums) }
        g.add(name, group, note, path: Gallery.draw([pts.map { |p| p[2] ? Gallery.tilt(p) : p }]), **asks, &f).closed = closed
      end
      s = 'Closed'
      make.('heart', s, 'For valentines and jewellery', true) { |t| a = t * turn; [16 * (Math.sin(a)**3), (13 * Math.cos(a)) - (5 * Math.cos(2 * a)) - (2 * Math.cos(3 * a)) - Math.cos(4 * a)] }
      make.('egg', s, 'Round at one end, narrower at the other', true, a: ['Pointed', 0.2]) { |t, a| w = t * turn; [Math.cos(w) * 0.75 * (1 - (a.clamp(-0.9, 0.9) * Math.sin(w))), Math.sin(w)] }
      make.('drop', s, 'A water drop with a point', true, a: ['Slender', 2]) { |t, a| w = t * turn; [Math.sin(w) * (Math.sin(w / 2).abs**a.clamp(0.2, 20)) * 0.8, Math.cos(w)] }
      make.('flower', s, 'A ring with waves', true, a: ['Petals', 6], b: ['Depth', 0.25]) { |t, a, b| w = t * turn; r = 1 + (b * Math.cos(a.round * w)); [r * Math.cos(w), r * Math.sin(w)] }
      make.('rose', s, 'Loops that all meet in the middle. Even numbers give twice as many', true, a: ['Petals', 5]) { |t, a| n = [a.round, 1].max; w = t * (n.odd? ? Math::PI : turn); r = Math.cos(n * w); [r * Math.cos(w), r * Math.sin(w)] }
      make.('gear waves', s, 'Soft teeth, as on a cookie cutter', true, a: ['Teeth', 12], b: ['Depth', 0.12]) { |t, a, b| w = t * turn; r = 1 + (b * Math.tanh(3 * Math.sin(a.round * w))); [r * Math.cos(w), r * Math.sin(w)] }
      make.('figure eight', s, 'The sign for infinity', true) { |t| w = t * turn; q = 1 + (Math.sin(w)**2); [Math.cos(w) / q, Math.sin(w) * Math.cos(w) / q] }
      make.('four-pointed star', s, 'Hollow sides, sharp points', true) { |t| w = t * turn; [Math.cos(w)**3, Math.sin(w)**3] }
      make.('three-pointed star', s, 'A rounded triangle with hollow sides', true) { |t| w = t * turn; [(2 * Math.cos(w)) + Math.cos(2 * w), (2 * Math.sin(w)) - Math.sin(2 * w)] }
      make.('rounded triangle', s, 'As wide in every direction', true) { |t| w = t * turn; [(8 * Math.cos(w)) + Math.cos(2 * w), (8 * Math.sin(w)) - Math.sin(2 * w)] }
      make.('kidney', s, 'A round shape with a dent', true) { |t| w = t * turn; [(2 * Math.cos(w)) - Math.cos(2 * w), (2 * Math.sin(w)) - Math.sin(2 * w)] }
      make.('butterfly', s, 'Four wings', true) { |t| w = t * turn; r = Math.exp(Math.sin(w)) - (2 * Math.cos(4 * w)) + (Math.sin(((2 * w) - Math::PI) / 24)**5); [r * Math.cos(w), r * Math.sin(w)] }
      make.('spirograph', s, 'A pen in a small wheel that rolls in a large one', true, a: ['Teeth of the ring', 8], b: ['Teeth of the wheel', 3], c: ['Pen', 0.8]) do |t, a, b, c|
        n = [a.round.abs, 2].max
        m = b.round.abs.clamp(1, n - 1)
        w = t * turn * (m / n.gcd(m))
        q = (n - m).to_f
        [(q * Math.cos(w)) + (c * m * Math.cos(q / m * w)), (q * Math.sin(w)) - (c * m * Math.sin(q / m * w))]
      end
      make.('woven loops', s, 'Two waves at right angles (Lissajous)', true, a: ['Waves across', 3], b: ['Waves up', 4]) { |t, a, b| w = t * turn; [Math.sin((a.round * w) + (Math::PI / 2)), Math.sin(b.round * w)] }
      s = 'Open'
      make.('parabola', s, 'The path of a ball, and a strong arch', false) { |t| x = (2 * t) - 1; [x, 1 - (x * x)] }
      make.('wave', s, 'Even hills and valleys', false, a: ['Waves', 3], b: ['Height', 0.2]) { |t, a, b| [t, b * Math.sin(t * a * turn) / 2] }
      make.('S curve', s, 'From one level to another without a kink', false) { |t| [t, t * t * (3 - (2 * t)) * 0.6] }
      make.('rolling wheel', s, 'The path of a point on a wheel', false, a: ['Turns', 3]) { |t, a| w = t * a * turn; [w - Math.sin(w), 1 - Math.cos(w)] }
      make.('meander', s, 'A river that swings from side to side', false, a: ['Bends', 3], b: ['Swing', 100, '°']) do |t, a, b|
        n = 160
        x = y = 0.0
        (0...(t * n).round).each { |k| h = b * D * Math.sin((k + 0.5) / n * a * turn); x += Math.cos(h); y += Math.sin(h) }
        [x, y]
      end
      s = 'Spirals'
      make.('even spiral', s, 'The same space between the turns', false, a: ['Turns', 4]) { |t, a| w = t * a * turn; [t * Math.cos(w), t * Math.sin(w)] }
      make.('shell spiral', s, 'Each turn is wider than the last', false, a: ['Turns', 3], b: ['Growth in a turn', 2.5]) { |t, a, b| w = t * a * turn; r = b.clamp(1.0001, 1000)**((t - 1) * a); [r * Math.cos(w), r * Math.sin(w)] }
      make.('road spiral', s, 'Bends more and more, as roads and rails do', false, a: ['Turn at the end', 270, '°']) do |t, a|
        n = 200
        x = y = 0.0
        (0...(t * n).round).each { |k| h = a * D * (((k + 0.5) / n)**2); x += Math.cos(h); y += Math.sin(h) }
        [x, y]
      end
      s = 'In space'
      make.('spring', s, 'Rises evenly while it turns', false, a: ['Turns', 5], b: ['Height', 1.5]) { |t, a, b| w = t * a * turn; [Math.cos(w) / 2, Math.sin(w) / 2, t * b] }
      make.('cone spring', s, 'A spring that gets narrower', false, a: ['Turns', 6], b: ['Height', 1.2]) { |t, a, b| w = t * a * turn; [(1 - t) * Math.cos(w) / 2, (1 - t) * Math.sin(w) / 2, t * b] }
      make.('ball spring', s, 'Wound round a ball', false, a: ['Turns', 8]) { |t, a| w = t * a * turn; q = t * Math::PI; [Math.sin(q) * Math.cos(w) / 2, Math.sin(q) * Math.sin(w) / 2, -Math.cos(q) / 2] }
      make.('crown', s, 'A ring that goes up and down', true, a: ['Points', 6], b: ['Height', 0.3]) { |t, a, b| w = t * turn; [Math.cos(w) / 2, Math.sin(w) / 2, b * Math.cos(a.round * w) / 2] }
      make.('saddle ring', s, 'The seam of a tennis ball', true, a: ['Height', 0.4]) { |t, a| w = t * turn; [(Math.cos(w) * 0.42) + (Math.cos(3 * w) * 0.08), (Math.sin(w) * 0.42) - (Math.sin(3 * w) * 0.08), a * Math.sin(2 * w) / 2 * 1.4] }
      make.('coil round a ring', s, 'A spring bent into a circle', true, a: ['Turns', 16], b: ['Thickness', 0.25]) { |t, a, b| w = t * turn; r = 0.5 * (1 - b) + (b / 2 * Math.cos(a.round * w)); [r * Math.cos(w), r * Math.sin(w), b / 2 * Math.sin(a.round * w)] }
    end

    # ---- surfaces -----------------------------------------------------------------------------

    # Each gives [x, y, z] for u and v from 0 to 1. The size is set afterwards.
    SURFACES = Gallery.new do |g|
      turn = 2 * Math::PI
      make = lambda do |name, group, note, closed, asks = {}, &f|
        nums = asks.values.map { |v| v[1].to_f }
        many = name.match?(/ramp|shell/) ? 60 : 20
        lines = [false, true].flat_map { |swap| (0..(swap && many > 20 ? 24 : 7)).map { |i| n = swap ? 14 : many; (0..n).map { |k| a, b = [k / n.to_f, i / (swap && many > 20 ? 24.0 : 7.0)]; Gallery.tilt(f.(*(swap ? [b, a] : [a, b]), *nums)) } } }
        g.add(name, group, note, path: Gallery.draw(lines), **asks, &f).closed = closed
      end
      square = ->(u, v) { [(2 * u) - 1, (2 * v) - 1] }
      s = 'Roofs and ground'
      make.('saddle', s, 'Two corners up, two down. Built from straight lines (hypar)', nil, a: ['Height', 0.5]) { |u, v, a| x, y = square.(u, v); [x, y, a * x * y] }
      make.('horse saddle', s, 'Up at the front and back, down at the sides', nil, a: ['Height', 0.5]) { |u, v, a| x, y = square.(u, v); [x, y, a * ((x * x) - (y * y)) / 2] }
      make.('barrel vault', s, 'A tunnel roof', nil, a: ['Height', 0.6]) { |u, v, a| x, y = square.(u, v); [x, y, a * Math.sqrt([1 - (x * x), 0.0].max)] }
      make.('pillow', s, 'Highest in the middle, flat along the edges', nil, a: ['Height', 0.5]) { |u, v, a| x, y = square.(u, v); [x, y, a * (1 - (x * x)) * (1 - (y * y))] }
      make.('egg box', s, 'Hills and valleys in both directions', nil, a: ['Hills', 2], b: ['Height', 0.2]) { |u, v, a, b| x, y = square.(u, v); [x, y, b * Math.sin(u * a * turn) * Math.sin(v * a * turn) / 2] }
      make.('rolling waves', s, 'Waves in one direction', nil, a: ['Waves', 3], b: ['Height', 0.2]) { |u, v, a, b| x, y = square.(u, v); [x, y, b * Math.sin(u * a * turn) / 2] }
      make.('ripples', s, 'Rings round the middle, as in water', nil, a: ['Rings', 3], b: ['Height', 0.25]) { |u, v, a, b| x, y = square.(u, v); r = Math.hypot(x, y); [x, y, b * Math.cos(r * a * turn) / (1 + (2 * r)) / 2] }
      make.('circus tent', s, 'A sharp top with hollow sides', nil, a: ['Height', 0.8]) { |u, v, a| x, y = square.(u, v); [x, y, a * Math.exp(-2.5 * Math.hypot(x, y))] }
      make.('wavy shed roof', s, 'Straight along one side, a wave along the other (conoid)', nil, a: ['Waves', 2], b: ['Height', 0.4]) { |u, v, a, b| x, y = square.(u, v); [x, y, b * v * (1 - Math.cos(u * a * turn)) / 2] }
      make.('three-way saddle', s, 'Three valleys and three hills', nil, a: ['Height', 0.4]) { |u, v, a| x, y = square.(u, v); [x, y, a * ((x**3) - (3 * x * y * y)) / 2] }
      s = 'Turned round an axis'
      make.('dome', s, 'Half a ball, or part of one', :u, a: ['Part of a ball', 0.5]) { |u, v, a| w = u * turn; q = v * a.clamp(0.01, 1) * Math::PI; [Math.sin(q) * Math.cos(w), -Math.sin(q) * Math.sin(w), Math.cos(q)] }
      make.('cooling tower', s, 'Narrow in the middle. Built from straight lines (hyperboloid)', :u, a: ['Height', 2.4], b: ['Waist', 0.6]) { |u, v, a, b| w = u * turn; z = (2 * v) - 1; b = b.clamp(0.01, 1); r = Math.sqrt((b * b) + ((1 - (b * b)) * z * z)); [r * Math.cos(w), r * Math.sin(w), z * a / 2] }
      make.('soap film between rings', s, 'The smallest surface between two rings (catenoid)', :u, a: ['Height', 1.2]) { |u, v, a| w = u * turn; z = ((2 * v) - 1) * a.clamp(0.01, 1.3) / 2; c = 0.85; r = c * Math.cosh(z / c); [r * Math.cos(w), r * Math.sin(w), z] }
      make.('vase', s, 'A belly and a neck', :u, a: ['Height', 2.4], b: ['Belly', 0.35]) { |u, v, a, b| w = u * turn; r = 0.6 + (b * Math.sin((v * 1.55 * Math::PI) + 0.2)); [r * Math.cos(w), r * Math.sin(w), v * a] }
      make.('pumpkin', s, 'A ball with ribs', :u, a: ['Ribs', 10], b: ['Depth', 0.12]) { |u, v, a, b| w = u * turn; q = v * Math::PI; r = 1 - (b * (1 - Math.cos(a.round * w).abs)); [r * Math.sin(q) * Math.cos(w), -r * Math.sin(q) * Math.sin(w), Math.cos(q) * 0.75] }
      make.('trumpet', s, 'Opens wider and wider', :u, a: ['Length', 2.2]) { |u, v, a| w = u * turn; r = 0.12 / (1.12 - v); [r * Math.cos(w), r * Math.sin(w), v * a] }
      make.('ring', s, 'A doughnut (torus)', :both, a: ['Thickness', 0.35]) { |u, v, a| w = u * turn; q = v * turn; a = a.clamp(0.01, 0.99); r = 1 - a + (a * Math.cos(q)); [r * Math.cos(w), r * Math.sin(w), a * Math.sin(q)] }
      s = 'Twisted'
      make.('spiral ramp', s, 'A ramp round a post (helicoid)', nil, a: ['Turns', 2], b: ['Height', 1.6], c: ['Hole', 0.2]) { |u, v, a, b, c| w = u * a * turn; r = c + ((1 - c) * v); [r * Math.cos(w), r * Math.sin(w), u * b] }
      make.('strip with one side', s, 'A band with half a turn in it (Moebius)', nil, a: ['Width', 0.7], b: ['Half turns', 1]) { |u, v, a, b| w = u * turn; q = (v - 0.5) * a; h = b.round * w / 2; r = 1 + (q * Math.cos(h)); [r * Math.cos(w), r * Math.sin(w), q * Math.sin(h)] }
      make.('twisted tower', s, 'A square that turns as it rises', :u, a: ['Turn', 90, '°'], b: ['Height', 3]) do |u, v, a, b|
        w = u * turn
        r = 1 / [Math.cos(w).abs, Math.sin(w).abs].max
        q = w + (v * a * D)
        [r * Math.cos(q), r * Math.sin(q), v * b]
      end
      make.('twisted ring', s, 'A ring with a square section that turns', :v, a: ['Quarter turns', 2], b: ['Thickness', 0.3]) do |u, v, a, b|
        w = u * turn
        q = v * turn
        k = b * 0.7 / ((Math.cos(q)**8) + (Math.sin(q)**8))**0.125
        q += a.round * w / 4
        r = 1 - b + (k * Math.cos(q))
        [r * Math.cos(w), r * Math.sin(w), k * Math.sin(q)]
      end
      make.('sea shell', s, 'Winds round and grows', :v, a: ['Turns', 3], b: ['Growth in a turn', 2]) do |u, v, a, b|
        w = u * a * turn
        k = b.clamp(1.01, 100)**((u - 1) * a)
        q = v * turn
        [k * Math.cos(w) * (1 + (0.6 * Math.cos(q))), k * Math.sin(w) * (1 + (0.6 * Math.cos(q))), (k * 0.6 * Math.sin(q)) - (2.2 * k)]
      end
      make.('bottle without an inside', s, 'Passes through itself (Klein)', nil) do |u, v|
        w = u * turn
        q = v * turn
        r = 4 * (1 - (Math.cos(w) / 2))
        x = (6 * Math.cos(w) * (1 + Math.sin(w))) + (w < Math::PI ? r * Math.cos(w) * Math.cos(q) : r * Math.cos(q + Math::PI))
        [x / 10, r * Math.sin(q) / 10, ((16 * Math.sin(w)) + (w < Math::PI ? r * Math.sin(w) * Math.cos(q) : 0)) / 10]
      end
      make.('folded flower', s, 'Curls back through itself (Enneper)', nil, a: ['How far', 1.4]) { |u, v, a| x, y = square.(u, v).map { |k| k * a }; [x - ((x**3) / 3) + (x * y * y), y - ((y**3) / 3) + (y * x * x), (x * x) - (y * y)] }
    end

    # ---- deformations --------------------------------------------------------------------------

    # Each moves a point. x and y run from -1 to 1 over the wider side of the shape, z is in the same measure from the
    # bottom up, h runs from 0 at the bottom to 1 at the top.
    SHAPERS = Gallery.new do |g|
      turn = 2 * Math::PI
      make = lambda do |name, group, note, sample, asks = {}, &f|
        nums = asks.values.map { |v| v[1].to_f }
        see = ->(x, y, z, h) { Gallery.tilt(f.(x, y, z, h, *nums)) }
        lines = if sample == :slab
                  [false, true].flat_map { |swap| (0..5).map { |i| (0..14).map { |k| a, b = [(k / 7.0) - 1, (i / 2.5) - 1]; x, y = swap ? [b, a] : [a, b]; see.(x, y, 0.0, 0.0) } } }
                else
                  square = [[-0.5, -0.5], [0.5, -0.5], [0.5, 0.5], [-0.5, 0.5]]
                  rings = (0..6).map { |i| square.each_index.flat_map { |k| a, b = square[k - 1], square[k]; (0..5).map { |q| see.(a[0] + ((b[0] - a[0]) * q / 5.0), a[1] + ((b[1] - a[1]) * q / 5.0), i / 3.0, i / 6.0) } } }
                  rings + square.map { |x, y| (0..14).map { |k| see.(x, y, k / 7.0, k / 14.0) } }
                end
        g.add(name, group, note, path: Gallery.draw(lines), **asks, &f)
      end
      s = 'Turn and lean'
      make.('twist', s, 'Turns more and more towards the top', :column, a: ['Turn at the top', 90, '°']) { |x, y, z, h, a| w = h * a * D; [(x * Math.cos(w)) - (y * Math.sin(w)), (x * Math.sin(w)) + (y * Math.cos(w)), z] }
      make.('lean', s, 'The top slides sideways, the bottom stays', :column, a: ['How far', 0.6]) { |x, y, z, h, a| [x + (a * h), y, z] }
      make.('bow', s, 'The middle bends out sideways', :column, a: ['How far', 0.5]) { |x, y, z, h, a| [x + (a * Math.sin(h * Math::PI)), y, z] }
      make.('snake', s, 'Swings from side to side', :column, a: ['Swings', 1], b: ['How far', 0.3]) { |x, y, z, h, a, b| [x + (b * Math.sin(h * a * turn)), y, z] }
      make.('corkscrew', s, 'Winds round an upright line', :column, a: ['Turns', 1], b: ['How far', 0.4]) { |x, y, z, h, a, b| w = h * a * turn; [x + (b * Math.cos(w)) - b, y + (b * Math.sin(w)), z] }
      make.('swirl', s, 'Turns most in the middle, like stirred coffee', :slab, a: ['Turn in the middle', 120, '°']) { |x, y, z, _, a| w = a * D * Math.exp(-2.5 * ((x * x) + (y * y))); [(x * Math.cos(w)) - (y * Math.sin(w)), (x * Math.sin(w)) + (y * Math.cos(w)), z] }
      s = 'Wider and narrower'
      size = ->(x, y, z, k) { [x * k, y * k, z] }
      make.('taper', s, 'Narrower or wider at the top', :column, a: ['Size at the top', 0.4]) { |x, y, z, h, a| size.(x, y, z, 1 + ((a - 1) * h)) }
      make.('belly', s, 'Swells in the middle', :column, a: ['How much', 0.5]) { |x, y, z, h, a| size.(x, y, z, 1 + (a * Math.sin(h * Math::PI))) }
      make.('waist', s, 'Narrow in the middle', :column, a: ['How much', 0.5]) { |x, y, z, h, a| size.(x, y, z, 1 - (a.clamp(-10, 0.99) * Math.sin(h * Math::PI))) }
      make.('flared top', s, 'Opens like a flower', :column, a: ['How much', 1]) { |x, y, z, h, a| size.(x, y, z, 1 + (a * (h**3))) }
      make.('ribs', s, 'Wider and narrower again and again', :column, a: ['Ribs', 4], b: ['Depth', 0.15]) { |x, y, z, h, a, b| size.(x, y, z, 1 + (b * Math.sin(h * a * turn))) }
      make.('steps', s, 'Narrower floor by floor', :column, a: ['Steps', 4], b: ['Size at the top', 0.4]) { |x, y, z, h, a, b| n = [a.round, 2].max; size.(x, y, z, 1 + ((b - 1) * [(h * n).floor, n - 1].min / (n - 1.0))) }
      s = 'Up and down'
      make.('arch', s, 'The middle rises in one direction', :slab, a: ['Height', 0.5]) { |x, y, z, _, a| [x, y, z + (a * (1 - (x * x)))] }
      make.('hill', s, 'The middle rises all round', :slab, a: ['Height', 0.6]) { |x, y, z, _, a| [x, y, z + (a * Math.exp(-3 * ((x * x) + (y * y))))] }
      make.('bowl', s, 'The edges rise', :slab, a: ['Height', 0.4]) { |x, y, z, _, a| [x, y, z + (a * ((x * x) + (y * y)))] }
      make.('saddle', s, 'Two corners rise, two sink', :slab, a: ['Height', 0.5]) { |x, y, z, _, a| [x, y, z + (a * x * y)] }
      make.('waves', s, 'Waves in one direction', :slab, a: ['Waves', 2], b: ['Height', 0.2]) { |x, y, z, _, a, b| [x, y, z + (b * Math.sin(x * a * Math::PI) / 2)] }
      make.('egg box', s, 'Waves in both directions', :slab, a: ['Waves', 2], b: ['Height', 0.2]) { |x, y, z, _, a, b| [x, y, z + (b * Math.sin(x * a * Math::PI) * Math.sin(y * a * Math::PI) / 2)] }
      make.('ripples', s, 'Rings from the middle', :slab, a: ['Rings', 3], b: ['Height', 0.2]) { |x, y, z, _, a, b| r = Math.hypot(x, y); [x, y, z + (b * Math.cos(r * a * turn) / (1 + (2 * r)) / 2)] }
      s = 'Round and rough'
      make.('towards a ball', s, 'At 1 it is a ball', :column, a: ['How much', 0.6]) do |x, y, z, h, a|
        m = h.positive? && z.positive? ? z / h / 2 : 1.0 # half the height
        q = V3[x, y, z - m]
        l = q.length
        next [x, y, z] if l < 1e-9

        k = 1 + (a * ((m / l) - 1))
        [x * k, y * k, m + ((z - m) * k)]
      end
      make.('roll up', s, 'Rolls a flat shape into a tube', :slab, a: ['Angle', 270, '°']) do |x, y, z, _, a|
        w = a * D
        next [x, y, z] if w.abs < 1e-6

        r = 2 / w
        [(r - z) * Math.sin(x * w / 2), y, r - ((r - z) * Math.cos(x * w / 2))]
      end
      make.('fan', s, 'Bends the shape into part of a ring', :slab, a: ['Angle', 120, '°']) { |x, y, z, _, a| w = a * D; next [x, y, z] if w.abs < 1e-6; r = (2 / w) + 1 + y; [r * Math.sin(x * w / 2), (r * Math.cos(x * w / 2)) - (2 / w) - 1, z] }
      make.('rough', s, 'Uneven, like stone', :slab, a: ['How much', 0.2], b: ['Size of the bumps', 0.6], c: ['Seed', 1]) do |x, y, z, _, a, b, c|
        n = ->(k) { a * Noise.at(V3[(x + (k * 7)) * 1000, (y + (k * 13)) * 1000, z * 1000], scale: b.abs.clamp(0.01, 1000) * 1000, seed: c.round, octaves: 2) }
        [x + (n.(1) * 0.6), y + (n.(2) * 0.6), z + n.(3)]
      end
    end

    # The same for a shape that may already have enough points of its own: only coarse ones, with an edge over a third of their size, are divided,
    # into `count` pieces over their longest side, and never finer than `least`.
    def fine(shape, count, least = 0)
      return FrameTools.bake(shape).map { |s| fine(s, count, least) }.then { |l| l.size == 1 ? l[0] : l } if shape.is_a?(Instance)
      return shape unless shape.is_a?(Curve) || shape.is_a?(Mesh)

      lo, hi = FrameTools.bounds(FrameTools.points_of(shape))
      long = lo ? [hi.x - lo.x, hi.y - lo.y, hi.z - lo.z].max : 0
      step = [long / count, least].max
      return shape if long < 1e-9

      loops = shape.is_a?(Curve) ? [shape.closed ? shape.points + [shape.points[0]] : shape.points] : shape.faces.map { |f| [*f, f[0]].map { |k| shape.verts[k] } }
      loops.any? { |l| l.each_cons(2).any? { |a, b| a.distance(b) > [step * 1.5, long / 3].max } } ? divided(shape, step) : shape
    end

    # A shape with enough points to bend: long pieces and large faces are divided over a grid of this size.
    def divided(shape, step)
      case shape
      when Curve
        pts = shape.closed ? shape.points + [shape.points[0]] : shape.points
        out = pts.each_cons(2).flat_map { |a, b| n = (a.distance(b) / step).ceil.clamp(1, 2000); Array.new(n) { |k| a.lerp(b, k / n.to_f) } }
        out << pts[-1] unless shape.closed
        Curve.new(out, closed: shape.closed, smooth: shape.smooth)
      when Mesh
        verts, faces, holes = SurfaceMap::Slicer.cut(shape.verts.map(&:to_a), shape.faces, shape.holes, 1 / step, 1 / step)
        verts, faces, holes = SurfaceMap::Slicer.cut(verts.map { |x, y, z| [z, x, y] }, faces, holes, 1 / step, 0)
        # A flat face no longer has to be flat after bending, but one with an opening must stay whole.
        Mesh.new(verts.map { |z, x, y| V3[x, y, z] }, faces, holes: holes, soften: [shape.soften, 30].max, color: shape.color)
      else shape
      end
    end
  end

  node 'ready_formula', 'Ready-made formula', category: 'Maths', keywords: %w[formula calculate calculator pythagoras diagonal slope rafter circumference arc chord radius area volume weight stairs steps gap spacing percent inches feet convert units],
       doc: 'Choose a sum by its picture and name, and fill in what it asks for: slopes, circles, arches, areas, weights, stairs, spacing, percent and units. ' \
            'Nothing to type or remember. The names of the inputs change with the formula.' do
    input :formula, :text, default: 'diagonal of a rectangle', gallery: ReadyMade::SUMS, wire: false
    %i[a b c d].each { |k| input k, :number, required: false }
    output :result, :number
    output :words, :text, doc: 'The result in words, for Panel or Label'
    compute do |i|
      c = ReadyMade::SUMS[i[:formula]]
      v = c.body.call(*ReadyMade::SUMS.numbers(c, i))
      raise CricketError, 'These numbers give no ordinary result' unless v.finite?

      shown = v.round(v.abs < 10 ? 3 : 1)
      { result: v, words: "#{c.name[0].upcase}#{c.name[1..]}: #{shown == shown.to_i ? shown.to_i : shown} #{ReadyMade::UNITS[c.name]}".strip }
    end
  end

  node 'ready_numbers', 'Numbers in a pattern', category: 'Maths', keywords: %w[list pattern wave arch bell zigzag stairs random graph mapper series range heights sizes growth],
       doc: 'A whole list of numbers between Low and High that follows a pattern you choose by its picture: arch, waves, stairs, bell, random and more. ' \
            'Use it for heights, sizes, angles or gaps.' do
    input :pattern, :text, default: 'arch', gallery: ReadyMade::PATTERNS, wire: false
    input :count, :int, default: 20, min: 1
    input :low, :number, default: 0
    input :high, :number, default: 100
    %i[a b].each { |k| input k, :number, required: false }
    output :values, :number, access: :list
    compute do |i|
      c = ReadyMade::PATTERNS[i[:pattern]]
      nums = ReadyMade::PATTERNS.numbers(c, i)
      n = i[:count]
      Array.new(n) { |k| i[:low] + ((i[:high] - i[:low]) * c.body.call(n > 1 ? k / (n - 1.0) : 0.0, k, n, *nums)) }
    end
  end

  node 'ready_curve', 'Ready-made curve', category: 'Curves', keywords: %w[heart egg drop flower rose star infinity lemniscate cardioid butterfly spirograph lissajous parabola cycloid meander spiral clothoid spring helix parametric formula shape],
       doc: 'Choose a curve by its picture: heart, egg, drop, flower, spirograph, spirals, springs and more. It comes in the size you ask for, round the middle of the plane.' do
    input :shape, :text, default: 'heart', gallery: ReadyMade::CURVES, wire: false
    input :size, :number, default: 1000, min: 0.001, doc: 'Its largest measure in the plane'
    %i[a b c].each { |k| input k, :number, required: false }
    input :count, :int, default: 120, min: 4, max: 20_000, label: 'Points', doc: 'How finely it is drawn. More for many petals or turns'
    input :plane, :plane, default: GROUND
    output :curve, :curve
    compute do |i|
      c = ReadyMade::CURVES[i[:shape]]
      nums = ReadyMade::CURVES.numbers(c, i)
      n = i[:count]
      pts = Array.new(c.closed ? n : n + 1) { |k| V3[*c.body.call(k / n.to_f, *nums)] }
      raise CricketError, 'These numbers give no ordinary curve' unless pts.all?(&:finite?)

      low, high = Mesh.bounds_of(pts)
      k = i[:size] / [high.x - low.x, high.y - low.y].max
      raise CricketError, 'These numbers make the curve shrink to a point' unless k.finite?

      m = V3[(low.x + high.x) / 2, (low.y + high.y) / 2, low.z]
      Curve.new(pts.map { |p| q = (p - m) * k; i[:plane].point(q.x, q.y, q.z) }, closed: c.closed, smooth: true)
    end
  end

  node 'ready_surface', 'Ready-made surface', category: 'Surfaces', keywords: %w[saddle hypar vault dome roof waves ripples tent conoid catenoid hyperboloid helicoid moebius klein torus vase shell enneper parametric formula shape],
       doc: 'Choose a surface by its picture: roofs, vaults, domes, vases, ramps, twisted rings and more. It comes in the size you ask for, standing on the middle of the plane. ' \
            'Give it a thickness with Thicken, or panels with Panels.' do
    input :shape, :text, default: 'saddle', gallery: ReadyMade::SURFACES, wire: false
    input :size, :number, default: 5000, min: 0.001, doc: 'Its largest measure in the plane'
    %i[a b c].each { |k| input k, :number, required: false, doc: 'Heights and distances are compared with the shape: 1 is half its width' }
    input :nx, :int, default: 32, min: 1, max: 400, label: 'Pieces around', doc: 'How finely it is divided the one way'
    input :ny, :int, default: 24, min: 1, max: 400, label: 'Pieces along', doc: 'And the other way'
    input :plane, :plane, default: GROUND
    output :surface, :surface
    compute do |i|
      c = ReadyMade::SURFACES[i[:shape]]
      nums = ReadyMade::SURFACES.numbers(c, i)
      nx, ny = i.values_at(:nx, :ny)
      round_u = %i[u both].include?(c.closed)
      round_v = %i[v both].include?(c.closed)
      nx = [nx, 3].max if round_u
      ny = [ny, 3].max if round_v
      rows = Array.new(round_v ? ny : ny + 1) { |j| Array.new(round_u ? nx : nx + 1) { |k| V3[*c.body.call(k / nx.to_f, j / ny.to_f, *nums)] } }
      pts = rows.flatten
      raise CricketError, 'These numbers give no ordinary surface' unless pts.all?(&:finite?)

      low, high = Mesh.bounds_of(pts)
      k = i[:size] / [high.x - low.x, high.y - low.y].max
      raise CricketError, 'These numbers make the surface shrink to a point' unless k.finite?

      m = V3[(low.x + high.x) / 2, (low.y + high.y) / 2, low.z]
      Surface.new(rows.map { |r| r.map { |p| q = (p - m) * k; i[:plane].point(q.x, q.y, q.z) } }, closed_u: round_u, closed_v: round_v, smooth: c.name != 'twisted tower')
    end
  end

  node 'ready_reshape', 'Reshape', category: 'Transform', keywords: %w[deform transform twist lean bow snake swirl taper belly waist flare ribs arch hill bowl saddle waves ripples ball sphere roll fan rough noise bend morph formula],
       doc: 'Bends geometry in a way you choose by its picture: twist, lean, belly, waist, arch, waves, swirl, towards a ball, roll up and more. Everything connected is bent together. ' \
            'Flat faces are divided first, so a plain box works too.' do
    input :geometry, :geometry, access: :tree
    input :how, :text, default: 'twist', gallery: ReadyMade::SHAPERS, wire: false
    %i[a b c].each { |k| input k, :number, required: false, doc: 'Heights and distances are compared with the shape: 1 is half its width' }
    input :divide, :int, default: 16, min: 0, max: 200, doc: 'Pieces over the length of the shape, so that it can bend. 0 leaves the points as they are'
    input :plane, :plane, default: GROUND, doc: 'Its normal is the way up'
    output :geometry, :geometry
    compute do |i|
      c = ReadyMade::SHAPERS[i[:how]]
      nums = ReadyMade::SHAPERS.numbers(c, i)
      plane = i[:plane]
      pts = FrameTools.points_of([i[:geometry]].flatten.compact).map { |p| plane.local(p) }
      raise CricketError, 'There is no geometry to reshape' if pts.empty?

      low, high = Mesh.bounds_of(pts)
      half = [high.x - low.x, high.y - low.y].max / 2
      tall = high.z - low.z
      half = [tall / 2, 1.0].max if half < 1e-6
      mx = (low.x + high.x) / 2
      my = (low.y + high.y) / 2
      move = lambda do |p|
        l = plane.local(p)
        z = l.z - low.z
        q = c.body.call((l.x - mx) / half, (l.y - my) / half, z / half, tall > 1e-9 ? z / tall : 0.0, *nums)
        plane.point(mx + (q[0] * half), my + (q[1] * half), low.z + (q[2] * half))
      end
      step = i[:divide].positive? ? [2 * half, tall].max / i[:divide] : nil
      Bending.each_leaf(i[:geometry]) do |g|
        g = FrameTools.bake(g) if g.is_a?(Instance)
        out = [g].flatten.map { |s| FrameTools.deform(step ? ReadyMade.divided(s, step) : s, &move) }
        raise CricketError, 'These numbers give no ordinary shape' unless FrameTools.points_of(out).all?(&:finite?)

        out.size == 1 ? out[0] : out
      end
    end
  end
end
