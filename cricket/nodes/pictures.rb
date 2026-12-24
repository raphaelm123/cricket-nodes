# frozen_string_literal: true

# Patterns from a picture: read its light and colours at points, or turn it into a relief or outlines.
module Cricket
  # Shared by the picture nodes.
  module Pictures
    FACINGS = { 'top' => %i[x y], 'front' => %i[x z], 'side' => %i[y z] }.freeze

    module_function

    def get(v)
      return v if v.is_a?(Picture)

      raise CricketError, 'Connect a Picture node here'
    end

    def deep(v, &block) = v.is_a?(Array) ? v.map { |x| deep(x, &block) } : (v.nil? ? nil : yield(v))

    # Which two directions the picture lies along; "auto" leaves out the one in which the points spread least.
    def facing(points, wanted)
      return FACINGS[wanted] if FACINGS[wanted]

      thin = %i[z y x].min_by { |k| a = points.map(&k).minmax; (a[1] - a[0]).round(3) }
      { z: FACINGS['top'], y: FACINGS['front'], x: FACINGS['side'] }[thin]
    end

    # Lays the picture over the points. => a lambda from a point to u, v
    def over(points, picture, fit, wanted)
      a, b = facing(points, wanted)
      x0, x1 = points.map(&a).minmax
      y0, y1 = points.map(&b).minmax
      w = x1 - x0
      h = y1 - y0
      raise CricketError, 'The points all lie in one spot, so there is no room for a picture' if w < 1e-9 && h < 1e-9

      case fit
      when 'fill' then w = [w, h * picture.ratio].max
      when 'whole' then w = (h.positive? && w.positive? ? [w, h * picture.ratio] : [w, h * picture.ratio].max(1)).min
      end
      h = w / picture.ratio unless fit == 'stretch'
      cx = (x0 + x1) / 2
      cy = (y0 + y1) / 2
      ->(p) { [w < 1e-9 ? 0.5 : ((p.public_send(a) - cx) / w) + 0.5, h < 1e-9 ? 0.5 : ((p.public_send(b) - cy) / h) + 0.5] }
    end

    # At most n different colours that suit the whole lot (median cut), so SketchUp does not get thousands of materials.
    def few(colours, n)
      return colours if n < 1 || colours.uniq.size <= n

      boxes = [colours.uniq]
      spread = ->(box) { (0..2).map { |k| a = box.map { |c| c[k] }.minmax; a[1] - a[0] } }
      while boxes.size < n
        widest = boxes.max_by { |b| b.size < 2 ? -1 : spread.(b).max * Math.sqrt(b.size) }
        break if widest.size < 2

        k = spread.(widest).each_with_index.max[1]
        sorted = widest.sort_by { |c| c[k] }
        boxes.delete_at(boxes.index(widest))
        boxes.push(sorted[0...(sorted.size / 2)], sorted[(sorted.size / 2)..])
      end
      count = colours.tally
      to = {}
      boxes.each do |box|
        all = box.sum { |c| count[c] }.to_f
        mean = Array.new(3) { |k| box.sum { |c| c[k] * count[c] } / all }
        box.each { |c| to[c] = mean }
      end
      colours.map { |c| to[c] }
    end

    def hex(c) = format('#%02x%02x%02x', *c.map { |v| v.round.clamp(0, 255) })
  end

  node 'picture', 'Picture', category: 'Patterns', keywords: %w[image photo bitmap jpg png sampler file logo],
       doc: 'A photo, drawing or logo from your computer. Press "Choose picture", or drop a file on the canvas. A small copy is kept in the recipe, ' \
            'so the file itself is not needed later. Read it with Picture at points, Picture relief or Trace picture.' do
    input :image, :text, required: false, wire: false, label: 'Picture', doc: 'A small copy, kept in this recipe'
    input :full, :bool, default: true, label: 'Full contrast', doc: 'Stretches the picture so it runs from black to white'
    input :invert, :bool, default: false, doc: 'Turns dark into light'
    input :soften, :number, default: 0, min: 0, max: 20, doc: 'Blur, in percent of the size. A little gives calmer patterns'
    output :picture, :any
    output :ratio, :number, doc: 'Width divided by height'
    compute do |i, ctx|
      none = i[:image].to_s.empty? || i[:image].start_with?('(') # Claude gets "(kept ...)" in place of a picture
      ctx.warn('No picture is chosen yet, so a test picture is used') if none
      p = none ? Picture.sample : Picture.load(i[:image])
      p = p.soften(i[:soften] / 100.0).adjust(full: i[:full], invert: i[:invert])
      { picture: p, ratio: p.ratio }
    end
  end

  node 'picture_at', 'Picture at points', category: 'Patterns', keywords: %w[image sampler sample brightness colour halftone photo read],
       doc: 'How light the picture is at every point, and its colour there. Use the darkness to size holes, dots or bricks. ' \
            'The picture is laid over all points together; on a curved wall, connect u and v instead.' do
    input :picture, :any
    input :points, :point, access: :tree, default: [], doc: 'For example the centres of a grid'
    input :fit, :text, default: 'fill', options: %w[fill whole stretch], doc: 'Fill crops the picture, whole shows all of it, stretch bends it to fit'
    input :facing, :text, default: 'auto', options: %w[auto top front side], doc: 'The side you look at it from'
    input :u, :number, access: :tree, default: [], doc: 'Instead of points: 0 left to 1 right'
    input :v, :number, access: :tree, default: [], doc: 'Instead of points: 0 bottom to 1 top'
    input :colours, :int, default: 12, min: 0, max: 200, doc: 'At most this many different colours. 0 for no limit'
    output :darkness, :number, access: :tree, doc: '0 where the picture is white, 1 where it is black'
    output :brightness, :number, access: :tree, doc: '1 where the picture is white, 0 where it is black'
    output :colour, :color, access: :tree
    output :inside, :bool, access: :tree, doc: 'Whether the picture reaches this point'
    compute do |i|
      p = Pictures.get(i[:picture])
      flat = [i[:u]].flatten.compact
      if flat.any?
        v = [i[:v]].flatten.compact
        raise CricketError, "u has #{flat.size} values and v has #{v.size}. They need the same number" unless v.size == flat.size

        shape = i[:u]
        spots = flat.zip(v)
      else
        shape = i[:points]
        pts = [shape].flatten.compact
        raise CricketError, 'Connect points, or u and v' if pts.empty?

        spots = pts.map(&Pictures.over(pts, p, i[:fit], i[:facing]))
      end
      inside = spots.map { |u, w| u.between?(-1e-6, 1.000001) && w.between?(-1e-6, 1.000001) }
      light = spots.each_with_index.map { |(u, w), k| inside[k] ? p.brightness(u, w) : 1.0 }
      cols = Pictures.few(spots.each_with_index.map { |(u, w), k| inside[k] ? p.colour(u, w).map(&:round) : [255, 255, 255] }, i[:colours]).map { |c| Pictures.hex(c) }
      put = ->(list) { n = -1; Pictures.deep(shape) { list[n += 1] } }
      { brightness: put.(light), darkness: put.(light.map { |b| 1.0 - b }), colour: put.(cols), inside: put.(inside) }
    end
  end

  node 'picture_relief', 'Picture relief', category: 'Patterns', keywords: %w[image heightfield lithophane height map terrain carve emboss cnc],
       doc: 'A solid panel whose front rises with the picture, for carving, 3D printing or ground from a height map. It lies flat with the picture on top.' do
    input :picture, :any
    input :width, :number, default: 600, min: 0.001
    input :height, :number, default: 20, label: 'Relief', doc: 'From the lowest to the highest spot'
    input :base, :number, default: 5, min: 0.001, doc: 'Thickness of the panel below the lowest spot'
    input :high, :text, default: 'light', options: %w[light dark], doc: 'Which parts stand out'
    input :detail, :int, default: 120, min: 2, max: 400, doc: 'Steps across the width. More gives a finer surface, but takes longer'
    output :mesh, :mesh
    output :size, :vector, doc: 'Width, depth and total height'
    compute do |i|
      p = Pictures.get(i[:picture])
      nx = i[:detail]
      ny = [(nx / p.ratio).round, 1].max
      raise CricketError, "That makes #{2 * nx * ny} triangles. Lower the detail" if nx * ny > 120_000

      w = i[:width].to_f
      d = w / p.ratio
      n = nx + 1
      top = Array.new(n * (ny + 1)) do |k|
        u = (k % n) / nx.to_f
        v = (k / n) / ny.to_f
        b = p.brightness(u, v)
        b = 1 - b if i[:high] == 'dark'
        V3.new(u * w, v * d, i[:base] + (i[:height].abs * b))
      end
      rim = (0...nx).to_a + (0...ny).map { |j| (j * n) + nx } + nx.downto(1).map { |k| (ny * n) + k } + ny.downto(1).map { |j| j * n }
      pts = top + rim.map { |k| V3.new(top[k].x, top[k].y, 0.0) }
      faces = []
      ny.times do |j|
        nx.times do |k|
          a = (j * n) + k
          # The shorter fold follows the shape better.
          if (top[a].z - top[a + n + 1].z).abs <= (top[a + 1].z - top[a + n].z).abs then faces.push([a, a + 1, a + n + 1], [a, a + n + 1, a + n])
          else faces.push([a, a + 1, a + n], [a + 1, a + n + 1, a + n])
          end
        end
      end
      low = top.size
      m = rim.size
      m.times { |k| faces << [rim[k], low + k, low + ((k + 1) % m), rim[(k + 1) % m]] }
      faces << (0...m).map { |k| low + m - 1 - k }
      { mesh: Mesh.new(pts, faces, soften: 40), size: V3.new(w, d, i[:base] + i[:height].abs) }
    end
  end

  node 'trace_picture', 'Trace picture', category: 'Patterns', keywords: %w[image vectorise vectorize outline silhouette logo contour threshold cut],
       doc: 'Closed outlines round the dark parts of a picture, such as a logo or a silhouette, and a flat plate of the same shape. It lies on the ground.' do
    input :picture, :any
    input :width, :number, default: 1000, min: 0.001, doc: 'Width of the whole picture'
    input :level, :number, default: 0.5, min: 0.01, max: 0.99, doc: 'How dark counts as dark. Higher takes in lighter parts too'
    input :parts, :text, default: 'dark', options: %w[dark light], doc: 'Which parts to follow'
    input :smallest, :number, default: 0.05, min: 0, max: 50, doc: 'Leaves out specks smaller than this, in percent of the picture'
    input :accuracy, :number, default: 0.3, min: 0, max: 10, doc: 'How far an outline may stray, in pixels. More gives fewer points'
    input :thickness, :number, default: 10, min: 0.001
    output :outlines, :curve, access: :list, doc: 'Outer edges'
    output :holes, :curve, access: :list
    output :plates, :mesh, access: :list, doc: 'One solid for each outer edge, with its holes cut out'
    compute do |i, ctx|
      p = Pictures.get(i[:picture])
      s = i[:width] / p.width.to_f
      least = i[:smallest] / 100.0 * p.width * p.height
      loops = p.outlines(i[:level], light: i[:parts] == 'light').map { |r| Picture.simplify(r, i[:accuracy]) }.select { |r| r.size > 2 && Poly.area_2d(r).abs > [least, 0.01].max }
      raise CricketError, "Nothing in the picture is #{i[:parts]} enough at this level" if loops.empty?
      raise CricketError, "This gives #{loops.size} outlines. Soften the picture, or raise Smallest" if loops.size > 3000

      outer, inner = loops.partition { |r| Poly.area_2d(r).positive? }
      own = Hash.new { |h, k| h[k] = [] }
      inner.each do |r|
        k = (0...outer.size).select { |o| Picture.inside?(outer[o], r[0]) }.min_by { |o| Poly.area_2d(outer[o]) }
        own[k] << r if k
      end
      curve = ->(r) { Curve.new(r.map { |x, y| V3.new(x * s, y * s, 0.0) }, closed: true) }
      lost = 0
      plates = outer.each_with_index.map do |r, k|
        m, dropped = Solids.plate(curve.(r).points, own[k].map { |h| curve.(h).points }, i[:thickness], normal: V3::Z, place: 0.0, soften: 30)
        lost += dropped
        m
      end
      ctx.warn("#{lost} small holes were left out of the plates") if lost.positive?
      { outlines: outer.map(&curve), holes: inner.map(&curve), plates: plates }
    end
  end
end
