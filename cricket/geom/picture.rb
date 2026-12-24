# frozen_string_literal: true

require 'zlib'

module Cricket
  # A small picture kept inside the recipe as PNG text, and what can be read from it.
  # The canvas and SketchUp shrink the chosen file, so only plain 8-bit PNG has to be understood here.
  class Picture
    MAX_SIDE = 1200
    PREFIX = 'data:image/png;base64,'

    attr_reader :width, :height, :rgb

    # rgb: a binary string, 3 bytes for each pixel, row by row from the top left.
    def initialize(width, height, rgb)
      @width = width
      @height = height
      @rgb = rgb
    end

    def ratio = @width / @height.to_f
    def to_s = "#{@width} x #{@height} pixels"
    def inspect = to_s

    # ---- reading and writing ----------------------------------------------------------
    @kept = {}

    def self.load(text)
      @kept.delete(text)&.then { |p| return @kept[text] = p }
      p = parse(text)
      @kept.shift while @kept.size > 7
      @kept[text] = p
    end

    def self.parse(text)
      raise CricketError, 'The picture must be a PNG. Choose it with the "Choose picture" button' unless text.is_a?(String) && text.start_with?(PREFIX)

      decode(text.delete_prefix(PREFIX).unpack1('m'))
    end

    def self.decode(png)
      bad = ->(why) { raise CricketError, "This picture cannot be read: #{why}" }
      bad.('it is not a PNG') unless png.byteslice(0, 8) == "\x89PNG\r\n\x1a\n".b

      at = 8
      data = +''.b
      w = h = depth = kind = lace = nil
      palette = alpha = nil
      while at + 8 <= png.bytesize
        size, tag = png.byteslice(at, 8).unpack('Na4')
        body = png.byteslice(at + 8, size).to_s
        case tag
        when 'IHDR' then w, h, depth, kind, _, _, lace = body.unpack('NNCCCCC')
        when 'PLTE' then palette = body
        when 'tRNS' then alpha = body
        when 'IDAT' then data << body
        when 'IEND' then break
        end
        at += size + 12
      end
      bad.('it is damaged') unless w && data.bytesize.positive?
      bad.("it is larger than #{MAX_SIDE} pixels") if [w, h].max > MAX_SIDE || [w, h].min < 1
      n = { 0 => 1, 2 => 3, 3 => 1, 4 => 2, 6 => 4 }[kind]
      bad.('only plain 8-bit PNG works') unless depth == 8 && lace.zero? && n && (kind != 3 || palette)

      rows = unfilter(Zlib::Inflate.inflate(data).bytes, w, h, n) or bad.('it is damaged')
      new(w, h, colours(rows, kind, palette, alpha))
    rescue Zlib::Error
      raise CricketError, 'This picture cannot be read: it is damaged'
    end

    def self.unfilter(src, w, h, n)
      line = w * n
      return if src.size < h * (line + 1)

      out = Array.new(h * line, 0)
      h.times do |y|
        f = src[y * (line + 1)]
        s = (y * (line + 1)) + 1
        o = y * line
        x = 0
        while x < line
          a = x < n ? 0 : out[o + x - n]
          b = y.zero? ? 0 : out[o + x - line]
          add = case f
                when 0 then 0
                when 1 then a
                when 2 then b
                when 3 then (a + b) >> 1
                else
                  c = x < n || y.zero? ? 0 : out[o + x - line - n]
                  pa = (b - c).abs
                  pb = (a - c).abs
                  pc = (a + b - c - c).abs
                  if pa <= pb && pa <= pc then a
                  else pb <= pc ? b : c
                  end
                end
          out[o + x] = (src[s + x] + add) & 255
          x += 1
        end
      end
      out
    end

    # To red, green and blue; see-through parts turn white, as on paper.
    def self.colours(v, kind, palette, alpha)
      on = ->(c, a) { a == 255 ? c : (((c * a) + (255 * (255 - a))) / 255.0).round }
      case kind
      when 2 then v
      when 0 then v.flat_map { |g| [g, g, g] }
      when 4 then v.each_slice(2).flat_map { |g, a| [on.(g, a)] * 3 }
      when 6 then v.each_slice(4).flat_map { |r, g, b, a| a == 255 ? [r, g, b] : [on.(r, a), on.(g, a), on.(b, a)] }
      else
        table = palette.bytes.each_slice(3).with_index.map { |c, i| a = alpha&.getbyte(i) || 255; c.map { |x| on.(x, a) } }
        v.flat_map { |i| table[i] || [0, 0, 0] }
      end.pack('C*')
    end

    def self.encode(width, height, rgb)
      raw = +''.b
      height.times { |y| raw << "\0" << rgb.byteslice(y * width * 3, width * 3) }
      chunk = ->(tag, body) { [body.bytesize].pack('N') + tag + body + [Zlib.crc32(tag + body)].pack('N') }
      png = "\x89PNG\r\n\x1a\n".b + chunk.('IHDR'.b, [width, height, 8, 2, 0, 0, 0].pack('NNCCCCC')) + chunk.('IDAT'.b, Zlib::Deflate.deflate(raw, 9)) + chunk.('IEND'.b, ''.b)
      PREFIX + [png].pack('m0')
    end

    # Drawn by sums, so the nodes show something before a picture is chosen: hills, a low sun and water.
    def self.sample
      @sample ||= begin
        w = 180
        h = 120
        px = Array.new(w * h * 3)
        h.times do |j|
          y = j / (h - 1.0)
          w.times do |i|
            x = i / (w - 1.0)
            c = [0.97 - (0.35 * (0.62 - y).abs), 0.80 - (0.55 * (0.62 - y).abs), 0.62 + (0.25 * (0.62 - y))]
            d = Math.hypot((x - 0.66) * 1.5, y - 0.36)
            c = d < 0.13 ? [1.0, 0.97, 0.86] : c.map { |v| v + (0.16 * Math.exp(-d * 5)) }
            [[0.50, 0.10, 2.3, 0.4, [0.62, 0.50, 0.56]], [0.60, 0.09, 3.7, 2.0, [0.40, 0.33, 0.43]], [0.72, 0.05, 5.1, 4.2, [0.20, 0.17, 0.27]]].each do |base, amp, k, ph, col|
              c = col if y > base - (amp * (Math.sin((x * k) + ph) + (0.4 * Math.sin((x * k * 3.1) + ph)))) && y < 0.78
            end
            if y >= 0.78
              g = 0.5 + (0.5 * Math.sin((y * 190) + (3 * Math.sin((x * 9) + (y * 40)))))
              c = [0.24, 0.24, 0.36].map { |v| v + (0.62 * g * Math.exp(-(((x - 0.66) * 7)**2))) + (0.06 * g) }
            end
            3.times { |k| px[(((j * w) + i) * 3) + k] = (c[k].clamp(0.0, 1.0) * 255).round }
          end
        end
        new(w, h, px.pack('C*'))
      end
    end

    # ---- changing ---------------------------------------------------------------------

    # amount: how far to blur, as a share of the longest side.
    def soften(amount)
      r = (amount * [@width, @height].max).round
      return self if r < 1

      ch = Array.new(3) { |k| bytes_of(k) }
      ch.map! { |c| 2.times { c = blur(c, @width, @height, r) }; c }
      Picture.new(@width, @height, ch[0].zip(ch[1], ch[2]).flatten.map { |v| v.round.clamp(0, 255) }.pack('C*'))
    end

    # Stretches the grey levels to run from black to white, and turns them round.
    def adjust(full: false, invert: false)
      return self unless full || invert

      map = (0..255).to_a
      if full
        count = Array.new(256, 0)
        grey.each { |g| count[(g * 255).round] += 1 }
        skip = grey.size * 0.005 # a few stray pixels do not count
        lo = edge(count, skip, (0..255))
        hi = edge(count, skip, 255.downto(0))
        map.map! { |v| ((v - lo) * 255.0 / (hi - lo)).round.clamp(0, 255) } if hi - lo > 4
      end
      map.map! { |v| 255 - v } if invert
      Picture.new(@width, @height, @rgb.bytes.map { |v| map[v] }.pack('C*'))
    end

    # ---- reading values -----------------------------------------------------------------

    # Brightness of every pixel, 0 black to 1 white, as the eye sees it.
    def grey
      @grey ||= begin
        out = Array.new(@width * @height)
        i = 0
        @rgb.unpack('C*').each_slice(3) { |r, g, b| out[i] = ((0.299 * r) + (0.587 * g) + (0.114 * b)) / 255.0; i += 1 }
        out
      end
    end

    # u goes right and v goes up, both 0 to 1.
    def brightness(u, v) = mix(u, v) { |i| grey[i] }

    def colour(u, v) = Array.new(3) { |k| mix(u, v) { |i| @rgb.getbyte((i * 3) + k) } }

    # Closed outlines, as [x, y] in pixels with y up, of all that is darker than the level.
    # Outer edges run anticlockwise and holes clockwise.
    def outlines(level, light: false)
      w = @width + 2
      h = @height + 2
      f = Array.new(w * h, -0.5) # a clear border closes shapes that run off the picture
      @height.times { |j| @width.times { |i| d = level - grey[(j * @width) + i]; f[((@height - j) * w) + i + 1] = light ? -d : d } }
      f.map! { |v| v.zero? ? 1e-9 : v }
      trace(f, w, h)
    end

    # Leaves out points that lie within tol of the line through their neighbours (Douglas-Peucker on a ring).
    def self.simplify(ring, tol)
      return ring if tol <= 0 || ring.size < 5

      far = (0...ring.size).max_by { |k| ((ring[k][0] - ring[0][0])**2) + ((ring[k][1] - ring[0][1])**2) }
      keep = Array.new(ring.size + 1, false)
      keep[0] = keep[far] = keep[ring.size] = true
      stack = [[0, far], [far, ring.size]]
      while (span = stack.pop)
        a, b = span
        next if b - a < 2

        ax, ay = ring[a]
        bx, by = ring[b % ring.size]
        dx = bx - ax
        dy = by - ay
        len = Math.hypot(dx, dy)
        worst = 0.0
        at = nil
        ((a + 1)...b).each do |k|
          x, y = ring[k]
          d = len < 1e-12 ? Math.hypot(x - ax, y - ay) : ((dx * (y - ay)) - (dy * (x - ax))).abs / len
          (worst = d; at = k) if d > worst
        end
        next unless at && worst > tol

        keep[at] = true
        stack.push([a, at], [at, b])
      end
      (0...ring.size).select { |k| keep[k] }.map { |k| ring[k] }
    end

    def self.inside?(ring, point)
      x, y = point
      odd = false
      ax, ay = ring[-1]
      ring.each do |bx, by|
        odd = !odd if (ay > y) != (by > y) && x < ax + ((bx - ax) * (y - ay) / (by - ay))
        ax = bx
        ay = by
      end
      odd
    end

    private

    def bytes_of(k) = Array.new(@width * @height) { |i| @rgb.getbyte((i * 3) + k) }

    def edge(count, skip, range)
      sum = 0
      range.each { |v| return v if (sum += count[v]) > skip }
      range.first
    end

    def blur(src, w, h, r)
      side = lambda do |a, len, lines, step, jump|
        out = Array.new(a.size)
        lines.times do |l|
          o = l * jump
          sum = 0.0
          (-r..r).each { |i| sum += a[o + (i.clamp(0, len - 1) * step)] }
          len.times do |i|
            out[o + (i * step)] = sum / ((2 * r) + 1)
            sum += a[o + ([i + r + 1, len - 1].min * step)] - a[o + ([i - r, 0].max * step)]
          end
        end
        out
      end
      side.(side.(src, w, h, 1, w), h, w, w, 1)
    end

    def mix(u, v)
      x = ((u * @width) - 0.5).clamp(0.0, @width - 1.0)
      y = (((1.0 - v) * @height) - 0.5).clamp(0.0, @height - 1.0)
      i = x.to_i
      j = y.to_i
      a = x - i
      b = y - j
      i1 = i + 1 < @width ? 1 : 0
      j1 = j + 1 < @height ? @width : 0
      o = (j * @width) + i
      ((((yield(o) * (1 - a)) + (yield(o + i1) * a)) * (1 - b)) + (((yield(o + j1) * (1 - a)) + (yield(o + j1 + i1) * a)) * b))
    end

    # Marching squares. Every crossing sits on one grid line, so its number joins the pieces.
    def trace(f, w, h)
      following = {}
      (h - 1).times do |j|
        (w - 1).times do |i|
          o = (j * w) + i
          # Round the square: bottom, right, top, left. An outline runs from where the inside
          # ends to where it begins again, which keeps the inside on its left.
          corner = [f[o], f[o + 1], f[o + w + 1], f[o + w]]
          sides = [o * 2, ((o + 1) * 2) + 1, (o + w) * 2, (o * 2) + 1]
          ends = (0..3).select { |k| corner[k].positive? && !corner[(k + 1) % 4].positive? }
          next if ends.empty?

          begins = (0..3).select { |k| !corner[k].positive? && corner[(k + 1) % 4].positive? }
          joined = ends.size == 1 || corner.sum.positive?
          ends.each do |k|
            to = joined ? begins.min_by { |b| (b - k) % 4 } : begins.min_by { |b| (k - b) % 4 }
            following[sides[k]] = sides[to]
          end
        end
      end
      loops = []
      until following.empty?
        first = following.first[0]
        at = first
        ring = []
        while (to = following.delete(at))
          ring << spot(at, f, w)
          at = to
        end
        loops << ring if at == first && ring.size > 2
      end
      loops
    end

    def spot(key, f, w)
      o = key / 2
      x = (o % w) - 0.5
      y = (o / w) - 0.5
      other = key.even? ? o + 1 : o + w
      t = f[o] / (f[o] - f[other])
      key.even? ? [x + t, y] : [x, y + t]
    end
  end
end
