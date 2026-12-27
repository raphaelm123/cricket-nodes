# frozen_string_literal: true

module Cricket
  # Where things begin and end, to line them up, space them out and bring them to size. Everything is only moved or
  # scaled, so copies of one shape stay copies of that shape.
  module Arranging
    AXES = [V3::X, V3::Y, V3::Z].freeze
    # The words for the low side, the middle and the high side along x, y and z.
    SIDES = [%w[left centre right], %w[front centre back], %w[bottom centre top]].freeze
    SIZES = [%w[width wide], %w[depth deep], %w[height high]].freeze
    FLAT = 1e-3 # mm

    module_function

    # For each object its [lowest, highest] along each direction. Copies of one shape that stand the same way are
    # measured once.
    def spans(objects, directions = AXES)
      points = {}.compare_by_identity
      known = {}
      objects.each_with_index.map do |g, i|
        next directions.map { |d| span(points_in(g, i), d) } unless g.is_a?(Instance)

        m = g.xform
        directions.map do |d|
          seen = V3.new(d.dot(m.x), d.dot(m.y), d.dot(m.z)) # the direction as the shape itself sees it
          a, b = known[[g.shape.object_id, seen]] ||= span(points[g.shape] ||= points_in(g.shape, i), seen)
          off = d.dot(m.o)
          [a + off, b + off]
        end
      end
    end

    def points_in(shape, index)
      pts = FrameTools.points_of(shape)
      raise CricketError, "Object #{index + 1} is empty. Take it out of the list first" if pts.empty?

      pts
    end

    def span(points, dir)
      dx = dir.x
      dy = dir.y
      dz = dir.z
      low = Float::INFINITY
      high = -low
      points.each do |p|
        v = (p.x * dx) + (p.y * dy) + (p.z * dz)
        low = v if v < low
        high = v if v > high
      end
      [low, high]
    end

    # The span of a whole group.
    def around(spans) = Array.new(spans[0].size) { |k| [spans.map { |s| s[k][0] }.min, spans.map { |s| s[k][1] }.max] }

    # 0 is the low side, 0.5 the middle and 1 the high side.
    def at(span, share) = share == 1 ? span[1] : span[0] + ((span[1] - span[0]) * share)

    # nil for a word that is no side, such as keep.
    def share(axis, word) = SIDES[axis].index(word)&./(2.0)

    # How far each object moves. sides: for x, y and z a word of SIDES, or keep.
    def align(objects, sides, target = [])
      own = spans(objects)
      to = around(target.empty? ? own : spans(target))
      shares = sides.each_with_index.map { |w, k| share(k, w) }
      own.map { |s| V3.new(*shares.each_with_index.map { |t, k| t ? at(to[k], t) - at(s[k], t) : 0 }) }
    end

    # Puts the objects one after the other along a unit vector. gap: nil to fill the length instead; a length of 0 keeps the
    # length they take now. Gives how far each one moves, the space between them, and the length of the whole.
    def distribute(objects, dir, gap: nil, length: 0, sorted: false, start: nil)
      own = spans(objects, [dir]).map(&:first)
      low, high = around(own.map { |s| [s] })[0]
      taken = own.sum { |a, b| b - a }
      order = own.each_index.to_a
      order = order.sort_by { |i| [own[i].sum, i] } if sorted
      gap ||= filling(taken, length.positive? ? length : high - low, objects.size, length.positive?)
      place = start ? start.dot(dir) : low
      moves = Array.new(own.size)
      order.each do |i|
        a, b = own[i]
        moves[i] = dir * (place - a)
        place += b - a + gap
      end
      [moves, gap, taken + (gap * (objects.size - 1))]
    end

    def filling(taken, length, count, given)
      if taken > length + 1e-6
        text = "The objects are #{Coerce.text(taken.round(1))} mm long together and do not fit in #{Coerce.text(length.round(1))} mm. "
        raise CricketError, text + (given ? 'Use a larger length' : 'Set a length, or use a fixed gap')
      end
      count > 1 ? [(length - taken) / (count - 1), 0.0].max : 0.0
    end

    # The scaling that gives a shape these sizes. A size of 0 leaves that direction free. sides: what stays in place.
    def fit(shape, sizes, sides, proportions)
      box = spans([shape])[0]
      wanted = sizes.each_index.select { |k| sizes[k].positive? }
      return Xform.identity if wanted.empty?

      flat, solid = wanted.partition { |k| box[k][1] - box[k][0] < FLAT }
      refuse_flat(flat[0], sizes) if flat.any? && (solid.empty? || proportions != 'fit inside')
      factors = solid.to_h { |k| [k, sizes[k] / (box[k][1] - box[k][0])] }
      all = { 'fit inside' => factors.values.min, 'fill' => factors.values.max }[proportions]
      by = Array.new(3) { |k| all || factors[k] || 1.0 }
      raise CricketError, 'This would make the shape too small to see. Use a larger size' if by.min < 1e-9

      Xform.scale(V3.new(*sides.each_with_index.map { |w, k| at(box[k], share(k, w)) }), *by)
    end

    def refuse_flat(axis, sizes)
      name, word = SIZES[axis]
      raise CricketError, "The shape has no #{name}, so it cannot be made #{Coerce.text(sizes[axis])} mm #{word}. Set #{name.capitalize} to 0, or give the shape a thickness first"
    end

    # Applies transforms to geometry of any nesting: one to many, many to one, or item by item. One shape under many
    # transforms becomes light copies. A gap stays a gap.
    def apply(shapes, transforms)
      return shapes && transforms && shapes.transform(transforms) unless shapes.is_a?(Array) || transforms.is_a?(Array)

      n = [shapes, transforms].grep(Array).map(&:size).reject { |s| s == 1 }.uniq
      raise CricketError, "The lists have different lengths: Geometry has #{shapes.size}, Transform has #{transforms.size}. Use one value, or the same number of values" if n.size > 1

      n = n.first || 1
      shape = shapes.is_a?(Array) && shapes.size == 1 ? shapes[0] : shapes
      return many_of(shape, transforms) if n > 1 && !shape.is_a?(Array) && transforms.is_a?(Array) && transforms.none?(Array)

      pick = ->(v, i) { v.is_a?(Array) ? v[v.size == 1 ? 0 : i] : v }
      Array.new(n) { |i| apply(pick.(shapes, i), pick.(transforms, i)) }
    end

    def many_of(shape, transforms)
      return Array.new(transforms.size) unless shape

      made = Shapes.spread(shape, transforms.compact)
      transforms.map { |x| x && made.shift }
    end
  end
end
