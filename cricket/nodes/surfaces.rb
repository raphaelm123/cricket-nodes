# frozen_string_literal: true

module Cricket
  # ---- making surfaces -------------------------------------------------------

  node 'surface_from_points', 'Surface through points', category: 'Surfaces', keywords: %w[grid nurbs interpolate rows],
       doc: 'A smooth surface through a grid of points: a list of rows, each with the same number of points. ' \
            'u runs along a row, v from row to row.' do
    input :points, :point, access: :grid, doc: 'Rows of points'
    input :smooth, :bool, default: true, doc: 'Off gives straight facets between the points'
    input :closed_u, :bool, default: false, doc: 'Join the end of every row to its start'
    input :closed_v, :bool, default: false, doc: 'Join the last row to the first'
    output :surface, :surface
    compute { |i| Surface.from_rows(i[:points], closed_u: i[:closed_u], closed_v: i[:closed_v], smooth: i[:smooth]) }
  end

  node 'loft_surface', 'Loft surface', category: 'Surfaces', keywords: %w[loft skin sections ruled],
       doc: 'A surface through a list of curves, in order. The curves may have different shapes and point counts. ' \
            'u runs along the curves, v from the first curve to the last. For a solid, use Loft.' do
    input :curves, :curve, access: :list
    input :style, :text, default: 'smooth', options: %w[smooth straight]
    input :loop, :bool, default: false, doc: 'Join the last curve back to the first'
    output :surface, :surface
    compute do |i|
      curves = i[:curves]
      rows = Solids.match(curves)
      round = curves.all?(&:smooth)
      smooth = i[:style] == 'smooth'
      rows = Solids.smooth_rows(rows, 8, i[:loop]) if smooth && !round
      rows = Array.new(9) { |k| rows[0].zip(rows[1]).map { |a, b| a.lerp(b, k / 8.0) } } if smooth && round && rows.size == 2
      Surface.from_rows(rows, closed_u: curves.first.closed, closed_v: i[:loop], smooth: smooth && round)
    end
  end

  node 'surface_from_function', 'Surface from formula', category: 'Surfaces', keywords: %w[height field wave function terrain graph],
       doc: 'A rectangular surface whose height comes from a formula, a grid of heights, or both added together. ' \
            'The formula may use x and y (mm from the corner), u and v (0 to 1), and the numbers a, b, c. Angles are in degrees.' do
    input :formula, :text, default: '0', doc: 'For example: a * sin(u * 360) * cos(v * 180)'
    input :width, :number, default: 1000, min: 0.001, doc: 'Size along x'
    input :depth, :number, default: 1000, min: 0.001, doc: 'Size along y'
    input :nx, :int, default: 24, min: 1, max: 400, doc: 'Gaps along x. Not used when heights are given'
    input :ny, :int, default: 24, min: 1, max: 400, doc: 'Gaps along y. Not used when heights are given'
    input :a, :number, default: 100
    input :b, :number, default: 0
    input :c, :number, default: 0
    input :heights, :number, access: :grid, default: [], doc: 'Rows of heights, each row running along x'
    input :plane, :plane, default: [0, 0, 0], doc: 'Corner and direction of the rectangle'
    output :surface, :surface
    output :points, :point, access: :grid, doc: 'Rows of points'
    compute do |i|
      hs = i[:heights].reject { |r| r.is_a?(Array) && r.empty? }
      nx = hs.empty? ? i[:nx] : hs.first.size - 1
      ny = hs.empty? ? i[:ny] : hs.size - 1
      raise CricketError, 'The heights need at least 2 rows of 2 numbers, all rows the same length' if nx < 1 || ny < 1 || (hs.any? && hs.map(&:size).uniq.size > 1)

      f = Expression.parse(i[:formula])
      vars = { 'a' => i[:a], 'b' => i[:b], 'c' => i[:c] }
      rows = Array.new(ny + 1) do |k|
        v = k / ny.to_f
        Array.new(nx + 1) do |j|
          u = j / nx.to_f
          x = u * i[:width]
          y = v * i[:depth]
          vars['x'] = x
          vars['y'] = y
          vars['u'] = u
          vars['v'] = v
          z = f.call(vars)
          raise CricketError, 'The formula must give a number' unless z.is_a?(Numeric)

          i[:plane].point(x, y, z + (hs.empty? ? 0 : hs[k][j]))
        end
      end
      { surface: Surface.from_rows(rows), points: rows }
    end
  end

  node 'edge_surface', 'Surface from edges', category: 'Surfaces', keywords: %w[coons patch boundary ruled fill],
       doc: 'A surface filling 4 curves that meet at their ends, given in any order. With 2 curves it spans straight between them.' do
    input :curves, :curve, access: :list, doc: '2 or 4 open curves'
    input :u, :int, default: 24, min: 1, max: 400, doc: 'Gaps along the first curve'
    input :v, :int, default: 24, min: 1, max: 400, doc: 'Gaps across'
    output :surface, :surface
    compute do |i|
      cs = i[:curves]
      raise CricketError, 'Use open curves for the edges' if cs.size == 4 && cs.any?(&:closed)

      case cs.size
      when 4 then Surface.from_rows(Coons.patch(cs, i[:u], i[:v]))
      when 2
        a = cs[0]
        b = a.closed ? cs[1] : Solids.face(a, cs[1]).first
        raise CricketError, 'Use two open curves or two closed curves' unless a.closed == b.closed

        p = a.divide(i[:u])
        q = b.divide(i[:u])
        rows = Array.new(i[:v] + 1) { |k| p.zip(q).map { |s, t| s.lerp(t, k / i[:v].to_f) } }
        Surface.from_rows(rows, closed_u: a.closed)
      else raise CricketError, "Needs 2 or 4 curves, got #{cs.size}"
      end
    end
  end

  node 'offset_surface', 'Offset surface', category: 'Surfaces', keywords: %w[parallel shift skin],
       doc: 'A surface at an even distance from another. Positive goes the way the normals point.' do
    input :surface, :surface
    input :distance, :number, default: 50
    output :surface, :surface
    compute { |i| i[:surface].offset(i[:distance]) }
  end

  # ---- reading surfaces --------------------------------------------------------

  node 'evaluate_surface', 'Point on surface', category: 'Surfaces', keywords: %w[uv sample normal frame],
       doc: 'The point, normal and plane at a position on a surface. u and v run from 0 to 1.' do
    input :surface, :surface
    input :u, :number, default: 0.5
    input :v, :number, default: 0.5
    output :point, :point
    output :normal, :vector
    output :plane, :plane, doc: 'x runs along u, z is the normal'
    compute do |i|
      f = i[:surface].frame(i[:u], i[:v])
      { point: f.origin, normal: f.z, plane: f }
    end
  end

  node 'divide_surface', 'Divide surface', category: 'Surfaces', keywords: %w[grid points uv sample],
       doc: 'A grid of points over a surface, as a list of rows. Each row runs along u; rows go up in v.' do
    input :surface, :surface
    input :u, :int, default: 10, min: 1, max: 1000, doc: 'Gaps along u: u + 1 points per row (u if the surface closes on itself)'
    input :v, :int, default: 10, min: 1, max: 1000, doc: 'Gaps along v'
    output :points, :point, access: :grid
    output :normals, :vector, access: :grid
    output :planes, :plane, access: :grid, doc: 'x runs along u, z is the normal'
    output :uv, :point, access: :grid, doc: 'Position of each point as (u, v, 0)'
    compute do |i|
      Cricket.check_grid(i[:v], i[:u])
      s = i[:surface]
      us = s.steps_u(i[:u])
      vs = s.steps_v(i[:v])
      pts = s.grid(us, vs)
      ns = s.normal_grid(us, vs)
      planes = pts.each_with_index.map do |row, j|
        row.each_with_index.map do |p, k|
          q = row[k + 1] || (s.closed_u ? row[0] : nil)
          d = q ? q - p : p - row[k - 1]
          n = ns[j][k]
          d = n.perpendicular if d.cross(n).length2 < 1e-10
          Frame.new(p, n.cross(d).cross(n), n.cross(d))
        end
      end
      { points: pts, normals: ns, planes: planes, uv: vs.map { |v| us.map { |u| V3.new(u, v, 0) } } }
    end
  end

  node 'iso_curves', 'Curves on surface', category: 'Surfaces', keywords: %w[isocurve lines grid stripes],
       doc: 'Evenly spaced curves running along a surface in one direction.' do
    input :surface, :surface
    input :direction, :text, default: 'u', options: %w[u v], doc: 'Which way the curves run'
    input :count, :int, default: 10, min: 1, max: 2000, doc: 'Number of curves, the two edges included'
    input :detail, :int, default: 0, min: 0, max: 1000, doc: 'Points per curve. 0 uses the surface\'s own points'
    output :curves, :curve, access: :list
    compute do |i|
      s = i[:surface]
      Cricket.check_grid(i[:count], i[:detail])
      dir = i[:direction].to_sym
      across_closed = dir == :u ? s.closed_v : s.closed_u
      n = i[:count]
      ts = if across_closed then (0...n).map { |k| k / n.to_f }
           elsif n == 1 then [0.5]
           else (0...n).map { |k| k / (n - 1.0) }
           end
      ts.map { |t| s.iso(dir, t, i[:detail].zero? ? nil : i[:detail]) }
    end
  end

  node 'surface_to_mesh', 'Surface to mesh', category: 'Surfaces', keywords: %w[convert facets quads],
       doc: 'Turns a surface into a mesh of four-cornered faces. 0 keeps the surface\'s own points.' do
    input :surface, :surface
    input :u, :int, default: 0, min: 0, max: 1000
    input :v, :int, default: 0, min: 0, max: 1000
    output :mesh, :mesh
    compute do |i|
      Cricket.check_grid(i[:u], i[:v])
      i[:surface].to_mesh(*[i[:u], i[:v]].map { |n| n.zero? ? nil : n })
    end
  end

  # ---- panels --------------------------------------------------------------------

  node 'panels', 'Panels', category: 'Surfaces', keywords: %w[facade paneling cladding quads diamonds hexagons bricks triangles],
       doc: 'Divides a surface into panels. Every output has one entry per panel, row by row from the bottom, left to right.' do
    input :surface, :surface
    input :u, :int, default: 10, min: 1, max: 500, doc: 'Panels along u'
    input :v, :int, default: 10, min: 1, max: 500, doc: 'Rows of panels'
    input :kind, :text, default: 'quads', options: Panels::KINDS
    output :panels, :curve, access: :list, doc: 'Closed outlines, anticlockwise seen from the normal side'
    output :centres, :point, access: :list
    output :normals, :vector, access: :list
    output :planes, :plane, access: :list, doc: 'At the centre, x along u, z = normal'
    output :uv, :point, access: :list, doc: 'Centre of each panel on the surface as (u, v, 0), both 0 to 1'
    output :rows, :int, access: :list, doc: 'Row number of each panel, from 0'
    output :columns, :int, access: :list, doc: 'Place of each panel in its row, from 0'
    compute do |i, ctx|
      s = i[:surface]
      nu = i[:u]
      nv = i[:v]
      raise CricketError, 'That is more than 40000 panels' if nu * nv > 40_000

      if s.closed_v && nv.odd? && %w[triangles hexagons bricks].include?(i[:kind])
        nv += 1
        ctx.warn("Rows rounded up to #{nv} so the pattern meets itself")
      end
      rows = Panels.cells(i[:kind], nu, nv, s.closed_u, s.closed_v)
      flat = rows.flatten(2)
      us = flat.map(&:first).uniq.sort
      vs = flat.map(&:last).uniq.sort
      col = us.each_with_index.to_h
      line = vs.each_with_index.to_h
      grid = s.grid(us.map { |u| u / nu.to_f }, vs.map { |v| v / nv.to_f })
      out = { panels: [], centres: [], normals: [], planes: [], uv: [], rows: [], columns: [] }
      rows.each_with_index do |row, r|
        row.each_with_index do |cell, c|
          pts = cell.map { |u, v| grid[line[v]][col[u]] }
          keep = pts.each_index.reject { |k| pts[k].near?(pts[k - 1], 0.01) } # pointed tips
          next if keep.size < 3

          pts = keep.map { |k| pts[k] } if keep.size < pts.size
          n = Poly.area_vector(pts).normalize
          mid = Poly.average(pts)
          m = cell.size.to_f
          cu = cell.sum(&:first) / m
          cv = cell.sum(&:last) / m
          right = cell.each_index.max_by { |k| cell[k][0] - ((cell[k][1] - cv).abs * 0.01) }
          along = grid[line[cell[right][1]]][col[cell[right][0]]] - mid
          along = n.perpendicular if along.cross(n).length2 < 1e-12
          y = n.cross(along)
          out[:panels] << Curve.new(pts, closed: true)
          out[:centres] << mid
          out[:normals] << n
          out[:planes] << Frame.new(mid, y.cross(n), y)
          out[:uv] << V3.new(s.closed_u ? (cu / nu) % 1.0 : cu / nu, s.closed_v ? (cv / nv) % 1.0 : cv / nv, 0)
          out[:rows] << r
          out[:columns] << c
        end
      end
      out
    end
  end

  node 'frame_panels', 'Framed panels', category: 'Surfaces', keywords: %w[window opening facade inset glass panel_solids screen],
       doc: 'Turns each panel outline into a solid frame with an opening, and a pane that fills the opening. ' \
            'Drive the opening with one number per panel for a changing facade.' do
    input :panel, :curve, doc: 'Closed outline, for example from Panels or Voronoi'
    input :opening, :number, default: 0.7, doc: 'Size of the opening: 0 = solid panel, 1 = almost fully open'
    input :thickness, :number, default: 40, min: 0.1, doc: 'Depth of the frame, along the panel normal'
    input :glass_thickness, :number, default: 8, min: 0, doc: '0 makes each pane one flat face, which is much quicker for big facades. Leave the Glass output unused for open frames'
    input :style, :text, default: 'even', options: %w[even scaled], doc: 'even = same frame width all round; scaled = opening is a smaller copy of the panel'
    input :gap, :number, default: 0, min: 0, doc: 'Joint between neighbouring panels'
    input :place, :text, default: 'outside', options: %w[outside centred inside], doc: 'Where the frame sits relative to the outline'
    output :frames, :mesh, doc: 'One solid per panel'
    output :glass, :mesh, doc: 'One pane per panel, in the middle of the frame. Nothing where the panel is solid'
    output :openings, :curve, doc: 'Outline of each opening'
    compute do |i|
      pts = Solids.outline(i[:panel], 'The panel')
      n = Poly.area_vector(pts).normalize
      if i[:gap].positive?
        pts = Solids.push_sides(pts, -i[:gap] / 2.0, n) or next { frames: nil, glass: nil, openings: nil }
      end
      t = i[:thickness]
      low = n * { 'outside' => 0.0, 'centred' => -t / 2.0, 'inside' => -t.to_f }[i[:place]]
      high = low + (n * t)
      open = i[:opening].clamp(0.0, 0.98)
      if open < 0.02
        next { frames: Solids.prism(pts.map { |p| p + low }, [], high - low), glass: nil, openings: nil }
      end
      inner = Solids.shrink(pts, open, n, i[:style] == 'even')
      g = [i[:glass_thickness], t * 0.98].min
      pane = if g.zero?
               mid = low.lerp(high, 0.5)
               Mesh.new(inner.map { |p| p + mid }, [(0...inner.size).to_a]).flatten_faces
             else
               mid = low.lerp(high, 0.5) - (n * (g / 2.0))
               Solids.prism(inner.map { |p| p + mid }, [], n * g)
             end
      { frames: Solids.ring_plate(pts, inner, low, high), glass: pane, openings: Curve.new(inner, closed: true) }
    end
  end

  # ---- slicing ----------------------------------------------------------------------

  node 'contour', 'Contours', category: 'Surfaces', keywords: %w[section slice cut layers topography],
       doc: 'Cuts a mesh, surface or solid with parallel planes and gives the cut lines, grouped by level: ' \
            'one list of curves per plane, starting from the low end.' do
    input :geometry, :mesh, doc: 'Mesh, surface or solid'
    input :direction, :vector, default: [0, 0, 1], doc: 'The planes are square to this'
    input :spacing, :number, default: 100, min: 0.001
    input :count, :int, default: 0, min: 0, max: 2000, doc: 'Number of planes, spread evenly. 0 uses the spacing'
    output :curves, :curve, access: :grid
    output :planes, :plane, access: :list
    compute do |i|
      raise CricketError, 'The direction has no length' if i[:direction].zero?

      m = i[:geometry]
      raise CricketError, 'There is nothing to cut: the shape is empty' if m.verts.empty?

      d = i[:direction].normalize
      lo, hi = m.verts.map { |p| p.dot(d) }.minmax
      c = i[:count]
      if c.positive?
        at = Array.new(c) { |k| lo + ((k + 0.5) * (hi - lo) / c) }
      else
        n = (((hi - lo) / i[:spacing]) + 1e-6).floor
        raise CricketError, 'That spacing makes more than 2000 cuts' if n > 2000

        # A cut exactly through the lowest or highest face would find nothing, so stay just inside.
        skin = [(hi - lo) * 1e-4, 0.01].min
        at = (0..n).map { |k| (lo + (k * i[:spacing])).clamp(lo + skin, hi - skin) }
      end
      tris = m.triangles
      mid = m.center
      { curves: at.map { |t| Section.cut(m, d * t, d, tris) },
        planes: at.map { |t| Frame.from_normal(mid + (d * (t - mid.dot(d))), d) } }
    end
  end

  node 'ribs', 'Ribs', category: 'Making', keywords: %w[slices plates laser cnc sections bookshelf parametric bench],
       doc: 'Slices a solid into flat plates, or hangs ribs below an open surface. Gives solid plates and their flat outlines, in order along the direction.' do
    input :geometry, :mesh, doc: 'Mesh, surface or solid'
    input :direction, :vector, default: [1, 0, 0], doc: 'The ribs are spaced along this'
    input :spacing, :number, default: 100, min: 0.001
    input :count, :int, default: 0, min: 0, max: 2000, doc: 'Number of ribs, spread evenly. 0 uses the spacing'
    input :thickness, :number, default: 18, min: 0.01
    input :depth, :number, default: 100, min: 0.01, doc: 'Height of the ribs below an open surface. Not used for solids'
    output :plates, :mesh, access: :list
    output :outlines, :curve, access: :list, doc: 'Middle outline of each plate, in the same order'
    compute do |i, ctx|
      raise CricketError, 'The direction has no length' if i[:direction].zero?

      m = i[:geometry]
      d = i[:direction].normalize
      down = -V3::Z
      down = -V3::X if d.z.abs > 0.9
      at = Solids.levels(m.verts, d, spacing: i[:spacing], count: i[:count].zero? ? nil : i[:count], margin: i[:thickness] / 2.0)
      tris = m.triangles
      found = at.flat_map { |t| Solids.rib_outlines(m, tris, d, t, i[:depth], down) }
      ctx.warn('No rib touches the shape') if found.empty?
      { plates: found.map { |o, hs| Solids.prism(o.map { |p| p - (d * (i[:thickness] / 2.0)) }, hs.map { |h| h.map { |p| p - (d * (i[:thickness] / 2.0)) } }, d * i[:thickness]) },
        outlines: found.map { |o,| Curve.new(o, closed: true) } }
    end
  end

  node 'waffle', 'Waffle', category: 'Making', keywords: %w[egg crate interlocking ribs slots cnc laser grid shell],
       doc: 'Two sets of upright ribs that slot into each other. Works on solids and on open surfaces (the ribs then hang below). ' \
            'Ribs along x are slotted from above, ribs along y from below.' do
    input :geometry, :mesh, doc: 'Mesh, surface or solid'
    input :count_x, :int, default: 8, min: 1, max: 200, doc: 'Ribs spaced along x'
    input :count_y, :int, default: 8, min: 1, max: 200, doc: 'Ribs spaced along y'
    input :thickness, :number, default: 18, min: 0.01
    input :depth, :number, default: 120, min: 0.01, doc: 'Height of the ribs below an open surface. Not used for solids'
    input :clearance, :number, default: 0.5, min: 0, doc: 'Extra slot width'
    input :inset, :number, default: 0, min: 0, doc: 'Distance from the edge to the outer ribs. Shapes with straight sides need some, or there is no room for a slot at the edge'
    output :plates_x, :mesh, access: :list, doc: 'Solid ribs spaced along x'
    output :plates_y, :mesh, access: :list, doc: 'Solid ribs spaced along y'
    output :outlines_x, :curve, access: :list
    output :outlines_y, :curve, access: :list
    compute do |i, ctx|
      raise CricketError, "#{i[:count_x]} x #{i[:count_y]} ribs cross too often. Use fewer ribs (at most 6000 crossings)" if i[:count_x] * i[:count_y] > 6000

      m = i[:geometry]
      t = i[:thickness]
      inset = (t / 2.0) + i[:inset]
      size = m.verts.map(&:x).minmax.reduce(:-).abs.then { |w| [w, m.verts.map(&:y).minmax.reduce(:-).abs].min }
      raise CricketError, "Inset is too large for a shape of #{size.round} mm" if inset * 2 >= size && i[:inset].positive?

      tris = m.triangles
      sets = [[V3::X, i[:count_x]], [V3::Y, i[:count_y]]].map do |d, n|
        across = d.x.zero? ? :x : :y
        Solids.levels(m.verts, d, count: n, margin: inset).map do |at|
          pieces = Solids.rib_outlines(m, tris, d, at, i[:depth], -V3::Z).map do |o, hs|
            f = ->(l) { l.map { |p| [p.public_send(across), p.z] } }
            loop_ = f.(o)
            [Poly.area_2d(loop_).negative? ? loop_.reverse : loop_, hs.map(&f)]
          end
          [at, pieces]
        end
      end
      missed = 0
      sets[0].each do |x, px|
        sets[1].each do |y, py|
          a = px.find { |o,| Solids.heights(o, y).size == 2 }
          b = py.find { |o,| Solids.heights(o, x).size == 2 }
          next if a.nil? && b.nil?

          sa = a && Solids.slot(a[0], y, t + i[:clearance], true)
          sb = b && Solids.slot(b[0], x, t + i[:clearance], false)
          next missed += 1 unless sa && sb

          a[0] = sa
          b[0] = sb
        end
      end
      ctx.warn("#{missed} crossing#{'s' if missed > 1} too close to an edge for a slot. Try a larger Inset") if missed.positive?
      out = {}
      sets.each_with_index do |list, k|
        d = k.zero? ? V3::X : V3::Y
        back = ->(l, at) { l.map { |s, z| k.zero? ? V3.new(at, s, z) : V3.new(s, at, z) } }
        half = d * (t / 2.0)
        plates = []
        lines = []
        list.each do |at, pieces|
          pieces.each do |o, hs|
            pts = back.(o, at)
            plates << Solids.prism(pts.map { |p| p - half }, hs.map { |h| back.(h, at).map { |p| p - half } }, d * t)
            lines << Curve.new(pts, closed: true)
          end
        end
        out[k.zero? ? :plates_x : :plates_y] = plates
        out[k.zero? ? :outlines_x : :outlines_y] = lines
      end
      out
    end
  end
end
