# frozen_string_literal: true

require_relative 'mesh'
require_relative 'solids'

module Cricket
  # Follow Me and Copy Along, as SketchUp 2027 does them. Inside SketchUp its own procedures do the work
  # (see su/native_solids.rb). This is the same without SketchUp, and for closed paths, which SketchUp refuses.
  module Along
    MOST = 10_000

    module_function

    # Corners of a path: without doubles, and without the ones in the middle of a straight line.
    def corners(points, closed)
      pts = Curve.distinct(points, closed, 0.05)
      raise CricketError, 'The path is too short' if pts.size < 2

      keep = pts.each_index.select do |i|
        next true if !closed && (i.zero? || i == pts.size - 1)

        a, b, c = pts[i - 1], pts[i], pts[(i + 1) % pts.size]
        (b - a).normalize.cross((c - b).normalize).length > 1e-6 || (b - a).dot(c - b).negative?
      end
      keep.map { |i| pts[i] }
    end

    # What lies to the right and what lies up when you look along the path. The same as for Sweep.
    def start(pts)
      t = (pts[1] - pts[0]).normalize
      right = t.cross(V3::Z)
      right = V3::X if right.length < 1e-6
      right = right.normalize
      Frame.new(pts[0], right, right.cross(t))
    end

    # profile: [outline, *holes], each a list of [x, y]: x to the right, y up. => closed mesh
    def follow(profile, path, closed: false, soften: 0)
      pts = corners(path, closed)
      raise CricketError, 'A closed path needs at least three corners' if closed && pts.size < 3

      f = start(pts)
      loops = profile.each_with_index.map do |l, k|
        l = Poly.clean_loop(l.map { |x, y| V3.new(x, y) }).map { |p| [p.x, p.y] }
        raise CricketError, 'The profile encloses no area' if l.size < 3 || Poly.area_2d(l).abs < 1e-6

        l = l.reverse if Poly.area_2d(l).positive? != k.zero?
        l.map { |x, y| f.origin + (f.x * x) + (f.y * y) }
      end
      own = lambda { ringed(loops, pts, closed, soften) }
      return own.() if closed || pts[0].distance(pts[-1]) < 0.05

      SolidCut.native&.follow(loops, pts, own) || own.()
    end

    # square: for each point the direction its section is square to. Without it corners are mitred.
    def ringed(loops, pts, closed, soften, square: nil)
      n = pts.size
      ways = (closed ? pts + [pts[0]] : pts).each_cons(2).map { |a, b| (b - a).normalize }
      flat = loops.flatten
      flat = moved(flat, pts[0], ways[0], bisector(ways[-1], ways[0])) if closed
      rings = [flat]
      (1...n).each do |i|
        plane = square ? square[i] : i == n - 1 && !closed ? ways[-1] : bisector(ways[i - 1], ways[i])
        rings << moved(rings[-1], pts[i], ways[i - 1], plane)
      end
      size = flat.size
      faces = []
      first = 0
      starts = loops.map { |l| (first += l.size) - l.size }
      (closed ? n : n - 1).times do |k|
        a, b = k * size, ((k + 1) % n) * size
        loops.each_with_index { |l, q| l.size.times { |i| j = (i + 1) % l.size; o = starts[q]; faces << [a + o + i, a + o + j, b + o + j, b + o + i] } }
      end
      holes = {}
      unless closed
        rows = loops.each_with_index.map { |l, q| (0...l.size).map { |i| starts[q] + i } }
        [rows.map(&:reverse), rows.map { |r| r.map { |i| i + ((n - 1) * size) } }].each do |r|
          holes[faces.size] = r[1..] if r.size > 1
          faces << r[0]
        end
      end
      Mesh.new(rings.flatten, faces, holes: holes, soften: soften).outward
    end

    def bisector(a, b)
      m = a + b
      raise CricketError, 'The path turns back on itself. Round that corner first' if m.length < 0.05

      m.normalize
    end

    # Slides points along a direction until they lie in the plane through c.
    def moved(points, c, way, plane)
      d = way.dot(plane)
      points.map { |p| p + (way * ((c - p).dot(plane) / d)) }
    end

    # ---- copies -------------------------------------------------------------------

    # Turned with the path. road: also up and down. x points along the path, z up.
    def turned(at, way, orientation)
      return Xform.translate(at) if orientation == 'keep'

      flat = V3.new(way.x, way.y, 0)
      return Xform.translate(at) if flat.length < 1e-6 && orientation == 'turn'

      left = flat.length < 1e-6 ? V3::Y : V3::Z.cross(flat).normalize
      x = orientation == 'turn' ? flat.normalize : way.normalize
      Frame.new(at, x, left).to_xform
    end

    # The path without a piece at each end.
    def trimmed(pts, from, to)
      return pts if from.zero? && to.zero?

      room = pts.each_cons(2).sum { |a, b| a.distance(b) }
      raise CricketError, 'The margins leave nothing of the path' if from + to > room - 0.1

      cut = lambda do |list, d|
        list = list.dup
        while d > (l = list[0].distance(list[1])) - 1e-9
          d -= l
          list.shift
        end
        [list[0] + ((list[1] - list[0]).normalize * d), *list[1..]]
      end
      list = from.zero? ? pts : cut.(pts, from)
      to.zero? ? list : cut.(list.reverse, to).reverse
    end

    # Transforms for things drawn at the origin with their x along the path. size: how long the thing is.
    def places(path, closed:, by:, count: 5, distance: 100.0, size: 0.0, exact: false, each: 'whole path', orientation: 'road', from: 0.0, to: 0.0)
      pts = Curve.distinct(path, closed, 0.05)
      raise CricketError, 'The path is too short' if pts.size < 2

      closed = false if closed && (from.positive? || to.positive?) && (pts += [pts[0]])
      pts = trimmed(pts, from.to_f, to.to_f) unless closed
      return ends(pts, closed, orientation) if each == 'corners'

      lines = each == 'every side' ? (closed ? pts + [pts[0]] : pts).each_cons(2).to_a : [closed ? pts + [pts[0]] : pts]
      lines.flat_map do |l|
        room = l.each_cons(2).sum { |a, b| a.distance(b) }
        round = closed && each != 'every side'
        step, n = pitch(room, by, count, distance.to_f, size.to_f, exact, round)
        raise CricketError, "This makes #{n} copies. Keep to #{MOST}" if n > MOST

        first = turned(l[0], l[1] - l[0], orientation)
        next [first] if n == 1

        (round || l[0].distance(l[-1]) < 0.05 ? nil : SolidCut.native&.along(l, first, step, n, orientation)) || steps(l, step, n, orientation)
      end
    end

    # => [distance between copies, how many]
    def pitch(room, by, count, distance, size, exact, round)
      if by == 'number'
        return [room / (round ? count : [count - 1, 1].max).to_f, count]
      end

      d = by == 'gap' ? size + distance : distance
      raise CricketError, 'The distance must be more than 0' if d < 1e-3

      used = by == 'gap' && !round ? room - size : room
      return [d, 1] if used < d - 1e-6 && !round

      n = ((used / d) + 1e-9).floor
      n = 1 if n < 1
      [exact ? d : used / n, round ? n : n + 1]
    end

    def steps(pts, step, n, orientation)
      i = 0
      gone = 0.0
      Array.new(n) do |k|
        s = k * step
        while i < pts.size - 2 && s > gone + pts[i].distance(pts[i + 1]) - 1e-6
          gone += pts[i].distance(pts[i + 1])
          i += 1
        end
        way = pts[i + 1] - pts[i]
        turned(pts[i] + (way.normalize * [s - gone, way.length].min), way, orientation)
      end
    end

    def ends(pts, closed, orientation)
      pts.each_index.map { |i| turned(pts[i], i < pts.size - 1 ? pts[i + 1] - pts[i] : (closed ? pts[0] - pts[i] : pts[i] - pts[i - 1]), orientation) }
    end
  end
end
