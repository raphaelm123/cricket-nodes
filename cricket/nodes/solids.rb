# frozen_string_literal: true

module Cricket
  # ---- simple shapes -----------------------------------------------------------

  node 'box', 'Box', category: 'Solids', keywords: %w[cube block cuboid],
       doc: 'A box standing on a plane. Give a list of planes or sizes for many boxes.' do
    input :plane, :plane, default: [0, 0, 0], doc: 'Where it stands. A point works too'
    input :width, :number, default: 100, doc: 'Size along the plane\'s x'
    input :depth, :number, default: 100, doc: 'Size along the plane\'s y'
    input :height, :number, default: 100, doc: 'Size along the plane\'s normal. Negative goes down'
    input :centred, :bool, default: true, doc: 'On: the plane\'s origin is the middle of the base. Off: it is a corner'
    output :mesh, :mesh
    compute do |i|
      raise CricketError, 'Use smaller box dimensions' if %i[width depth height].any? { |k| i[k].abs > 1e50 }

      w = i[:width].to_f
      d = i[:depth].to_f
      x = i[:centred] ? -w / 2 : 0.0
      y = i[:centred] ? -d / 2 : 0.0
      Solids.box(i[:plane], x, x + w, y, y + d, 0.0, i[:height].to_f)
    end
  end

  node 'box_between', 'Box between points', category: 'Solids', keywords: %w[corners cube two points],
       doc: 'A box with two opposite corners at the given points, square to the axes.' do
    input :from, :point, default: [0, 0, 0]
    input :to, :point, default: [100, 100, 100]
    output :mesh, :mesh
    compute { |i| Solids.box(Frame.new, i[:from].x, i[:to].x, i[:from].y, i[:to].y, i[:from].z, i[:to].z) }
  end

  node 'cylinder', 'Cylinder', category: 'Solids', keywords: %w[round column tube disc rod],
       doc: 'A cylinder standing on a plane. Use few sides for a prism: 6 gives a hexagonal bar.' do
    input :plane, :plane, default: [0, 0, 0], doc: 'Where it stands. A point works too'
    input :radius, :number, default: 50
    input :height, :number, default: 100, doc: 'Negative goes down'
    input :sides, :int, default: 32, min: 3, max: 360
    input :hole, :number, default: 0, min: 0, doc: 'Radius of a hole through the middle. 0 = solid'
    output :mesh, :mesh
    compute do |i|
      Solids.positive!(i[:radius], 'The radius')
      Solids.positive!(i[:height].abs, 'The height')
      raise CricketError, 'The hole must be smaller than the cylinder' if i[:hole] >= i[:radius]

      loops = [i[:radius], i[:hole]].map { |r| Solids.unit_circle(i[:sides]).map { |x, y| i[:plane].point(x * r, y * r) } }
      Solids.prism(loops[0], i[:hole].positive? ? [loops[1]] : [], i[:plane].z * i[:height], soften: i[:sides] > 11 ? 31 : 0)
    end
  end

  node 'cone', 'Cone', category: 'Solids', keywords: %w[taper spike pyramid frustum],
       doc: 'A cone, or a cut-off cone when the top radius is more than 0. 4 sides give a pyramid.' do
    input :plane, :plane, default: [0, 0, 0], doc: 'Where it stands. A point works too'
    input :radius, :number, default: 50, min: 0
    input :top_radius, :number, default: 0, min: 0
    input :height, :number, default: 100
    input :sides, :int, default: 32, min: 3, max: 360
    output :mesh, :mesh
    compute do |i|
      Solids.positive!([i[:radius], i[:top_radius]].max, 'The radius')
      Solids.positive!(i[:height].abs, 'The height')
      f = i[:plane]
      rings = [[i[:radius], 0], [i[:top_radius], i[:height]]].map do |r, z|
        r < 1e-3 ? [f.point(0, 0, z)] : Solids.unit_circle(i[:sides]).map { |x, y| f.point(x * r, y * r, z) }
      end
      Solids.skin(rings, soften: i[:sides] > 11 ? 31 : 0)
    end
  end

  node 'sphere', 'Sphere', category: 'Solids', keywords: %w[ball globe dome ellipsoid],
       doc: 'A ball around a point.' do
    input :centre, :point, default: [0, 0, 0]
    input :radius, :number, default: 50
    input :sides, :int, default: 24, min: 4, max: 180, doc: 'Faces round the middle'
    output :mesh, :mesh
    compute do |i|
      Solids.positive!(i[:radius], 'The radius')
      Solids.ball(i[:centre], i[:radius], i[:sides])
    end
  end

  node 'geodesic_sphere', 'Geodesic sphere', category: 'Solids', keywords: %w[icosphere dome buckminster fuller triangles],
       doc: 'A ball made of nearly equal triangles. Use Mesh faces or Mesh edges to turn it into panels or struts.' do
    input :centre, :point, default: [0, 0, 0]
    input :radius, :number, default: 500
    input :detail, :int, default: 3, min: 1, max: 40, doc: 'Each side of an icosahedron is split into this many'
    input :dome, :bool, default: false, doc: 'Keep only the upper half (open at the bottom)'
    output :mesh, :mesh
    compute do |i|
      Solids.positive!(i[:radius], 'The radius')
      Solids.geodesic(i[:centre], i[:radius], i[:detail], i[:dome])
    end
  end

  node 'torus', 'Torus', category: 'Solids', keywords: %w[ring donut doughnut],
       doc: 'A ring lying on a plane.' do
    input :plane, :plane, default: [0, 0, 0]
    input :radius, :number, default: 100, doc: 'From the middle to the centre of the tube'
    input :tube_radius, :number, default: 25
    input :segments, :int, default: 48, min: 3, max: 360, doc: 'Steps round the ring'
    input :sides, :int, default: 16, min: 3, max: 180, doc: 'Steps round the tube'
    output :mesh, :mesh
    compute do |i|
      Solids.positive!(i[:tube_radius], 'The tube radius')
      raise CricketError, 'The tube radius must be smaller than the ring radius' if i[:tube_radius] >= i[:radius]

      f = i[:plane]
      shape = Solids.unit_circle(i[:sides])
      rings = Solids.unit_circle(i[:segments]).map do |c, s|
        shape.map { |x, y| r = i[:radius] + (x * i[:tube_radius]); f.point(c * r, s * r, y * i[:tube_radius]) }
      end
      Solids.skin(rings, closed: true, soften: 40)
    end
  end

  # ---- from outlines --------------------------------------------------------------

  node 'extrude', 'Extrude', category: 'Solids', keywords: %w[push pull prism height raise],
       doc: 'Pushes a closed curve into a solid. An open curve becomes an upright sheet. ' \
            'Goes up from a flat curve unless a direction is given.' do
    input :curve, :curve
    input :height, :number, default: 100, doc: 'Negative goes the other way. 0 uses the length of the direction'
    input :direction, :vector, required: false, doc: 'Leave out to go square to the curve'
    input :holes, :curve, access: :list, default: [], doc: 'Closed curves cut through the solid. Holes that cross an edge are left out'
    input :taper, :number, default: 0, min: -80, max: 80, doc: 'Lean of the sides in degrees. Positive gets narrower'
    output :mesh, :mesh
    compute do |i, ctx|
      c = i[:curve]
      dir = i[:direction]
      n = c.closed ? Poly.area_vector(c.points).normalize : V3::Z
      n = -n if n.z < -1e-6
      raise CricketError, 'The direction has no length' if dir&.zero?

      vec = i[:height].zero? && dir ? dir : (dir || n).normalize * i[:height]
      Solids.positive!(vec.length, 'The height')
      unless c.closed
        pts = Curve.distinct(c.points, false, 1e-3)
        next Solids.skin([pts, pts.map { |p| p + vec }], open_section: true, soften: c.smooth ? 30 : 0)
      end
      outer = Solids.outline(c, 'The curve')
      holes = i[:holes].map { |h| Solids.outline(h, 'Every hole') }
      unless holes.empty?
        kept, dropped = Solids.fitting_holes(outer, holes, Frame.from_normal(outer[0], n))
        holes = holes.values_at(*kept)
        ctx.warn("#{dropped} hole#{'s' if dropped > 1} left out: they touch an edge or another hole") if dropped.positive?
      end
      soften = c.smooth || i[:holes].any?(&:smooth) ? 30 : 0
      next Solids.prism(outer, holes, vec, soften: soften) if i[:taper].abs < 1e-9

      m = Poly.area_vector(outer).normalize
      d = -vec.dot(m).abs * Math.tan(i[:taper] * Solids::RAD)
      top = Solids.taper_loop(outer, d, m).map { |p| p + vec }
      tops = holes.map do |h|
        hn = Poly.area_vector(h).normalize
        Solids.taper_loop(h, -d, hn).map { |p| p + vec }
      end
      Solids.prism(outer, holes, vec, soften: soften, top: top, top_holes: tops)
    end
  end

  node 'slab', 'Slab', category: 'Solids', keywords: %w[floor plate deck panel sheet board],
       doc: 'A flat plate from a closed curve, with optional openings. By default the curve is the top face.' do
    input :curve, :curve
    input :thickness, :number, default: 200, min: 0.001
    input :holes, :curve, access: :list, default: [], doc: 'Holes that cross an edge are left out'
    input :place, :text, default: 'below', options: %w[below centred above], doc: 'Where the thickness goes'
    output :mesh, :mesh
    compute do |i, ctx|
      m, dropped = Solids.plate(Solids.outline(i[:curve], 'The curve'), i[:holes].map { |h| Solids.outline(h, 'Every hole') }, i[:thickness],
                                place: { 'below' => 1.0, 'centred' => 0.5, 'above' => 0.0 }[i[:place]],
                                soften: i[:curve].smooth || i[:holes].any?(&:smooth) ? 30 : 0)
      ctx.warn("#{dropped} hole#{'s' if dropped > 1} left out: they touch an edge or another hole") if dropped.positive?
      m
    end
  end

  node 'revolve', 'Revolve', category: 'Solids', keywords: %w[lathe turn spin vase bowl rotate],
       doc: 'Turns a profile round an axis. Draw the profile to one side of the axis, for example on the XZ plane for a vase. ' \
            'The ends of an open profile are joined to the axis to make it solid.' do
    input :profile, :curve
    input :angle, :number, default: 360, min: -360, max: 360
    input :axis, :vector, default: [0, 0, 1]
    input :origin, :point, default: [0, 0, 0], doc: 'A point on the axis'
    input :sides, :int, default: 48, min: 3, max: 360, doc: 'Steps in a full turn'
    input :solid, :bool, default: true, doc: 'Off leaves an open profile as a thin sheet, ready for Thicken'
    output :mesh, :mesh
    compute { |i| Solids.revolve(i[:profile], i[:origin], i[:axis], i[:angle].to_f, i[:sides], fill: i[:solid]) }
  end

  node 'loft', 'Loft', category: 'Solids', keywords: %w[blend sections skin tower transition],
       doc: 'A solid through a list of closed curves, in order. The curves may have different shapes and point counts. ' \
            'Open curves give a sheet.' do
    input :curves, :curve, access: :list
    input :style, :text, default: 'smooth', options: %w[smooth straight], doc: 'smooth flows through the curves, straight runs directly from one to the next'
    input :caps, :bool, default: true, doc: 'Close the two ends'
    input :loop, :bool, default: false, doc: 'Join the last curve back to the first'
    input :detail, :int, default: 6, min: 1, max: 60, doc: 'Steps between curves in the smooth style'
    output :mesh, :mesh
    compute do |i|
      curves = i[:curves]
      rows = Solids.match(curves)
      raise CricketError, 'A loop needs at least 3 curves' if i[:loop] && rows.size < 3

      smooth = i[:style] == 'smooth' && rows.size > 2
      rows = Solids.smooth_rows(rows, i[:detail], i[:loop]) if smooth
      Solids.skin(rows, closed: i[:loop], caps: i[:caps], open_section: !curves.first.closed,
                        soften: smooth || curves.any?(&:smooth) ? 30 : 0)
    end
  end

  # ---- along curves -----------------------------------------------------------------

  node 'pipe', 'Pipe', category: 'Solids', keywords: %w[tube rod round handrail wire cable],
       doc: 'A round bar along a curve. Works on closed curves too.' do
    input :curve, :curve
    input :radius, :number, default: 20
    input :radii, :number, access: :list, default: [], doc: 'Radii spread evenly from start to end. Replaces the single radius'
    input :sides, :int, default: 12, min: 3, max: 120, doc: '4 gives a square bar'
    input :ends, :text, default: 'flat', options: %w[flat round open]
    input :corners, :text, default: 'square', options: %w[square round], doc: 'What happens at sharp bends of a polyline. Corners sharper than 60 degrees always go round on the outside'
    output :mesh, :mesh
    compute do |i, ctx|
      notes = []
      mesh = Solids.pipe(i[:curve], i[:radii].empty? ? [i[:radius]] : i[:radii], i[:sides], ends: i[:ends], corners: i[:corners], notes: notes)
      notes.each { |n| ctx.warn(n) }
      mesh
    end
  end

  node 'sweep', 'Sweep', category: 'Solids', keywords: %w[follow me profile moulding handrail rail twist],
       doc: 'Runs a profile along a path. Draw the profile on the XY plane around the origin: the origin follows the path, ' \
            'x points right (looking along the path) and y points up. A closed profile gives a solid, an open one a sheet.' do
    input :profile, :curve, doc: 'Drawn on the XY plane'
    input :path, :curve
    input :upright, :text, default: 'level', options: %w[level smooth], doc: 'level keeps the profile upright, for handrails and beams. smooth lets it roll freely, for loops and spirals in space'
    input :twist, :number, default: 0, doc: 'Total turn from start to end, in degrees'
    input :end_scale, :number, default: 1, min: 0, doc: 'Size of the profile at the end. 0 gives a point'
    input :scales, :number, access: :list, default: [], doc: 'Sizes spread evenly from start to end. Replaces the end scale'
    input :caps, :bool, default: true
    input :corners, :text, default: 'square', options: %w[square round]
    input :corner_radius, :number, default: 50, min: 0, doc: 'Bend radius for round corners'
    output :mesh, :mesh
    compute do |i|
      path = i[:path]
      path = path.fillet(i[:corner_radius], 15.0) if i[:corners] == 'round' && !path.smooth
      scales = i[:scales]
      scales = i[:end_scale] == 1 || path.closed ? [1.0] : [1.0, i[:end_scale]] if scales.empty?
      Solids.sweep(i[:profile], path, mode: i[:upright], twist: i[:twist].to_f, scales: scales, caps: i[:caps])
    end
  end

  node 'beam', 'Beam', category: 'Solids', keywords: %w[bar timber rafter stick post member],
       doc: 'A straight rectangular bar between two points, centred on the line.' do
    input :from, :point, default: [0, 0, 0]
    input :to, :point, default: [1000, 0, 0]
    input :width, :number, default: 50, doc: 'Sideways size'
    input :height, :number, default: 100, doc: 'Size in the up direction'
    input :up, :vector, default: [0, 0, 1], doc: 'Which way the height points'
    input :extend, :number, default: 0, label: 'Extra length', doc: 'Added at both ends'
    output :mesh, :mesh
    compute do |i|
      d = (i[:to] - i[:from]).normalize * i[:extend]
      Solids.beam(i[:from] - d, i[:to] + d, i[:width], i[:height], i[:up])
    end
  end

  node 'beam_on_curve', 'Beam along curve', category: 'Solids', keywords: %w[rail glulam arch bar rib curved],
       doc: 'A rectangular bar that follows a curve and stays upright.' do
    input :curve, :curve
    input :width, :number, default: 50, doc: 'Sideways size'
    input :height, :number, default: 100, doc: 'Size in the up direction'
    input :align, :text, default: 'centre', options: %w[centre above below], doc: 'Where the bar sits relative to the curve'
    input :up, :vector, default: [0, 0, 1], doc: 'Which way the height points'
    output :mesh, :mesh
    compute do |i|
      Solids.positive!(i[:width], 'The width')
      Solids.positive!(i[:height], 'The height')
      w = i[:width] / 2.0
      h = i[:height].to_f
      y = { 'centre' => -h / 2, 'above' => 0.0, 'below' => -h }[i[:align]]
      box = Curve.new([V3.new(-w, y), V3.new(w, y), V3.new(w, y + h), V3.new(-w, y + h)], closed: true)
      Solids.sweep(box, i[:curve], up: i[:up])
    end
  end

  node 'strut_network', 'Struts', category: 'Solids', keywords: %w[lines rods truss space frame lattice branches wireframe],
       doc: 'Turns many lines into round bars, as one mesh. Good for space frames, diagrids and trees. Curves with bends become pipes.' do
    input :lines, :curve, access: :list
    input :radii, :number, access: :list, default: [10], doc: 'One radius, or one per line'
    input :end_radii, :number, access: :list, default: [], doc: 'Radius at the end of each line, for tapered branches'
    input :sides, :int, default: 8, min: 3, max: 60
    input :joints, :number, default: 0, min: 0, doc: 'Size of a ball at every joint, as a multiple of the bar radius. 0 = none'
    output :mesh, :mesh
    compute do |i|
      lines = i[:lines]
      radii = i[:radii]
      ends = i[:end_radii].empty? ? radii : i[:end_radii]
      [radii, ends].each { |l| raise CricketError, "There are #{lines.size} lines but #{l.size} radii" unless [1, lines.size].include?(l.size) }
      raise CricketError, 'The radius must be more than 0' if radii.min <= 0

      Solids.struts(lines, radii, ends, i[:sides], i[:joints])
    end
  end

  # ---- from other shapes ----------------------------------------------------------------

  node 'thicken', 'Thicken', category: 'Solids', keywords: %w[shell offset solidify wall skin],
       doc: 'Gives a surface or an open mesh a thickness, making it a closed solid. A closed mesh becomes hollow.' do
    input :geometry, :mesh, doc: 'Surface or mesh'
    input :thickness, :number, default: 20
    input :side, :text, default: 'outside', options: %w[outside both inside], doc: 'outside goes the way the normals point'
    output :mesh, :mesh
    compute do |i|
      t = i[:thickness].to_f
      low, high = { 'outside' => [0.0, t], 'both' => [-t / 2, t / 2], 'inside' => [-t, 0.0] }[i[:side]]
      Solids.thicken(i[:geometry], low, high)
    end
  end

  node 'hull', 'Convex hull', category: 'Solids', keywords: %w[wrap shrink points gem crystal rock],
       doc: 'The tightest solid without hollows that wraps a list of points.' do
    input :points, :point, access: :list
    output :mesh, :mesh
    compute { |i| Solids.hull(i[:points]) }
  end

  node 'metaballs', 'Metaballs', category: 'Solids', keywords: %w[blob organic melt smooth union bones isosurface dendro],
       doc: 'Balls and thick lines that melt into each other as one smooth solid.' do
    input :points, :point, access: :list, default: [], doc: 'Centres of the balls'
    input :radii, :number, access: :list, default: [100], doc: 'One radius, or one per point'
    input :lines, :curve, access: :list, default: [], doc: 'Curves that become smooth, melted bars'
    input :line_radii, :number, access: :list, default: [30], doc: 'One radius, or one per curve'
    input :threshold, :number, default: 1, min: 0.05, max: 3, doc: 'Lower melts more and gets fatter. 1 gives a single ball its true radius'
    input :resolution, :int, default: 32, min: 6, max: 120, doc: 'Steps along the longest side. More is smoother and slower'
    output :mesh, :mesh
    compute do |i, ctx|
      shapes = []
      [[i[:points].map { |p| [p] }, i[:radii]], [i[:lines].map { |c| c.closed ? c.points + [c.points[0]] : c.points }, i[:line_radii]]].each do |list, rs|
        next if list.empty?
        raise CricketError, "There are #{list.size} shapes but #{rs.size} radii" unless [1, list.size].include?(rs.size)

        list.each_with_index do |pts, k|
          r = rs.size == 1 ? rs[0] : rs[k]
          shapes << [pts, r.to_f] if r > 1e-3
        end
      end
      raise CricketError, 'Give some points or lines' if shapes.empty?

      m, coarse = Isosurface.blobs(shapes, i[:threshold], i[:resolution])
      ctx.warn('The resolution was lowered to keep this quick') if coarse
      raise CricketError, 'Nothing is left at this threshold. Use a lower threshold, or a higher resolution for small shapes' if m.faces.empty?

      m
    end
  end

  node 'isosurface', 'Solid from formula', category: 'Solids', keywords: %w[implicit field function marching cubes maths],
       doc: 'The solid where a formula in x, y and z is below 0, cut to a box. x, y and z are millimetres from the middle of the box; angles are in degrees.' do
    input :formula, :text, default: 'sqrt(x^2 + y^2 + z^2) - a', doc: 'May use x, y, z, a, b and c'
    input :a, :number, default: 90
    input :b, :number, default: 0
    input :c, :number, default: 0
    input :size, :vector, default: [200, 200, 200], doc: 'Size of the box'
    input :centre, :point, default: [0, 0, 0]
    input :resolution, :int, default: 24, min: 4, max: 60, doc: 'Steps along the longest side'
    output :mesh, :mesh
    compute do |i|
      s = i[:size]
      raise CricketError, 'Every side of the box must be more than 0' unless [s.x, s.y, s.z].min.positive?

      f = Expression.parse(i[:formula])
      vars = { 'a' => i[:a], 'b' => i[:b], 'c' => i[:c] }
      h = s * 0.5
      m = Isosurface.in_box(i[:centre] - h, s, i[:resolution]) do |xs, y, z|
        vars['y'] = y - h.y
        vars['z'] = z - h.z
        xs.map do |x|
          vars['x'] = x - h.x
          v = f.call(vars)
          raise CricketError, 'The formula must give a number' unless v.is_a?(Numeric)

          v.to_f
        end
      end
      raise CricketError, 'The formula is nowhere below 0 inside the box' if m.faces.empty?

      m
    end
  end

  node 'infill', 'Gyroid infill', category: 'Solids', keywords: %w[gyroid lattice minimal surface schwarz diamond porous sponge],
       doc: 'A block filled with a flowing minimal surface, as one solid with flat cut sides.' do
    input :kind, :text, default: 'gyroid', options: Isosurface::LATTICES
    input :size, :vector, default: [300, 300, 300], doc: 'Size of the block'
    input :corner, :point, default: [0, 0, 0], doc: 'Lowest corner of the block'
    input :cell, :number, default: 200, min: 0.01, doc: 'Size of one repeat of the pattern'
    input :thickness, :number, default: 20, min: 0.01, doc: 'Wall thickness'
    input :resolution, :int, default: 24, min: 4, max: 60, doc: 'Steps along the longest side. More is smoother, with many more faces'
    output :mesh, :mesh
    compute do |i, ctx|
      s = i[:size]
      raise CricketError, 'Every side of the block must be more than 0' unless [s.x, s.y, s.z].min.positive?

      step = [s.x, s.y, s.z].max / i[:resolution].to_f
      ctx.warn('The walls are thin for this resolution, so they may break up') if step > i[:thickness] * 1.3
      raise CricketError, 'The cell is too small for this resolution' if step > i[:cell] / 4.0

      Isosurface.infill(i[:kind], i[:corner], s, i[:cell].to_f, i[:thickness].to_f, i[:resolution])
    end
  end

  # ---- joining and measuring ----------------------------------------------------------------

  node 'join_meshes', 'Join meshes', category: 'Meshes', keywords: %w[merge combine weld group],
       doc: 'Puts many meshes into one. Weld also joins the points that touch, so neighbouring panels become one skin. It does not cut or unite overlapping solids.' do
    input :meshes, :mesh, access: :list
    input :weld, :bool, default: false
    output :mesh, :mesh
    compute { |i| i[:weld] ? Mesh.join(i[:meshes]).weld(0.03) : Mesh.join(i[:meshes]) }
  end

  node 'mesh_info', 'Area and volume', category: 'Measure', keywords: %w[area volume weight size centre bounds],
       doc: 'Measures a solid, mesh or surface: its area, volume, middle and size.' do
    input :mesh, :mesh
    output :area, :number, doc: 'Square millimetres'
    output :volume, :number, doc: 'Cubic millimetres. Only right for a closed solid'
    output :closed, :bool, doc: 'Is it a solid without gaps?'
    output :centre, :point, doc: 'Centre of mass'
    output :size, :vector, doc: 'Overall size along x, y and z'
    output :low, :point, doc: 'Lowest corner'
    output :high, :point, doc: 'Highest corner'
    compute do |i|
      m = i[:mesh]
      a, b = m.bounds
      { area: m.area, volume: m.volume.abs, closed: m.closed?, centre: m.centroid, size: b - a, low: a, high: b }
    end
  end

  node 'mesh_faces', 'Mesh faces', category: 'Meshes', keywords: %w[explode panels facets outlines centres normals],
       doc: 'The outline, centre and normal of every face of a mesh, in face order.' do
    input :mesh, :mesh
    output :outlines, :curve, access: :list
    output :centres, :point, access: :list
    output :normals, :vector, access: :list
    output :areas, :number, access: :list
    compute do |i|
      m = i[:mesh]
      n = m.faces.size
      { outlines: m.faces.map { |f| Curve.new(m.points_of(f), closed: true) }, centres: Array.new(n) { |k| m.face_center(k) },
        normals: Array.new(n) { |k| m.face_normal(k) }, areas: Array.new(n) { |k| m.face_area(k) } }
    end
  end

  node 'mesh_edges', 'Mesh edges', category: 'Meshes', keywords: %w[wireframe lines struts border naked],
       doc: 'Every edge of a mesh once, as a line, and the outlines of its open borders.' do
    input :mesh, :mesh
    input :min_angle, :number, default: 0, min: 0, max: 180, doc: 'Leave out edges flatter than this'
    output :lines, :curve, access: :list
    output :points, :point, access: :list, doc: 'The corners of the mesh'
    output :borders, :curve, access: :list
    compute do |i|
      m = i[:mesh].weld(0.01)
      edges = m.edges
      if i[:min_angle].positive?
        n = m.verts.size
        faces = Subdivide.edge_faces(m)
        edges = edges.select do |a, b|
          fs = faces[a < b ? (a * n) + b : (b * n) + a]
          fs.nil? || fs.size != 2 || m.face_normal(fs[0]).dot(m.face_normal(fs[1])) < Math.cos(i[:min_angle] * Solids::RAD)
        end
      end
      { lines: edges.map { |a, b| Curve.new([m.verts[a], m.verts[b]]) }, points: m.verts,
        borders: m.boundary_loops.map { |l| Curve.new(l.map { |k| m.verts[k] }, closed: true) } }
    end
  end

  node 'bounding_box', 'Bounding box', category: 'Measure', keywords: %w[bounds extent size envelope],
       doc: 'The box around a whole list of geometry, square to the axes.' do
    input :geometry, :geometry, access: :tree
    input :margin, :number, default: 0, doc: 'Extra space on every side'
    output :box, :mesh, doc: 'Nothing when the geometry is flat'
    output :centre, :point
    output :size, :vector
    output :low, :point
    output :high, :point
    output :base, :curve, doc: 'Rectangle round the geometry at its lowest level'
    compute do |i|
      pts = [i[:geometry]].flatten.compact.flat_map { |g| FrameTools.points_of(g) }
      raise CricketError, 'There is no geometry to measure' if pts.empty?

      a, b = Mesh.bounds_of(pts)
      g = V3.new(i[:margin], i[:margin], i[:margin])
      a -= g
      b += g
      s = b - a
      base = [[a.x, a.y], [b.x, a.y], [b.x, b.y], [a.x, b.y]].map { |x, y| V3.new(x, y, a.z) }
      { box: [s.x, s.y, s.z].min < 1e-3 ? nil : Solids.box(Frame.new, a.x, b.x, a.y, b.y, a.z, b.z),
        centre: a.lerp(b, 0.5), size: s, low: a, high: b, base: Curve.new(base, closed: true) }
    end
  end
end
