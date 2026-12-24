# frozen_string_literal: true

module Cricket
  # Points a dimension can hold on to: corners, middles of edges and centres of holes. A picked point is kept as a
  # description (which piece, and how far from each side of it), so it is found again when a slider changed the shape.
  module Snapping
    KINDS = { 'corner' => 'corner', 'middle' => 'middle of an edge', 'centre' => 'centre of a circle' }.freeze
    SHARP = Math.cos(20 * Math::PI / 180)
    MOST = 60_000 # faces in one piece
    LOST = 0.12   # of the size of the piece: further off means it is another point

    Feature = Struct.new(:kind, :at)

    module_function

    # Every solid with the place it stands: [[shape, xform or nil], ...]
    def pieces(geometry)
      list = []
      walk = lambda do |g, xf|
        case g
        when Array then g.each { |q| walk.(q, xf) }
        when Instance then g.shape.each { |q| walk.(q, xf ? xf * g.xform : g.xform) }
        when Mesh, Surface then list << [g, xf]
        end
      end
      walk.(geometry, nil)
      list
    end

    def solid((shape, xform))
      m = shape.is_a?(Surface) ? shape.to_mesh : shape
      xform ? m.transform(xform) : m
    end

    # The same shape is looked at once, however many copies of it there are.
    def features(piece)
      shape, xform = piece
      list = (@known ||= {}.compare_by_identity)[shape] ||= find(shape.is_a?(Surface) ? shape.to_mesh : shape)
      @known.shift if @known.size > 200
      xform ? list.map { |f| Feature.new(f.kind, xform.point(f.at)) } : list
    end

    def find(mesh)
      return [] if mesh.faces.size > MOST

      at = Hash.new { |h, k| h[k] = [] }
      sharp(mesh).each { |a, b| at[a] << b; at[b] << a }
      v = mesh.verts
      turn = ->(k) { at[k].size != 2 || (v[k] - v[at[k][0]]).normalize.dot((v[at[k][1]] - v[k]).normalize) < SHARP }
      out = []
      round = {}
      seen = {}
      at.each_key do |s|
        next if seen[s] || at[s].size != 2

        ring = follow(at, s)
        ring&.each { |k| seen[k] = true }
        c = ring && circle(ring.map { |k| v[k] }) or next
        ring.each { |k| round[k] = true }
        out << Feature.new('centre', c)
      end
      corners = at.keys.reject { |k| round[k] }.select(&turn)
      out.concat(corners.map { |k| Feature.new('corner', v[k]) })
      ends = corners.to_h { |k| [k, true] }
      corners.each do |k|
        at[k].each do |n|
          last = k
          way = (v[n] - v[k]).normalize
          straight = true
          until ends[n] || n == k
            nxt = at[n].find { |q| q != last } or break
            last = n
            n = nxt
            straight &&= (v[n] - v[last]).normalize.dot(way) > 0.9999
          end
          out << Feature.new('middle', (v[k] + v[n]) * 0.5) if straight && ends[n] && k < n
        end
      end
      out
    end

    # Edges where the surface turns, and open edges.
    def sharp(mesh)
      faces = Hash.new { |h, k| h[k] = [] }
      normals = mesh.faces.each_index.map { |f| mesh.face_normal(f) }
      mesh.faces.each_index { |f| mesh.loops(f).each { |l| l.each_index { |i| faces[[l[i - 1], l[i]].minmax] << f } } }
      faces.filter_map { |e, f| e if f.size != 2 || normals[f[0]].dot(normals[f[1]]) < SHARP }
    end

    # A closed ring in which every corner has two neighbours, or nil.
    def follow(at, start)
      ring = [start]
      last = start
      k = at[start][0]
      until k == start
        return nil if at[k].size != 2 || ring.size > 2000

        ring << k
        nxt = at[k][0] == last ? at[k][1] : at[k][0]
        last = k
        k = nxt
      end
      ring
    end

    def circle(pts)
      return if pts.size < 8

      c = pts.sum(V3::O) * (1.0 / pts.size)
      r = pts.map { |p| (p - c).length }
      sides = pts.each_index.map { |i| (pts[i] - pts[i - 1]).length }
      c if r.max - r.min < r.max * 0.01 && sides.max < sides.min * 1.05
    end

    # ---- picks ------------------------------------------------------------------

    def box(piece)
      shape, xform = piece
      low, high = (@boxes ||= {}.compare_by_identity)[shape] ||= bounds((shape.is_a?(Surface) ? shape.to_mesh : shape).verts)
      @boxes.shift if @boxes.size > 200
      return [low, high] unless xform

      bounds([low.x, high.x].product([low.y, high.y], [low.z, high.z]).map { |p| xform.point(V3.new(*p)) })
    end

    def bounds(pts) = %i[min max].map { |m| V3.new(*%i[x y z].map { |k| pts.map(&k).public_send(m) }) }

    # What the recipe keeps of a clicked point.
    def describe(pieces, index, feature)
      low, high = box(pieces[index])
      { 'piece' => index, 'kind' => feature.kind, 'low' => (feature.at - low).to_a.map { |v| v.round(4) }, 'high' => (high - feature.at).to_a.map { |v| v.round(4) }, 'at' => feature.at.to_a.map { |v| v.round(4) } }
    end

    # Where that point is now: [point, true when it is surely the same one].
    # A hole may keep its distance to one side or its share of the whole, so the best match of these counts.
    def locate(pick, pieces)
      piece = pieces[pick['piece'].to_i]
      return [V3.new(*pick['at']), false] unless piece

      low, high = box(piece)
      size = (high - low).to_a
      list = features(piece).select { |f| f.kind == pick['kind'] }
      return [V3.new(*pick['at']), false] if list.empty?

      unit = [size.max, 1e-9].max
      best = list.min_by { |f| apart(pick, f.at, low, high, size).then { |near, share| near + (share * 1e-3) } }
      [best.at, apart(pick, best.at, low, high, size)[0] <= unit * LOST]
    end

    # How far a point is from what the pick says: with its best reading for each direction, and as a share of the whole.
    def apart(pick, at, low, high, size)
      a = (at - low).to_a
      b = (high - at).to_a
      near = share = 0.0
      3.times do |k|
        was = pick['low'][k] + pick['high'][k]
        s = was.abs < 1e-9 ? 0.0 : (a[k] - (pick['low'][k] / was * size[k])).abs
        share += s
        near += [s, (a[k] - pick['low'][k]).abs, (b[k] - pick['high'][k]).abs].min
      end
      [near, share]
    end
  end

  # A size between two points of the model. along: the direction it is measured in, or nil for the straight distance.
  # kind: nil, :angle (between a and b, seen from corner) or :spot (the place of a on the part it lies on; b is the same point).
  Dimension = Struct.new(:a, :b, :along, :away, :text, :view, :corner, :kind, keyword_init: true) do
    def length
      return 0.0 if kind == :spot
      return along ? (b - a).dot(along).abs : (b - a).length unless kind == :angle

      Math.acos((a - corner).normalize.dot((b - corner).normalize).clamp(-1, 1)) * 180 / Math::PI
    end

    def ends = [a, corner, b].compact
    def moved(x) = dup.tap { |d| d.a = x.point(a); d.b = x.point(b); d.corner = corner && x.point(corner); d.along = along && x.vector(along) }
    def number = "#{Drawings.number(length)}#{'°' if kind == :angle}"
    def label = text.to_s.empty? ? number : text.to_s.gsub('<>', number)
  end
end
