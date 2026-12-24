# frozen_string_literal: true

require_relative '../geom/more_patterns'

module Cricket
  module MorePatterns
    module_function

    # Flat closed curves as anticlockwise [x, y] outlines, and the plane they lie in.
    def outlines(curves, what)
      raise CricketError, "Connect #{what}" if curves.empty?

      curves.each { |c| Fabrication.check_flat(c, "Each of the #{what}") }
      main = curves.max_by { |c| Poly.area_vector(c.points).length }
      frame = Fabrication.up_frame(main)
      size = Mesh.bounds_of(curves.flat_map(&:points)).then { |a, b| a.distance(b) }
      [curves.map { |c| flat(c, frame, size, what) }, frame]
    end

    def flat(curve, frame, size, what)
      l = curve.points.map { |p| frame.local(p) }
      raise CricketError, "The #{what} must all lie in one plane. Use Flatten curve first" if l.any? { |p| p.z.abs > [0.02, size * 1e-5].max }

      pts = Poly.clean_2d(l.map { |p| [p.x, p.y] }, [size * 1e-7, 0.001].min)
      Poly.area_2d(pts).negative? ? pts.reverse : pts
    end

    def curve(frame, pts, closed: true) = Curve.new(pts.map { |x, y| frame.point(x, y) }, closed: closed)

    # The parts of an area inside the outline that are wide enough to cut.
    def trimmed(pts, outline, box, width)
      case Tilings.side_of(pts, outline, box)
      when :out then []
      when :in then [pts]
      else
        Fabrication.combine([curve(Frame.new, pts)], [], [curve(Frame.new, outline)], [], 'intersection').map { |o, _| o.points.map { |p| [p.x, p.y] } }
                   .select { |q| 2 * Poly.area_2d(q) / q.each_with_index.sum { |b, i| Math.hypot(b[0] - q[i - 1][0], b[1] - q[i - 1][1]) } > width }
      end
    end

    # The parts of a line inside the outline.
    def inside(pts, closed, outline)
      path = closed ? pts + [pts[0]] : pts
      hits = Intersect.crossings(Intersect.segments_of(path, false), Intersect.segments_of(outline, true))
      return Intersect.inside?(outline, *path[0]) ? [[pts, closed]] : [] if hits.empty?

      runs = [[path[0]]]
      path.each_cons(2).with_index do |(a, b), i|
        hits.select { |h| h[0] == i }.each do |_, s, _, _|
          p = [a[0] + ((b[0] - a[0]) * s), a[1] + ((b[1] - a[1]) * s)]
          runs[-1] << p
          runs << [p]
        end
        runs[-1] << b
      end
      runs[0] = runs.pop + runs[0].drop(1) if closed && runs.size > 1
      runs.map { |r| r.chunk_while { |a, b| Math.hypot(a[0] - b[0], a[1] - b[1]) < 1e-6 }.map(&:first) }.select do |r|
        next false if r.size < 2

        a, b = r[(r.size - 1) / 2], r[((r.size - 1) / 2) + 1]
        Intersect.inside?(outline, (a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
      end.map { |r| [r, false] }
    end
  end

  node 'tiling', 'Tiling', category: 'Patterns',
       keywords: ['tiles', 'archimedean', 'tessellation', 'penrose', 'aperiodic', 'octagon', 'dodecagon', 'kites', 'darts', 'rhombs', 'floor', 'paving', '4.8.8', '3.12.12', '4.6.12',
                  '3.4.6.4', '3.6.3.6', 'kagome', 'snub', 'mosaic', 'parakeet'],
       doc: 'Covers an area with tiles that meet side to side: regular tiles in eleven arrangements, or a Penrose pattern, which never repeats and has a five-pointed star in ' \
            'the middle. Wire Tiles into Star pattern, Inset cells (for joints) or Maze.' do
    input :plane, :plane, default: GROUND, doc: 'The lower left corner of the area'
    input :kind, :text, default: 'octagons and squares', options: Tilings::KINDS
    input :size, :number, default: 200, min: 0.001, label: 'Side length', doc: 'Length of every side. Of kites and darts: the long sides'
    input :width, :number, default: 2000, min: 0.001
    input :depth, :number, default: 1500, min: 0.001
    input :area, :curve, required: false, doc: 'A flat closed curve to fill, instead of Width, Depth and Plane'
    input :edges, :text, default: 'cut', options: %w[cut whole over repeat],
                         doc: 'cut: tiles are cut off at the edge. whole: only tiles that fit. over: every tile that touches the area. repeat: tiles whose middle lies in the area, ' \
                              'so that with Fit the left side fits on to the right side'
    input :fit, :bool, default: false, doc: 'Changes the side length a little, so that the pattern repeats a whole number of times over the width. For a pattern that goes round. ' \
                                            'Penrose patterns do not repeat'
    output :tiles, :curve, access: :list
    output :kinds, :int, access: :list, doc: 'Sort of each tile: 0 for the smallest, then 1, 2. For Sort into bins or colours'
    output :planes, :plane, access: :list, doc: 'In the middle of each whole tile, x towards a corner. Tiles of one kind are equal, so one shape can be placed on them'
    output :side, :number, doc: 'Side length after Fit'
    output :repeat_x, :number, doc: 'Distance after which the pattern repeats along x. Nothing for Penrose patterns'
    output :repeat_y, :number
    compute do |i, ctx|
      kind = i[:kind]
      size = i[:size].to_f
      if i[:area]
        outline, frame = MorePatterns.outlines([i[:area]], 'area')
        outline = outline[0]
        x0, x1, y0, y1 = Fabrication.box_of(outline)
        w = x1 - x0
        d = y1 - y0
        frame = frame.at(frame.point((x0 + x1) / 2, (y0 + y1) / 2))
        outline = outline.map { |x, y| [x - ((x0 + x1) / 2), y - ((y0 + y1) / 2)] }
      else
        w = i[:width].to_f
        d = i[:depth].to_f
        frame = i[:plane].at(i[:plane].point(w / 2, d / 2))
        outline = [[-w / 2, -d / 2], [w / 2, -d / 2], [w / 2, d / 2], [-w / 2, d / 2]]
      end
      rx, ry = Tilings.period(kind) if Tilings::REGULAR.key?(kind)
      if i[:fit]
        if rx then size = w / ([(w / (rx * size)).round, 1].max * rx)
        else ctx.warn('A Penrose pattern never repeats, so Fit does nothing')
        end
      end
      tiles = Tilings.cover(kind, size, w, d)
      if i[:edges] == 'repeat'
        e = size * 1e-6
        tiles.select! do |t|
          x, y = t.middle
          x >= -(w / 2) - e && x < (w / 2) - e && y >= -(d / 2) - e && y < (d / 2) - e && (!i[:area] || Poly.inside_2d?(outline, x, y))
        end
      else
        box = [-w / 2, w / 2, -d / 2, d / 2].zip([1, -1, 1, -1]).map { |v, s| v + (s * size * 1e-9) }
        tiles = tiles.flat_map do |t|
          side = Tilings.side_of(t.points, outline, box)
          next [t] if side == :in || (side == :cut && i[:edges] == 'over')
          next [] if side == :out || i[:edges] == 'whole'

          pieces = Tilings.clip(t, outline).select { |p| Poly.area_2d(p) > size * size * 1e-6 }
          pieces.map { |p| Tilings::Tile.new(p, t.kind, Poly.centroid_2d(p), t.turn) }
        end
      end
      ctx.warn('No tile fits. Use a shorter side') if tiles.empty?
      { tiles: tiles.map { |t| MorePatterns.curve(frame, t.points) }, kinds: tiles.map(&:kind),
        planes: tiles.map { |t| frame.at(frame.point(*t.middle)).spin(t.turn) }, side: size, repeat_x: rx && rx * size, repeat_y: ry && ry * size }
    end
  end

  node 'star_pattern', 'Star pattern', category: 'Patterns',
       keywords: ['islamic', 'girih', 'mashrabiya', 'arabesque', 'polygons in contact', 'hankin', 'moroccan', 'zellige', 'jali', 'lattice screen', 'rosette', 'parakeet', 'geometric'],
       doc: 'Islamic star patterns: from the middle of every side of a tile two lines run inwards at an angle and meet the lines of the sides beside it. Works on any tiles that meet side to ' \
            'side: from Tiling, Hexagon grid without a gap, or Voronoi. Wire Openings into Plate with holes for a screen, or Lines into Pipe.' do
    input :tiles, :curve, access: :list, doc: 'Flat closed curves. In Tiling set Edges to over, and give the edge of the screen as Border here'
    input :angle, :number, default: 60, min: 1, max: 89, label: 'Contact angle', doc: 'Degrees between the lines and the side of the tile. Small gives blunt stars, large gives sharp ones'
    input :reach, :int, default: 1, min: 1, max: 4, doc: '1: a line stops at the line of the next side. 2 or more: it goes on to later ones, for richer stars in tiles with many sides'
    input :width, :number, default: 0, min: 0, label: 'Strip width', doc: 'Width of the material left between the openings'
    input :border, :curve, required: false, doc: 'Openings and lines are cut off at this flat closed curve'
    output :openings, :curve, access: :list, doc: 'The areas between the lines, made smaller by half the strip width on every side'
    output :stars, :int, access: :list, doc: 'For each opening the number of sides of the tile it is the star of, or 0 for the shapes between the stars'
    output :lines, :curve, access: :list, doc: 'The middle lines, joined where they run on into the next tile'
    compute do |i, ctx|
      tiles, frame = MorePatterns.outlines(i[:tiles], 'tiles')
      raise CricketError, "#{tiles.size} tiles are too many. Use at most 5000" if tiles.size > 5000

      net = StarLines.new(tiles, i[:angle].to_f, i[:reach])
      ctx.warn("#{net.bent} corners do not keep the angle, because their tiles are very flat or have unequal sides") if net.bent.positive?
      areas = net.areas
      strands = net.strands
      half = i[:width] / 2.0
      if half.positive?
        areas = areas.flat_map { |pts, n| MorePatterns.shrink(pts, half).map { |q| [q, n] } }
        ctx.warn('The strips are so wide that nothing is left open') if areas.empty?
      end
      if i[:border]
        size = Mesh.bounds_of(i[:border].points).then { |a, b| a.distance(b) }
        Fabrication.check_flat(i[:border], 'The border')
        border = MorePatterns.flat(i[:border], frame, size, 'border and tiles')
        box = Fabrication.box_of(border)
        areas = areas.flat_map { |pts, n| MorePatterns.trimmed(pts, border, box, half / 2).map { |q| [q, n] } }
        strands = strands.flat_map { |pts, shut| MorePatterns.inside(pts, shut, border) }
        ctx.warn('Nothing lies inside the border') if areas.empty? && strands.empty?
      end
      { openings: areas.map { |pts, _| MorePatterns.curve(frame, pts) }, stars: areas.map(&:last),
        lines: strands.map { |pts, shut| MorePatterns.curve(frame, pts, closed: shut) } }
    end
  end

  node 'line_rules', 'Line from rules', category: 'Patterns',
       keywords: ['l-system', 'lsystem', 'lindenmayer', 'fractal', 'space filling curve', 'space-filling', 'hilbert', 'gosper', 'dragon curve', 'koch', 'snowflake', 'peano', 'moore', 'sierpinski',
                  'turtle', 'rewriting', 'rabbit'],
       doc: 'One long line that fills an area by repeating a simple rule: Hilbert, Gosper, dragon, snowflake and others, or a rule of your own. Round its corners with Fillet curve, ' \
            'give it body with Pipe, or cut it out with Offset.' do
    input :plane, :plane, default: GROUND, doc: 'Lower left corner of the drawing'
    input :kind, :text, default: 'hilbert', options: LineRules::KINDS.keys + ['own rules']
    input :steps, :int, default: 4, min: 0, max: 20, doc: 'How often the rule is repeated. Every step makes the line several times longer'
    input :size, :number, default: 1000, min: 0.001, doc: 'Largest side of the whole drawing'
    input :start, :text, default: 'F+F+F+F', doc: 'For own rules: the text to begin with. F and G draw a line, f moves without drawing, + and - turn, | turns round, [ ] make a branch'
    input :rules, :text, default: 'F=F+F-F-FF+F+F-F', doc: 'For own rules: what each letter is replaced with. Several rules go with commas between them: X=F+Y, Y=F-X'
    input :angle, :number, default: 90, min: 0.01, max: 180, label: 'Turn', doc: 'For own rules: degrees for each + or -'
    output :curves, :curve, access: :list, doc: 'One line, or one for each branch'
    output :step, :number, doc: 'Length of one letter F. A third of it is a good radius for Fillet curve'
    output :length, :number, doc: 'Length of all lines together'
    compute do |i|
      start, rules, angle, way = LineRules::KINDS[i[:kind]] || [i[:start].delete(' '), i[:rules], i[:angle].to_f]
      lines = LineRules.draw(LineRules.grow(start, LineRules.read(rules), i[:steps]), angle, way || 0.0)
      raise CricketError, 'These rules draw nothing. F and G draw a line; use more steps, or put an F in the start' if lines.empty?

      x0, x1, y0, y1 = Fabrication.box_of(lines.flatten(1))
      wide = [x1 - x0, y1 - y0].max
      raise CricketError, 'This line goes back over itself without getting anywhere' if wide < 1e-6

      k = i[:size] / wide
      curves = lines.map do |l|
        shut = l.size > 3 && Math.hypot(l[0][0] - l[-1][0], l[0][1] - l[-1][1]) < 1e-6
        l = l[0...-1] if shut
        shut = true if i[:kind] == 'hilbert loop' && l.size > 3 # its ends lie one step apart
        MorePatterns.curve(i[:plane], l.map { |x, y| [(x - x0) * k, (y - y0) * k] }, closed: shut)
      end
      { curves: curves, step: k, length: curves.sum(&:length) }
    end
  end

  node 'maze', 'Maze', category: 'Patterns',
       keywords: ['labyrinth', 'puzzle', 'spanning tree', 'path', 'hedge', 'garden', 'walls'],
       doc: 'A maze in which every place can be reached. Made of squares, or of any cells that touch: from Tiling, Voronoi, Hexagon grid without a gap or Random subdivision. ' \
            'Wire Outlines and Holes into Slab for walls, or for a plate with the way cut out.' do
    input :plane, :plane, default: GROUND, doc: 'Lower left corner, for a maze of squares'
    input :columns, :int, default: 12, min: 1, max: 100
    input :rows, :int, default: 8, min: 1, max: 100
    input :size, :number, default: 1000, min: 0.001, doc: 'Side of a square'
    input :cells, :curve, access: :list, default: [], doc: 'Flat closed curves that touch, instead of the squares'
    input :width, :number, default: 100, min: 0.001, label: 'Wall thickness'
    input :winding, :number, default: 0.9, min: 0, max: 1, doc: '1: long winding ways. 0: many short dead ends'
    input :extra, :number, default: 0, min: 0, max: 1, label: 'Extra openings', doc: 'Share of the other walls that is opened too, so that there are several ways round. 0: exactly one way'
    input :gates, :bool, default: true, doc: 'An entrance and an exit, as far apart as they can be'
    input :seed, :int, default: 1
    output :outlines, :curve, access: :list, doc: 'Outside of the walls'
    output :holes, :curve, access: :grid, doc: 'A row for each outline. A row may be empty'
    output :walls, :curve, access: :list, doc: 'Middle lines of the walls'
    output :way, :curve, doc: 'The way from the entrance to the exit. Nothing without gates'
    compute do |i, ctx|
      if i[:cells].empty?
        s = i[:size].to_f
        frame = i[:plane]
        cells = Array.new(i[:rows]) { |r| Array.new(i[:columns]) { |c| [[c, r], [c + 1, r], [c + 1, r + 1], [c, r + 1]].map { |x, y| [x * s, y * s] } } }.flatten(1)
      else
        raise CricketError, "#{i[:cells].size} cells are too many. Use at most 10000" if i[:cells].size > 10_000

        cells, frame = MorePatterns.outlines(i[:cells], 'cells')
      end
      maze = Maze.new(cells, i[:seed], i[:winding].to_f, i[:extra].to_f, i[:width].to_f)
      if maze.parts > 1
        raise CricketError, 'The cells do not touch each other. Set the gap between them to 0' if maze.parts == cells.size

        ctx.warn("The cells form #{maze.parts} groups that do not touch, so not every place can be reached")
      end
      raise CricketError, 'The walls are so thick that they fill the whole maze. Use thinner walls or larger squares' if i[:width] >= maze.side * 2

      way = maze.way if i[:gates]
      walls = maze.walls
      { **MorePatterns.wall_outlines(maze, i[:width].to_f, frame),
        walls: Curve.join(walls.map { |w| MorePatterns.curve(frame, w, closed: false) }, 1e-6 + (1e-5 * Math.hypot(walls[0][0][0] - walls[0][1][0], walls[0][0][1] - walls[0][1][1]))),
        way: way && MorePatterns.curve(frame, way, closed: false) }
    end
  end

  module MorePatterns
    module_function

    # The area made smaller on every side. Quick where no side disappears.
    def shrink(pts, h)
      n = pts.size
      way = pts.each_index.map do |i|
        dx = pts[(i + 1) % n][0] - pts[i][0]
        dy = pts[(i + 1) % n][1] - pts[i][1]
        l = Math.hypot(dx, dy)
        [dx / l, dy / l]
      end
      hollow = false
      out = pts.each_index.map do |i|
        (ux, uy), (vx, vy) = way[i - 1], way[i]
        hollow ||= (ux * vy) - (uy * vx) < -1e-9
        k = h / [1 + (ux * vx) + (uy * vy), 1e-9].max
        [pts[i][0] - ((uy + vy) * k), pts[i][1] + ((ux + vx) * k)]
      end
      kept = out.each_index.all? { |i| a = out[i]; b = out[(i + 1) % n]; ((b[0] - a[0]) * way[i][0]) + ((b[1] - a[1]) * way[i][1]) > 1e-9 }
      return [out] if kept && (!hollow || apart?(pts, out, h))

      curve(Frame.new, pts).offsets(-h).map { |c| c.points.map { |p| [p.x, p.y] } }.map { |q| Poly.area_2d(q).negative? ? q.reverse : q }
    rescue CricketError
      []
    end

    # Do all new corners keep their distance from the old sides?
    def apart?(pts, out, h) = Poly.area_2d(out).positive? && out.all? { |x, y| Poly.inside_2d?(pts, x, y) && Poly.distance_2d(pts, x, y) > h * (1 - 1e-6) }

    def wall_outlines(maze, width, frame)
      done = maze.solids(width)
      if done.any?(&:nil?)
        # Walls too close together for their sides to be drawn one by one: unite them all.
        raise CricketError, 'The walls are almost as thick as the ways, which takes too long for a maze this large. Use thinner walls or fewer cells' if maze.walls.size > 3000

        bars = maze.walls.map do |(ax, ay), (bx, by)|
          l = Math.hypot(bx - ax, by - ay)
          ux = (bx - ax) / l * width / 2
          uy = (by - ay) / l * width / 2
          curve(Frame.new, [[ax - ux + uy, ay - uy - ux], [bx + ux + uy, by + uy - ux], [bx + ux - uy, by + uy + ux], [ax - ux - uy, ay - uy + ux]])
        end
        done = Fabrication.combine(bars, [], [], [], 'union').map { |o, hs| [o.points.map { |p| [p.x, p.y] }, hs.map { |h| h.points.map { |p| [p.x, p.y] } }] }
      end
      { outlines: done.map { |o, _| curve(frame, o) }, holes: done.map { |_, hs| hs.map { |h| curve(frame, h) } } }
    end
  end
end
