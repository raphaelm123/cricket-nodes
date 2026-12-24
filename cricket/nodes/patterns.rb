# frozen_string_literal: true

module Cricket
  # Shared by the pattern nodes.
  module Patterns
    module_function

    # Boundary as a flat outline: [frame, [[x, y], ...]].
    def region(curve, what = 'The boundary')
      pts = Solids.outline(curve, what)
      n = Poly.area_vector(pts).normalize
      n = -n if n.z < -1e-6
      raise CricketError, "#{what} must be flat" unless Poly.flat?(pts, [curve.length * 1e-4, 0.01].max)

      fr = Frame.from_normal(Poly.average(pts), n)
      flat = Poly.to_2d(pts, fr)
      [fr, Poly.area_2d(flat).negative? ? flat.reverse : flat]
    end

    def curve(poly, frame) = Curve.new(Poly.to_3d(poly, frame), closed: true)

    # Cells ready to use: tidy corners, nil when nothing sensible is left.
    def cell(poly, frame)
      return nil unless poly

      c = Poly.clean_2d(poly)
      c.size < 3 || Poly.area_2d(c) < 1e-3 ? nil : curve(c, frame)
    end

    # Moves every side of a cell inwards by d. Convex cells lose the sides that no longer fit.
    def inset(pts, d)
      return pts if d.abs < 1e-9

      fr = Poly.frame(pts)
      flat = Poly.to_2d(pts, fr)
      n = flat.size
      convex = (0...n).all? { |i| Triangulate.cross(flat, i - 1, i, (i + 1) % n) > -1e-6 }
      unless convex && d.positive?
        begin
          return Curve.new(pts, closed: true).offset(-d).points
        rescue CricketError
          return nil
        end
      end
      out = flat
      n.times do |i|
        a = flat[i - 1]
        b = flat[i]
        nx = b[1] - a[1]
        ny = a[0] - b[0]
        l = Math.sqrt((nx * nx) + (ny * ny))
        next if l < 1e-9

        nx /= l
        ny /= l
        out = Poly.cut_2d(out, nx, ny, (nx * a[0]) + (ny * a[1]) - d).first or return nil
      end
      out = Poly.clean_2d(out, [d * 0.01, 0.03].max)
      out.size < 3 || Poly.area_2d(out) < 1e-2 ? nil : Poly.to_3d(out, fr)
    end

    # Rounds a loop. amount 0..1: how much of each side the bends use up.
    def rounded(pts, amount, steps)
      n = pts.size
      out = []
      n.times do |i|
        p = pts[i]
        a = p.lerp(pts[i - 1], amount / 2)
        b = p.lerp(pts[(i + 1) % n], amount / 2)
        (0..steps).each do |k|
          t = k / steps.to_f
          out << ((a * ((1 - t)**2)) + (p * (2 * t * (1 - t))) + (b * (t * t)))
        end
      end
      Poly.clean_loop(out, 0.03)
    end
  end

  # ---- Voronoi and friends --------------------------------------------------------

  node 'voronoi', 'Voronoi', category: 'Patterns', keywords: %w[cells organic regions nearest cracked],
       doc: 'Divides a flat outline into one cell per point: the area closer to that point than to any other. ' \
            'Cells come out in the same order as the points. The outline may be hollow or curved.' do
    input :points, :point, access: :list
    input :boundary, :curve, doc: 'Flat closed curve. Points are dropped square onto its plane'
    output :cells, :curve, access: :list, doc: 'One closed curve per point. Nothing for a repeated point, or one too far outside'
    output :extras, :curve, access: :list, doc: 'Pieces that a hollow outline cuts off from their point'
    compute do |i, ctx|
      fr, outline = Patterns.region(i[:boundary])
      next { cells: [], extras: [] } if i[:points].empty?

      cells, extras = Voronoi.cells(Poly.to_2d(i[:points], fr), outline)
      cells = cells.map { |c| Patterns.cell(c, fr) }
      none = cells.count(nil)
      ctx.warn("#{none} point#{'s' if none > 1} got no cell (repeated, or outside the boundary)") if none.positive?
      { cells: cells, extras: extras.filter_map { |c| Patterns.cell(c, fr) } }
    end
  end

  node 'voronoi_relax', 'Even out points', category: 'Patterns', keywords: %w[lloyd relax voronoi spacing distribute blue noise],
       doc: 'Moves points apart so their Voronoi cells become even in size and shape. Same number and order of points.' do
    input :points, :point, access: :list
    input :boundary, :curve, doc: 'Flat closed curve'
    input :steps, :int, default: 5, min: 0, max: 100, doc: 'More steps give a more even spread'
    input :strength, :number, default: 1, min: 0, max: 1.8
    output :points, :point, access: :list
    compute do |i|
      next [] if i[:points].empty?

      fr, outline = Patterns.region(i[:boundary])
      Poly.to_3d(Voronoi.relax(Poly.to_2d(i[:points], fr), outline, i[:steps], i[:strength].to_f), fr)
    end
  end

  node 'offset_cells', 'Inset cells', category: 'Patterns', keywords: %w[offset shrink round fillet voronoi screen organic gap],
       doc: 'Shrinks closed curves and rounds their corners. Turns Voronoi cells or panels into soft openings for a screen.' do
    input :cell, :curve, doc: 'Closed curve'
    input :inset, :number, default: 10, doc: 'How far every side moves inwards'
    input :roundness, :number, default: 0.6, min: 0, max: 1, doc: '0 = sharp corners, 1 = as soft as possible'
    input :scale, :number, default: 1, min: 0.01, max: 1, doc: 'Also shrink towards the middle'
    input :detail, :int, default: 5, min: 1, max: 24, doc: 'Points per rounded corner'
    output :cell, :curve, doc: 'Nothing when a cell is too small to survive'
    compute do |i|
      pts = Patterns.inset(Solids.outline(i[:cell], 'The cell'), i[:inset].to_f)
      next { cell: nil } unless pts

      if i[:scale] < 1
        c = Poly.centroid(pts)
        pts = pts.map { |p| c + ((p - c) * i[:scale]) }
      end
      next { cell: Curve.new(pts, closed: true) } if i[:roundness] < 0.01

      { cell: Curve.new(Patterns.rounded(pts, i[:roundness], i[:detail] + 1), closed: true, smooth: true) }
    end
  end

  node 'perforate', 'Plate with holes', category: 'Patterns', keywords: %w[perforated screen panel cut holes sheet jali punch],
       doc: 'One flat solid plate with every hole cut through it. Holes that touch the edge or each other are left out.' do
    input :boundary, :curve, doc: 'Flat closed curve'
    input :holes, :curve, access: :list, default: []
    input :thickness, :number, default: 20, min: 0.001
    input :centred, :bool, default: false, doc: 'On: half the thickness on each side of the outline'
    output :mesh, :mesh
    output :kept, :int, doc: 'Number of holes that were cut'
    compute do |i, ctx|
      holes = i[:holes].map { |h| Solids.outline(h, 'Every hole') }
      m, dropped = Solids.plate(Solids.outline(i[:boundary], 'The boundary'), holes, i[:thickness], place: i[:centred] ? 0.5 : 0.0,
                                                                                                   soften: i[:boundary].smooth || i[:holes].any?(&:smooth) ? 30 : 0)
      ctx.warn("#{dropped} hole#{'s' if dropped > 1} left out: they touch the edge or another hole") if dropped.positive?
      { mesh: m, kept: holes.size - dropped }
    end
  end

  node 'delaunay', 'Delaunay mesh', category: 'Meshes', keywords: %w[triangulate terrain points net tin landscape],
       doc: 'Joins points into a net of well-shaped triangles, seen from above. Points keep their heights, so survey points become a terrain.' do
    input :points, :point, access: :list
    input :max_edge, :number, default: 0, min: 0, doc: 'Leave out triangles with a longer side than this. 0 = keep all'
    output :mesh, :mesh
    output :edges, :curve, access: :list, doc: 'Every edge once'
    compute do |i|
      m = Mesh.new(i[:points], []).then { |x| i[:points].size < 3 ? x : Mesh.new(i[:points], Triangulate.delaunay(i[:points].map { |p| [p.x, p.y] })) }
      raise CricketError, 'Needs at least 3 points that are not in one line' if m.faces.empty?

      if i[:max_edge].positive?
        keep = m.faces.select { |f| f.each_with_index.all? { |v, k| m.verts[v].distance(m.verts[f[k - 1]]) <= i[:max_edge] } }
        raise CricketError, 'Every triangle has a side longer than the limit' if keep.empty?

        m = Mesh.new(m.verts, keep)
      end
      m = m.compact
      { mesh: m, edges: m.edges.map { |a, b| Curve.new([m.verts[a], m.verts[b]]) } }
    end
  end

  # ---- tilings ------------------------------------------------------------------------

  node 'hex_grid', 'Hexagon grid', category: 'Patterns', keywords: %w[honeycomb hexagons cells tiles],
       doc: 'A honeycomb of hexagons on a plane, row by row, starting at the corner.' do
    input :plane, :plane, default: [0, 0, 0]
    input :columns, :int, default: 8, min: 1, max: 500
    input :rows, :int, default: 8, min: 1, max: 500
    input :size, :number, default: 100, min: 0.001, doc: 'Width across the flat sides'
    input :gap, :number, default: 0, min: 0, doc: 'Joint between hexagons'
    output :cells, :curve, access: :list
    output :centres, :point, access: :list
    compute do |i|
      raise CricketError, 'The gap must be smaller than the hexagons' if i[:gap] >= i[:size]
      raise CricketError, "#{i[:rows]} x #{i[:columns]} is too many. Use at most 100000 hexagons" if i[:rows] * i[:columns] > 100_000

      w = i[:size].to_f
      r = (w - i[:gap]) / Math.sqrt(3)
      up = w * Math.sqrt(3) / 2
      corners = Array.new(6) { |k| a = (k * 60 - 30) * Solids::RAD; [r * Math.cos(a), r * Math.sin(a)] }
      mids = Array.new(i[:rows]) { |j| Array.new(i[:columns]) { |k| [(k + (j.odd? ? 1.0 : 0.5)) * w, (j * up) + (w / Math.sqrt(3))] } }.flatten(1)
      f = i[:plane]
      { cells: mids.map { |x, y| Curve.new(corners.map { |a, b| f.point(x + a, y + b) }, closed: true) }, centres: mids.map { |x, y| f.point(x, y) } }
    end
  end

  node 'brick_pattern', 'Brick pattern', category: 'Patterns', keywords: %w[bond masonry tiles running stretcher planks floor],
       doc: 'Rows of bricks on a plane, each row shifted along. Gives outlines, and planes for placing a brick at each spot. Row by row, left to right.' do
    input :plane, :plane, default: [0, 0, 0], doc: 'x runs along the rows, y from row to row. Stand it up for a wall'
    input :width, :number, default: 2000, min: 0.001, doc: 'Overall size along the rows'
    input :rows, :int, default: 10, min: 1, max: 2000
    input :length, :number, default: 215, min: 0.001, doc: 'Brick length'
    input :height, :number, default: 65, min: 0.001, doc: 'Brick height'
    input :joint, :number, default: 10, min: 0
    input :shift, :number, default: 0.5, min: 0, max: 1, doc: 'How far every other row moves, as a part of a brick'
    input :ends, :text, default: 'cut', options: %w[cut whole], doc: 'cut = trimmed to the width; whole = full bricks only, stepping in at the ends'
    output :cells, :curve, access: :list
    output :planes, :plane, access: :list, doc: 'At the middle of each brick'
    output :lengths, :number, access: :list, doc: 'Length of each brick, as cut'
    output :rows, :int, access: :list, doc: 'Row number of each brick, from 0'
    compute do |i|
      l = i[:length].to_f
      h = i[:height].to_f
      j = i[:joint].to_f
      step = l + j
      w = i[:width].to_f
      raise CricketError, 'That is more than 100000 bricks' if w / step * i[:rows] > 100_000

      f = i[:plane]
      out = { cells: [], planes: [], lengths: [], rows: [] }
      i[:rows].times do |r|
        x = r.odd? && i[:shift].positive? && i[:shift] < 1 ? (i[:shift] - 1) * step : 0.0
        y = r * (h + j)
        while x < w - 1e-6
          a = [x, 0.0].max
          b = [x + l, w].min
          whole = b - a > l - 1e-6
          if b - a > [l * 0.02, 0.1].max && (whole || i[:ends] == 'cut')
            out[:cells] << Curve.new([f.point(a, y), f.point(b, y), f.point(b, y + h), f.point(a, y + h)], closed: true)
            out[:planes] << f.at(f.point((a + b) / 2, y + (h / 2)))
            out[:lengths] << (b - a)
            out[:rows] << r
          end
          x += step
        end
      end
      out
    end
  end

  node 'truchet', 'Truchet tiles', category: 'Patterns', keywords: %w[arcs maze random tiles flowing lines],
       doc: 'Square tiles turned at random, so their lines link up into flowing loops, a maze, or scattered triangles.' do
    input :plane, :plane, default: [0, 0, 0]
    input :columns, :int, default: 10, min: 1, max: 150
    input :rows, :int, default: 10, min: 1, max: 150
    input :size, :number, default: 100, min: 0.001, doc: 'Tile size'
    input :kind, :text, default: 'arcs', options: %w[arcs diagonals triangles]
    input :seed, :int, default: 1
    input :bias, :number, default: 0.5, min: 0, max: 1, doc: 'Chance of one direction over the other'
    input :join, :bool, default: true, doc: 'Join lines that meet into long curves'
    input :detail, :int, default: 6, min: 1, max: 32, doc: 'Steps per arc'
    output :curves, :curve, access: :list, doc: 'Triangles come out closed, one per tile'
    compute do |i|
      rnd = Random.new(i[:seed])
      s = i[:size].to_f
      f = i[:plane]
      # Lines as lists of whole-number keys, so tiles join exactly: every end is the middle or corner of a tile side.
      pieces = []
      ends = {}
      add = lambda do |pts, a, b|
        id = pieces.size
        pieces << [pts, a, b]
        (ends[a] ||= []) << id
        (ends[b] ||= []) << id
      end
      tri = []
      n = i[:detail]
      i[:rows].times do |r|
        i[:columns].times do |c|
          way = rnd.rand < i[:bias]
          case i[:kind]
          when 'arcs'
            [way ? [0, 0, 0] : [1, 0, 90], way ? [1, 1, 180] : [0, 1, 270]].each do |cx, cy, from|
              pts = (0..n).map { |k| a = (from + (90.0 * k / n)) * Solids::RAD; [(c + cx + (0.5 * Math.cos(a))) * s, (r + cy + (0.5 * Math.sin(a))) * s] }
              key = ->(p) { [(p[0] / s * 2).round, (p[1] / s * 2).round] }
              add.(pts, key.(pts[0]), key.(pts[-1]))
            end
          when 'diagonals'
            a, b = way ? [[c, r], [c + 1, r + 1]] : [[c + 1, r], [c, r + 1]]
            add.([a, b].map { |p| p.map { |v| v * s } }, a, b)
          else
            q = [[c, r], [c + 1, r], [c + 1, r + 1], [c, r + 1]].rotate(rnd.rand(4))[0, 3]
            tri << Curve.new(q.map { |x, y| f.point(x * s, y * s) }, closed: true)
          end
        end
      end
      next tri if i[:kind] == 'triangles'

      smooth = i[:kind] == 'arcs'
      next pieces.map { |pts,| Curve.new(pts.map { |x, y| f.point(x, y) }, smooth: smooth) } unless i[:join]

      used = Array.new(pieces.size)
      walk = lambda do |id, at|
        out = []
        while id && !used[id]
          used[id] = true
          pts, a, b = pieces[id]
          pts, a, b = pts.reverse, b, a unless a == at
          out.concat(out.empty? ? pts : pts[1..])
          at = b
          id = ends[b].size == 2 ? ends[b].find { |k| !used[k] } : nil
        end
        [out, at]
      end
      starts = pieces.each_index.flat_map { |id| [1, 2].filter_map { |k| [id, pieces[id][k]] if ends[pieces[id][k]].size != 2 } }
      loops = pieces.each_index.map { |id| [id, pieces[id][1]] }
      (starts + loops).filter_map do |id, at|
        next if used[id]

        pts, finish = walk.(id, at)
        closed = finish == at && pts.size > 3 && ends[at].size == 2
        pts.pop if closed
        Curve.new(pts.map { |x, y| f.point(x, y) }, closed: closed, smooth: smooth)
      end
    end
  end

  node 'recursive_subdivision', 'Random subdivision', category: 'Patterns', keywords: %w[fractal split mondrian quad tree cells irregular panels],
       doc: 'Splits an outline in two again and again, at slightly random places, like a Mondrian painting or a stone floor.' do
    input :boundary, :curve, doc: 'Flat closed curve'
    input :levels, :int, default: 5, min: 0, max: 12, doc: 'Rounds of splitting: 5 gives up to 32 cells'
    input :randomness, :number, default: 0.4, min: 0, max: 1, doc: '0 = always in the middle'
    input :stop, :number, default: 0.1, min: 0, max: 1, doc: 'Chance that a cell stops early, leaving some large ones'
    input :min_size, :number, default: 0, min: 0, doc: 'Do not split sides shorter than twice this'
    input :gap, :number, default: 0, min: 0, doc: 'Joint between cells'
    input :angle, :number, default: 0, min: 0, max: 45, doc: 'How far the cuts may lean, in degrees'
    input :seed, :int, default: 1
    output :cells, :curve, access: :list
    output :levels, :int, access: :list, doc: 'How often each cell was split'
    compute do |i|
      fr, outline = Patterns.region(i[:boundary])
      # Work along the longest side, so a turned rectangle is cut square to itself.
      k = outline.each_index.max_by { |q| Math.hypot(outline[q][0] - outline[q - 1][0], outline[q][1] - outline[q - 1][1]) }
      lean = Math.atan2(outline[k][1] - outline[k - 1][1], outline[k][0] - outline[k - 1][0])
      rnd = Random.new(i[:seed])
      done = []
      split = lambda do |poly, level|
        ax = [Math.cos(lean), Math.sin(lean)]
        ay = [-ax[1], ax[0]]
        ranges = [ax, ay].map { |a| poly.map { |p| (p[0] * a[0]) + (p[1] * a[1]) }.minmax }
        sizes = ranges.map { |a, b| b - a }
        d = sizes[0] >= sizes[1] ? 0 : 1
        stop = level >= 2 && rnd.rand < i[:stop]
        t = 0.5 + ((rnd.rand - 0.5) * i[:randomness] * 0.8)
        turn = (rnd.rand - 0.5) * 2 * i[:angle] * Solids::RAD
        if level >= i[:levels] || stop || sizes[d] < [2 * i[:min_size], 1e-3].max
          next done << [poly, level]
        end
        cut = ranges[d][0] + (sizes[d] * t)
        cut = cut.clamp(ranges[d][0] + i[:min_size], ranges[d][1] - i[:min_size])
        a = d.zero? ? ax : ay
        o = ranges[1 - d].sum / 2
        b = d.zero? ? ay : ax
        p = [(a[0] * cut) + (b[0] * o), (a[1] * cut) + (b[1] * o)]
        n = [(a[0] * Math.cos(turn)) - (a[1] * Math.sin(turn)), (a[0] * Math.sin(turn)) + (a[1] * Math.cos(turn))]
        c = (n[0] * p[0]) + (n[1] * p[1])
        (Poly.cut_2d(poly, n[0], n[1], c) + Poly.cut_2d(poly, -n[0], -n[1], -c)).each { |q| split.(q, level + 1) }
      end
      split.(outline, 0)
      cells = done.filter_map do |poly, level|
        c = Patterns.cell(poly, fr)
        if c && i[:gap].positive?
          pts = Patterns.inset(c.points, i[:gap] / 2.0)
          c = pts && Curve.new(pts, closed: true)
        end
        [c, level] if c
      end
      { cells: cells.map(&:first), levels: cells.map(&:last) }
    end
  end

  node 'substrate', 'Crack lines', category: 'Growth', keywords: %w[substrate city streets cracks growth generative lines],
       doc: 'Lines that grow at right angles from earlier lines until they hit another one, like a city plan or drying mud.' do
    input :boundary, :curve, doc: 'Flat closed curve'
    input :count, :int, default: 80, min: 1, max: 3000, doc: 'Number of lines to try'
    input :min_length, :number, default: 10, min: 0, doc: 'Shorter lines are left out'
    input :wobble, :number, default: 0, min: 0, max: 45, doc: 'How far lines may lean from square, in degrees'
    input :seed, :int, default: 1
    output :lines, :curve, access: :list, doc: 'In the order they grew'
    compute do |i|
      fr, outline = Patterns.region(i[:boundary])
      rnd = Random.new(i[:seed])
      segs = outline.each_with_index.map { |b, k| [*outline[k - 1], *b] }
      weights = segs.map { |a, b, c, d| Math.hypot(c - a, d - b) }
      total = weights.sum
      lines = []
      i[:count].times do
        pick = rnd.rand * total
        k = weights.index { |w| (pick -= w) <= 0 } || (weights.size - 1)
        ax, ay, bx, by = segs[k]
        t = 0.05 + (rnd.rand * 0.9)
        x = ax + ((bx - ax) * t)
        y = ay + ((by - ay) * t)
        a = Math.atan2(by - ay, bx - ax) + (Math::PI / 2) + ((rnd.rand - 0.5) * 2 * i[:wobble] * Solids::RAD)
        a += Math::PI if k >= outline.size && rnd.rand < 0.5 # from the edge, always inwards
        dx = Math.cos(a)
        dy = Math.sin(a)
        best = nil
        segs.each_with_index do |(px, py, qx, qy), m|
          next if m == k

          ex = qx - px
          ey = qy - py
          den = (dx * ey) - (dy * ex)
          next if den.abs < 1e-12

          s = (((px - x) * ey) - ((py - y) * ex)) / den
          next if s < 1e-6 || (best && s >= best)

          u = (((px - x) * dy) - ((py - y) * dx)) / den
          best = s if u >= -1e-9 && u <= 1 + 1e-9
        end
        next if best.nil? || best < [i[:min_length], 1e-3].max

        s = [x, y, x + (dx * best), y + (dy * best)]
        segs << s
        weights << best
        total += best
        lines << Curve.new([fr.point(s[0], s[1]), fr.point(s[2], s[3])])
      end
      lines
    end
  end

  # ---- on surfaces ------------------------------------------------------------------------

  node 'diagrid', 'Diagrid', category: 'Patterns', keywords: %w[diagonal grid structure lattice tower exoskeleton lamella],
       doc: 'Crossing diagonal lines over a surface, meeting at shared points. Feed the lines to Struts.' do
    input :surface, :surface
    input :u, :int, default: 10, min: 1, max: 300, doc: 'Diamonds along u'
    input :v, :int, default: 10, min: 1, max: 600, doc: 'Rows of points, less one'
    output :lines, :curve, access: :list, doc: 'The diagonals, row by row'
    output :rings, :curve, access: :list, doc: 'Straight lines along u joining the points of every row'
    output :borders, :curve, access: :list, doc: 'Lines along the open side edges'
    output :points, :point, access: :list
    compute do |i|
      s = i[:surface]
      nu = i[:u]
      nv = i[:v]
      nv += 1 if s.closed_v && nv.odd?
      us = (0..(2 * nu)).map { |k| k / (2.0 * nu) }
      grid = s.grid(us, s.steps_v(nv))
      m = grid.size
      wrap = ->(k) { s.closed_u ? k % (2 * nu) : k }
      line = ->(a, b) { Curve.new([a, b]) if a.distance(b) > 0.01 }
      lines = []
      rings = []
      borders = []
      points = []
      grid.each_with_index do |row, j|
        nodes = ((j.odd? ? 1 : 0)..(2 * nu)).step(2).to_a
        nodes.pop if s.closed_u && j.even?
        points.concat(nodes.map { |k| row[k] })
        nodes.each { |k| rings << line.(row[k], row[wrap.(k + 2)]) if s.closed_u || k + 2 <= 2 * nu }
        above = grid[j + 1] || (s.closed_v ? grid[0] : nil) or next
        nodes.each do |k|
          lines << line.(row[k], above[wrap.(k - 1)]) if s.closed_u || k.positive?
          lines << line.(row[k], above[wrap.(k + 1)]) if s.closed_u || k < 2 * nu
        end
        next if s.closed_u || j.odd? || (j + 2 >= m && !s.closed_v)

        [0, -1].each { |e| borders << line.(row[e], grid[(j + 2) % m][e]) }
      end
      { lines: lines.compact, rings: rings.compact, borders: borders.compact, points: points }
    end
  end

  node 'space_frame', 'Space frame', category: 'Patterns', keywords: %w[truss roof structure lattice double layer grid],
       doc: 'A two-layer truss over a surface: a grid on it, a second grid between and below, and webs joining them. Feed the lines to Struts.' do
    input :surface, :surface
    input :u, :int, default: 8, min: 1, max: 200
    input :v, :int, default: 8, min: 1, max: 200
    input :depth, :number, default: 300, doc: 'Distance between the layers. Positive goes against the normals'
    output :top, :curve, access: :list
    output :bottom, :curve, access: :list
    output :webs, :curve, access: :list
    output :points, :point, access: :list, doc: 'Every joint, top layer first'
    compute do |i|
      s = i[:surface]
      nu = i[:u]
      nv = i[:v]
      top = s.grid(s.steps_u(nu), s.steps_v(nv))
      us = (0...nu).map { |k| (k + 0.5) / nu }
      vs = (0...nv).map { |k| (k + 0.5) / nv }
      normals = s.normal_grid(us, vs)
      low = s.grid(us, vs).each_with_index.map { |r, j| r.each_with_index.map { |p, k| p - (normals[j][k] * i[:depth]) } }
      net = lambda do |g|
        out = []
        g.each_with_index do |r, j|
          r.each_with_index do |p, k|
            right = r[k + 1] || (s.closed_u && r.size > 2 ? r[0] : nil)
            up = g[j + 1] || (s.closed_v && g.size > 2 ? g[0] : nil)
            [right, up && up[k]].each { |q| out << Curve.new([p, q]) if q && p.distance(q) > 0.01 }
          end
        end
        out
      end
      webs = low.each_with_index.flat_map do |r, j|
        r.each_with_index.flat_map do |p, k|
          a = top[j]
          b = top[(j + 1) % top.size]
          n = (k + 1) % a.size
          [a[k], a[n], b[n], b[k]].uniq.map { |q| Curve.new([q, p]) }
        end
      end
      { top: net.(top), bottom: net.(low), webs: webs, points: (top + low).flatten(1) }
    end
  end

  node 'weave_surface', 'Woven strips', category: 'Patterns', keywords: %w[weave basket woven strips over under textile lattice],
       doc: 'Strips running both ways over a surface, passing over and under each other. Every strip is a solid.' do
    input :surface, :surface
    input :u, :int, default: 12, min: 2, max: 200, doc: 'Crossings along u (strips running along v)'
    input :v, :int, default: 12, min: 2, max: 200, doc: 'Crossings along v (strips running along u)'
    input :width, :number, default: 0.7, min: 0.02, max: 1, doc: 'Strip width, as a part of the spacing'
    input :thickness, :number, default: 6, min: 0.001
    input :lift, :number, default: 0, min: 0, doc: 'How far strips swing out from the surface. 0 = just enough to clear each other'
    input :detail, :int, default: 6, min: 2, max: 24, doc: 'Steps per crossing'
    output :strips_u, :mesh, access: :list, doc: 'Strips running along u, in v order'
    output :strips_v, :mesh, access: :list, doc: 'Strips running along v, in u order'
    compute do |i, ctx|
      s = i[:surface]
      nu = i[:u]
      nv = i[:v]
      if (s.closed_u && nu.odd?) || (s.closed_v && nv.odd?)
        nu += 1 if s.closed_u && nu.odd?
        nv += 1 if s.closed_v && nv.odd?
        ctx.warn('One strip was added so the over and under pattern meets itself')
      end
      faces = 8 * nu * nv * i[:detail]
      raise CricketError, "This makes about #{faces} faces. Use fewer crossings or less detail (at most #{NodeType::MOST} faces)" if faces > NodeType::MOST

      lift = i[:lift].zero? ? i[:thickness] * 0.55 : i[:lift].to_f
      half = i[:thickness] / 2.0
      strips = lambda do |along_u|
        run, across = along_u ? [nu, nv] : [nv, nu]
        closed = along_u ? s.closed_u : s.closed_v
        steps = run * i[:detail]
        ts = (closed ? (0...steps) : (0..steps)).map { |k| k / steps.to_f }
        sides = (0...across).flat_map { |j| [j + 0.5 - (i[:width] / 2.0), j + 0.5 + (i[:width] / 2.0)].map { |x| x / across } }
        pts = along_u ? s.grid(ts, sides) : s.grid(sides, ts).transpose
        nrm = along_u ? s.normal_grid(ts, sides) : s.normal_grid(sides, ts).transpose
        Array.new(across) do |j|
          sign = (j.odd? ? -1 : 1) * (along_u ? 1 : -1)
          rings = ts.each_index.map do |k|
            h = lift * sign * Math.cos(Math::PI * ((ts[k] * run) - 0.5))
            a = pts[2 * j][k]
            b = pts[(2 * j) + 1][k]
            na = nrm[2 * j][k]
            nb = nrm[(2 * j) + 1][k]
            [a + (na * (h - half)), b + (nb * (h - half)), b + (nb * (h + half)), a + (na * (h + half))]
          end
          Solids.skin(rings, closed: closed, soften: 30)
        end
      end
      { strips_u: strips.(true), strips_v: strips.(false) }
    end
  end

  # ---- meshes ---------------------------------------------------------------------------------

  node 'subdivide', 'Subdivide mesh', category: 'Meshes', keywords: %w[catmull clark loop smooth refine subd organic],
       doc: 'Splits every face into smaller ones. catmull-clark and loop also round the shape; flat keeps it as it is.' do
    input :mesh, :mesh
    input :levels, :int, default: 2, min: 0, max: 6, doc: 'Each level makes 4 times as many faces'
    input :scheme, :text, default: 'catmull-clark', options: %w[catmull-clark loop flat], doc: 'catmull-clark gives four-cornered faces, loop gives triangles'
    input :crease, :number, default: 180, min: 0, max: 180, doc: 'Edges sharper than this angle stay sharp. 180 = round everything'
    output :mesh, :mesh
    compute { |i| i[:levels].zero? ? i[:mesh] : Subdivide.run(i[:mesh], i[:scheme], i[:levels], crease: i[:crease].to_f) }
  end

  node 'smooth_mesh', 'Smooth mesh', category: 'Meshes', keywords: %w[laplacian relax fair soften bumps],
       doc: 'Evens out bumps by moving every point towards its neighbours.' do
    input :mesh, :mesh
    input :rounds, :int, default: 5, min: 0, max: 200
    input :strength, :number, default: 0.5, min: 0, max: 1
    input :keep_size, :bool, default: true, doc: 'Stops the shape from shrinking'
    input :keep_edges, :bool, default: true, doc: 'Open edges stay where they are'
    output :mesh, :mesh
    compute { |i| Subdivide.smooth(i[:mesh], i[:rounds], i[:strength].to_f, keep_size: i[:keep_size], keep_edges: i[:keep_edges]) }
  end

  # ---- growth ------------------------------------------------------------------------------------

  node 'tree', 'Branching tree', category: 'Growth', keywords: %w[branches fractal column growth lsystem recursive],
       doc: 'A trunk that splits into branches again and again. Feed lines, radii and end radii to Struts. ' \
            'Lines come out level by level, starting with the trunk.' do
    input :root, :point, default: [0, 0, 0]
    input :direction, :vector, default: [0, 0, 1]
    input :length, :number, default: 1000, min: 0.001, doc: 'Trunk length'
    input :radius, :number, default: 60, min: 0.001, doc: 'Trunk radius'
    input :levels, :int, default: 5, min: 1, max: 12
    input :branches, :int, default: 2, min: 1, max: 6, doc: 'New branches at every fork'
    input :spread, :number, default: 28, min: 0, max: 120, doc: 'Angle between a branch and its parent, in degrees'
    input :shrink, :number, default: 0.78, min: 0.1, max: 1.2, doc: 'Length of each branch compared to its parent'
    input :turn, :number, default: 90, doc: 'How far each fork is turned round its parent, in degrees'
    input :lift, :number, default: 0, min: -1, max: 1, doc: 'Positive bends branches upwards, negative lets them droop'
    input :randomness, :number, default: 0.2, min: 0, max: 1
    input :seed, :int, default: 1
    output :lines, :curve, access: :list
    output :radii, :number, access: :list, doc: 'Radius at the start of each line'
    output :end_radii, :number, access: :list
    output :tips, :point, access: :list, doc: 'Ends of the last branches, for leaves or supports'
    output :levels, :int, access: :list, doc: 'Level of each line, 0 for the trunk'
    compute do |i|
      n = i[:branches]
      total = (0...i[:levels]).sum { |k| n**k }
      raise CricketError, "This would grow #{total} branches. Use fewer levels or branches" if total > 20_000
      raise CricketError, 'The direction has no length' if i[:direction].zero?

      rnd = Random.new(i[:seed])
      wild = ->(amount) { 1 + ((rnd.rand - 0.5) * 2 * i[:randomness] * amount) }
      # Forks share out the cross-section, as real trees do.
      thin = n == 1 ? 0.85 : n**(-1 / 2.4)
      out = { lines: [], radii: [], end_radii: [], tips: [], levels: [] }
      d = i[:direction].normalize
      now = [[i[:root], d, d.perpendicular, i[:length].to_f, i[:radius].to_f]]
      i[:levels].times do |level|
        following = []
        now.each do |p, dir, side, len, r|
          q = p + (dir * len)
          out[:lines] << Curve.new([p, q])
          out[:radii] << r
          out[:end_radii] << (r * thin)
          out[:levels] << level
          next out[:tips] << q if level == i[:levels] - 1

          side = side.rotate(dir, i[:turn] * wild.(0.5))
          n.times do |k|
            axis = side.rotate(dir, (360.0 * k / n) + ((rnd.rand - 0.5) * 60 * i[:randomness]))
            nd = dir.rotate(axis, i[:spread] * wild.(0.7))
            nd = (nd + (V3::Z * (i[:lift] * 0.5))).normalize unless i[:lift].zero?
            ns = axis - (nd * axis.dot(nd))
            ns = ns.length < 1e-6 ? nd.perpendicular : ns.normalize
            following << [q, nd, ns, len * i[:shrink] * wild.(0.5), r * thin]
          end
        end
        now = following
      end
      out
    end
  end
end
