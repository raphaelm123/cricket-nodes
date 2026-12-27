# frozen_string_literal: true

require_relative 'font_file'
require_relative 'fabrication'
require_relative 'sun'

module Cricket
  # Solid lettering, from a font on this computer or from the letters that Label as lines draws, made thick.
  module Letters
    MOST = 5000
    BUILT_IN = 'built-in'
    KEPT = 3000 # shapes in memory
    STROKE = 0.42 # half as wide as a line of a built-in letter, whose capitals are 6 high
    BUILT_IN_HIGH = 6 + (2 * STROKE)
    SMALL = 0.03 # SketchUp cannot hold shorter edges

    # loops: [[outline, [holes]], ...] and wide, for capitals that are 1 high.
    Shape = Struct.new(:loops, :wide)
    # spots: [letter, x, y], x and y in mm on the plane.
    Text = Struct.new(:spots, :wide, :missing)

    module_function

    # [the font or nil for the built-in letters, what to tell the person or nil]
    def font(name, style)
      return [nil, nil] if name.strip.empty? || name.strip.casecmp?(BUILT_IN)

      shown = name.gsub(/[[:cntrl:]]/, '').strip[0, 60]
      shown = 'with this name' if shown.match?(%r{[/\\]}) # a path is nobody's business
      found, fits = FontFile::Installed.find(name, style)
      return [nil, "The font #{shown} is not on this computer, so the built-in letters are used"] unless found

      [found, fits ? nil : "The font #{found.name} has no #{style} style on this computer"]
    rescue FontFile::Damaged
      raise CricketError, "The file of the font #{shown} is damaged or not a real font. Install it again, or choose another font"
    rescue FontFile::Other
      [nil, "The font #{shown} is of a kind Cricket cannot read (it reads TrueType), so the built-in letters are used"]
    end

    def lay_out(text, font, height, align, level, letter_gap, line_gap)
      missing = []
      rows = text.gsub('\n', "\n").split(/\r?\n/, -1).map { |l| l.gsub("\t", '    ').gsub(/[[:cntrl:]]/, '').chars }
      step = height * 1.6 * line_gap
      spots = []
      wide = 0.0
      rows.each_with_index do |chars, r|
        x = 0.0
        ends = 0.0
        row = chars.each_with_index.map do |c, i|
          s, own = shape(font, c)
          missing << c unless own
          x += font.pair(chars[i - 1], c) / font.capital.to_f * height if font && i.positive?
          at = x
          ends = x + (s.wide * height)
          x = ends + letter_gap
          [c, at]
        end
        wide = [wide, ends].max
        shift = { 'left' => 0.0, 'centred' => -ends / 2, 'right' => -ends }.fetch(align)
        row.each { |c, at| spots << [c, at + shift, -r * step] }
      end
      all = height + (step * (rows.size - 1))
      up = { 'baseline' => 0.0, 'middle' => (all / 2) - height, 'top' => -height, 'bottom' => all - height }.fetch(level)
      Text.new(spots.map { |c, u, v| [c, u, v + up] }, wide, missing.uniq)
    end

    # [the letter, does the font have it?]
    def shape(font, char, detail = 4)
      made = kept(font, char, detail) do
        g = font&.glyph(char)
        if g
          high = font.capital.to_f
          [Shape.new(sort(g.contours.map { |c| flatten(c, detail) }, 1 / high), g.wide / high), true]
        else
          plain = char.tr(*Fabrication::Strokes::PLAIN)
          [built_in(plain, detail), Fabrication::Strokes::GLYPHS.key?(plain) && font.nil?]
        end
      end
      made
    rescue FontFile::Damaged
      raise CricketError, "The font #{font.name} is damaged at the letter #{char}. Install it again, or choose another font"
    end

    # Equal letters of equal size are one and the same shape, so that they become copies of one component.
    def solid(font, char, detail, height, thickness)
      kept(font, char, detail, height.to_f, thickness.to_f) do
        up = V3[0, 0, thickness]
        meshes = scaled(font, char, detail, height).map do |outer, holes|
          Solids.prism(*[outer, *holes].map { |l| l.map { |x, y| V3[x, y, 0] } }.then { |o, *h| [o, h] }, up, soften: 30)
        end
        meshes.empty? ? [] : [Mesh.join(meshes)]
      end
    end

    def scaled(font, char, detail, height)
      shape(font, char, detail)[0].loops.filter_map do |outer, holes|
        o, *hs = [outer, *holes].map { |l| Poly.clean_2d(l.map { |x, y| [x * height, y * height] }, SMALL) }
        [o, hs.select { |h| real?(h) }] if real?(o)
      end
    end

    def real?(loop_) = loop_.size > 2 && Poly.area_2d(loop_).abs > 1e-3

    def kept(*key)
      @kept ||= {}
      return @kept[key] if @kept.key?(key)

      @kept.shift if @kept.size >= KEPT
      @kept[key] = yield
    end

    # Points with straight and round pieces => corners. Two points beside the curve have one on it halfway.
    def flatten(contour, detail)
      n = contour.size
      full = contour.each_index.flat_map do |i|
        a = contour[i]
        b = contour[(i + 1) % n]
        a[2] || b[2] ? [a] : [a, [(a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0, true]]
      end
      first = full.index { |p| p[2] } or return []
      full = full.rotate(first)
      out = []
      full.each_with_index do |p, i|
        next out << p[0, 2] if p[2]

        a = full[i - 1]
        b = full[(i + 1) % full.size]
        1.upto(detail - 1) do |k|
          t = k / detail.to_f
          s = 1 - t
          out << [(a[0] * s * s) + (p[0] * 2 * s * t) + (b[0] * t * t), (a[1] * s * s) + (p[1] * 2 * s * t) + (b[1] * t * t)]
        end
      end
      out
    end

    # Outlines as the font has them, which may overlap => outlines with their holes.
    def sort(loops, scale)
      loops = loops.select { |l| l.size > 2 }.map { |l| l.map { |x, y| [x.to_f, y.to_f] } } # whole numbers would be divided as such
      return [] if loops.empty?

      Sun.split_holes(Sun.join(loops)).map { |o, hs| [o, *hs].map { |l| l.map { |x, y| [x * scale, y * scale] } }.then { |a, *b| [a, b] } }
    rescue CricketError # crosses itself far too often for a letter
      raise FontFile::Damaged
    end

    # ---- letters of our own --------------------------------------------------------------------------------

    def built_in(char, detail)
      wide, strokes = Fabrication::Strokes.glyph(char)
      sources = strokes.flat_map { |points, closed, _| thick(points, closed, STROKE, detail) }
      k = 1 / BUILT_IN_HIGH
      move = ->(l) { l.map { |x, y| [(x + STROKE) * k, (y + STROKE) * k] } }
      found = sources.empty? ? [] : Fabrication::Arrangement.new(sources.map { |l| Fabrication::Arrangement::Source.new(l, 0, false, false) }).run('union')
      Shape.new(found.map { |o, hs| [move.(o[0]), hs.map { |h| move.(h[0]) }] }, (wide + (2 * STROKE) + (char == ' ' ? 0 : 1.0)) * k)
    end

    # A line as a band with round ends and corners, in pieces: strips that meet halfway where the line bends a little, and
    # discs at its ends and sharp corners. A disc is turned along with its strip, so that their sides run on into each other.
    def thick(points, closed, half, detail)
      n = [detail * 4, 8].max
      sides = points.each_cons(2).to_a
      sides << [points[-1], points[0]] if closed
      sides.reject! { |a, b| Math.hypot(b[0] - a[0], b[1] - a[1]) < 1e-9 }
      ways = sides.map { |a, b| Math.atan2(b[1] - a[1], b[0] - a[0]) }
      # What to go sideways between side i and the next one, or nil for a sharp corner or an end.
      joint = lambda do |i|
        next if i == sides.size - 1 && !closed

        turn = ((ways[(i + 1) % sides.size] - ways[i] + Math::PI) % (2 * Math::PI)) - Math::PI
        next if turn.abs > 0.7

        a = ways[i] + (turn / 2)
        k = half / Math.cos(turn / 2)
        [-Math.sin(a) * k, Math.cos(a) * k]
      end
      joints = sides.each_index.map(&joint)
      sides.each_with_index.flat_map do |(a, b), i|
        square = [-Math.sin(ways[i]) * half, Math.cos(ways[i]) * half]
        before = i.zero? && !closed ? nil : joints[i - 1]
        after = joints[i]
        u = before || square
        v = after || square
        strip = [[a[0] - u[0], a[1] - u[1]], [b[0] - v[0], b[1] - v[1]], [b[0] + v[0], b[1] + v[1]], [a[0] + u[0], a[1] + u[1]]]
        discs = [before ? nil : a, after ? nil : b].compact.map do |x, y|
          Array.new(n) { |k| w = ways[i] + (2 * Math::PI * k / n); [x + (half * Math.cos(w)), y + (half * Math.sin(w))] }
        end
        [strip, *discs]
      end
    end
  end
end
