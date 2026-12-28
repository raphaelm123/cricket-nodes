# frozen_string_literal: true

module Cricket
  # Builders for closed meshes. Everything here returns outward-facing meshes with no gaps.
  module Solids
    RAD = Math::PI / 180
    BOX = [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]].freeze

    module_function

    def positive!(value, what)
      raise CricketError, "#{what} must be more than 0" unless value > 1e-6
    end

    # Corner points of a closed curve, without repeats.
    def outline(curve, what = 'The outline')
      raise CricketError, "#{what} must be a closed curve" unless curve.closed

      pts = Poly.clean_loop(curve.points)
      raise CricketError, "#{what} is too small to use" if pts.size < 3 || Poly.area_vector(pts).length < 1e-6

      pts
    end

    def box(frame, x0, x1, y0, y1, z0, z1)
      x0, x1 = x1, x0 if x1 < x0
      y0, y1 = y1, y0 if y1 < y0
      z0, z1 = z1, z0 if z1 < z0
      raise CricketError, 'The box has no thickness in one direction' if [x1 - x0, y1 - y0, z1 - z0].min < 1e-6

      pts = [z0, z1].flat_map { |z| [frame.point(x0, y0, z), frame.point(x1, y0, z), frame.point(x1, y1, z), frame.point(x0, y1, z)] }
      Mesh.new(pts, BOX)
    end

    # A flat loop as one face, or triangles when it is bent. Holes run the other way round.
    def cap(pts, idx, holes = [], hole_idx = [])
      if (holes.empty? && pts.size < 5) || Poly.flat?(holes.empty? ? pts : pts + holes.flatten(1))
        [[idx], hole_idx]
      else
        all = idx + hole_idx.flatten
        [Triangulate.loop3d(pts, holes).map { |t| t.map { |i| all[i] } }, []]
      end
    end

    # Straight-sided solid from an outline to its copy at `vec` (or to the given top loops).
    def prism(outer, holes, vec, soften: 0, top: nil, top_holes: nil)
      n = Poly.area_vector(outer)
      raise CricketError, 'The outline is flat along the extrude direction' if n.normalize.dot(vec.normalize).abs < 1e-4

      if n.dot(vec).negative?
        outer = outer.reverse
        top = top&.reverse
        n = -n
      end
      turned = holes.map { |h| Poly.area_vector(h).dot(n).positive? }
      holes = holes.each_with_index.map { |h, i| turned[i] ? h.reverse : h }
      top ||= outer.map { |p| p + vec }
      top_holes = top_holes ? top_holes.each_with_index.map { |h, i| turned[i] ? h.reverse : h } : holes.map { |h| h.map { |p| p + vec } }
      low = [outer, *holes]
      high = [top, *top_holes]
      verts = low.flatten(1) + high.flatten(1)
      total = verts.size / 2
      o = 0
      ids = low.map { |l| a = (o...(o + l.size)).to_a; o += l.size; a }
      faces = []
      face_holes = {}
      if (holes.empty? && outer.size < 5) || (Poly.flat?(low.flatten(1)) && Poly.flat?(high.flatten(1)))
        faces << ids[0].reverse << ids[0].map { |i| i + total }
        unless holes.empty?
          face_holes[0] = ids[1..].map(&:reverse)
          face_holes[1] = ids[1..].map { |l| l.map { |i| i + total } }
        end
      else
        # A bent outline: the same triangles on both ends, so the thickness stays even.
        tris = Triangulate.loop3d(low[0], low[1..])
        faces.concat(tris.map(&:reverse), tris.map { |t| t.map { |i| i + total } })
      end
      ids.each { |l| l.each_with_index { |b, i| a = l[i - 1]; faces << [a, b, b + total, a + total] } }
      Mesh.new(verts, faces, holes: face_holes, soften: soften)
    end

    # Moves every side of an outline by d (positive = outwards), keeping the number of corners.
    def push_sides(pts, d, normal)
      n = pts.size
      dirs = Array.new(n) { |i| (pts[(i + 1) % n] - pts[i]).normalize }
      outs = dirs.map { |v| v.cross(normal) }
      out = Array.new(n) do |i|
        na = outs[i - 1]
        nb = outs[i]
        k = 1 + na.dot(nb)
        k < 0.05 ? pts[i] + ((na + nb).normalize * d) : pts[i] + ((na + nb) * (d / k))
      end
      ok = Array.new(n) { |i| (out[(i + 1) % n] - out[i]).dot(dirs[i]) > 0 }.all?
      ok ? out : nil
    end

    def taper_loop(pts, d, normal)
      push_sides(pts, d, normal) or raise CricketError, 'The taper is too steep for this shape and height'
    end

    # Keeps the holes that lie fully inside the outline and clear of each other.
    # Returns [kept indices, number left out].
    def fitting_holes(outer, holes, frame)
      o = Poly.to_2d(outer, frame)
      hs = holes.map { |h| Poly.to_2d(h, frame) }
      boxes = hs.map { |h| [*h.map(&:first).minmax, *h.map(&:last).minmax] }
      ob = [*o.map(&:first).minmax, *o.map(&:last).minmax]
      kept = []
      hs.each_with_index do |h, i|
        x0, x1, y0, y1 = boxes[i]
        next if x0 <= ob[0] || x1 >= ob[1] || y0 <= ob[2] || y1 >= ob[3]
        next unless Poly.inside_2d?(o, *h[0]) && !near_crossing?(o, h, x0, x1, y0, y1)
        next if kept.any? do |k|
          a0, a1, b0, b1 = boxes[k]
          next false if a0 > x1 || a1 < x0 || b0 > y1 || b1 < y0

          Poly.inside_2d?(hs[k], *h[0]) || Poly.inside_2d?(h, *hs[k][0]) || Poly.crossing_2d?(hs[k], h)
        end

        kept << i
      end
      [kept, holes.size - kept.size]
    end

    # Does the loop h touch any side of `o` that comes near its box?
    def near_crossing?(o, h, x0, x1, y0, y1)
      a = o[-1]
      o.each do |b|
        far = (a[0] < x0 && b[0] < x0) || (a[0] > x1 && b[0] > x1) || (a[1] < y0 && b[1] < y0) || (a[1] > y1 && b[1] > y1)
        unless far
          c = h[-1]
          h.each do |d|
            return true if Poly.segments_cross?(a, b, c, d)

            c = d
          end
        end
        a = b
      end
      false
    end

    # Flat plate with openings. place: 0 = thickness grows along the normal, 0.5 = centred, 1 = behind.
    # Returns [mesh, number of holes left out].
    def plate(outer, holes, thickness, normal: nil, place: 0.0, soften: 0)
      n = (normal || Poly.area_vector(outer)).normalize
      n = -n if normal.nil? && n.z < -1e-6
      kept, dropped = holes.empty? ? [[], 0] : fitting_holes(outer, holes, Frame.from_normal(outer[0], n))
      vec = n * thickness
      shift = vec * -place
      move = ->(l) { place.zero? ? l : l.map { |p| p + shift } }
      [prism(move.(outer), kept.map { |i| move.(holes[i]) }, vec, soften: soften), dropped]
    end

    # Skin through a list of rings (each a list of points running anticlockwise about the direction
    # of travel). A ring of one point is a tip.
    def skin(rings, closed: false, caps: true, open_section: false, soften: 30)
      verts = []
      ids = rings.map do |r|
        o = verts.size
        verts.concat(r)
        (o...(o + r.size)).to_a
      end
      faces = []
      n = rings.map(&:size).max
      sides = open_section ? n - 1 : n
      m = rings.size
      (closed ? m : m - 1).times do |k|
        a = ids[k]
        b = ids[(k + 1) % m]
        single_a = a.size == 1
        single_b = b.size == 1
        next if single_a && single_b

        sides.times do |i|
          j = i + 1 == n ? 0 : i + 1
          faces << if single_a then [a[0], b[j], b[i]]
                   elsif single_b then [a[i], a[j], b[0]]
                   else [a[i], a[j], b[j], b[i]]
                   end
        end
      end
      if caps && !closed && !open_section
        faces.concat(cap(rings[0].reverse, ids[0].reverse).first) if rings[0].size > 1
        faces.concat(cap(rings[-1], ids[-1]).first) if rings[-1].size > 1
      end
      mesh = Mesh.new(verts, faces, soften: soften)
      (caps || closed) && !open_section && mesh.volume.negative? ? mesh.flip : mesh
    end

    # ---- along a path ------------------------------------------------------

    # Path points without repeats, with extra ones so that no gap is longer than 1/steps of the
    # whole and there is a point at each wanted position (0..1). Returns [points, positions].
    def path_points(curve, steps: 0, at: [])
      pts = Curve.distinct(curve.points, curve.closed, 1e-3)
      raise CricketError, 'The path needs at least 2 different points' if pts.size < 2
      raise CricketError, 'A closed path needs at least 3 different points' if curve.closed && pts.size < 3

      run = [0.0]
      count = curve.closed ? pts.size : pts.size - 1
      count.times { |i| run << (run[-1] + pts[i].distance(pts[(i + 1) % pts.size])) }
      total = run[-1]
      out = []
      ts = []
      count.times do |i|
        a = pts[i]
        b = pts[(i + 1) % pts.size]
        len = run[i + 1] - run[i]
        inner = at.map { |t| ((t * total) - run[i]) / len }.select { |f| f * len > total * 0.002 && (1 - f) * len > total * 0.002 }
        n = steps.zero? ? 1 : (len * steps / total - 1e-6).ceil
        inner.concat((1...n).map { |k| k / n.to_f }) if n > 1
        gap = [total * 1e-4, 1e-3].max / len
        last = -1.0
        [0.0, *inner.sort].each do |f|
          next if f - last < gap && f.positive?

          last = f
          out << a.lerp(b, f)
          ts << ((run[i] + (len * f)) / total)
        end
      end
      unless curve.closed
        out << pts[-1]
        ts << 1.0
      end
      [out, ts]
    end

    # Directions, mitre directions and stretch at every path point.
    def mitres(pts, closed)
      n = pts.size
      dirs = Array.new(closed ? n : n - 1) { |i| (pts[(i + 1) % n] - pts[i]).normalize }
      Array.new(n) do |i|
        d0 = closed || i.positive? ? dirs[i - 1] : dirs[0]
        d1 = closed || i < n - 1 ? dirs[i] : dirs[-1]
        s = d0 + d1
        half = s.length / 2
        next [d0, V3::O, 1.0] if half < 1e-3 || half > 1 - 1e-12

        [s.normalize, (d1 - d0).normalize, [1 / half, 5.0].min]
      end
    end

    # [x axis, y axis] of the profile at every point.
    def axes(mit, closed, ts, mode, up = V3::Z)
      side = lambda do |t|
        r = t.cross(up)
        r.length < 0.02 ? nil : r.normalize
      end
      if mode == 'level'
        last = mit.filter_map { |t,| side.(t) }.first
        return mit.map do |t,|
          r = side.(t) || last
          next plan_axes(t) unless r

          r = (r - (t * r.dot(t))).normalize
          last = r
          [r, r.cross(t)]
        end
      end

      t0 = mit[0][0]
      r = side.(t0)
      x, y = r ? [r, r.cross(t0)] : plan_axes(t0)
      turn = lambda do |v, a, b|
        k = 1 + a.dot(b)
        k < 1e-6 ? v : v - ((a + b) * (v.dot(b) / k))
      end
      out = [[x, y]]
      (1...mit.size).each do |i|
        a = mit[i - 1][0]
        b = mit[i][0]
        x = turn.(x, a, b)
        x = (x - (b * x.dot(b))).normalize
        y = turn.(y, a, b)
        y = (y - (b * y.dot(b)) - (x * y.dot(x))).normalize
        out << [x, y]
      end
      return out unless closed

      # Spread the leftover turn over the loop, so the end meets the start.
      xe = turn.(x, mit[-1][0], t0)
      off = Math.atan2(xe.dot(out[0][1]), xe.dot(out[0][0]))
      out.each_with_index.map do |(ax, ay), i|
        a = -off * ts[i]
        c = Math.cos(a)
        s = Math.sin(a)
        [(ax * c) + (ay * s), (ay * c) - (ax * s)]
      end
    end

    # On a vertical path the profile keeps its plan position.
    def plan_axes(t)
      x = (V3::X - (t * t.x)).normalize
      y = V3::Y - (t * t.y)
      [x, (y - (x * y.dot(x))).normalize]
    end

    # The profile [[x, y]] placed at every path point. turns (degrees) and scales have one entry per point.
    def rings(pts, closed, ts, profile, mode: 'smooth', turns: nil, scales: nil, up: V3::Z)
      mit = mitres(pts, closed)
      ax = axes(mit, closed, ts, mode, up)
      pts.each_index.map do |i|
        _, m, stretch = mit[i]
        x, y = ax[i]
        if turns && !turns[i].zero?
          c = Math.cos(turns[i] * RAD)
          s = Math.sin(turns[i] * RAD)
          x, y = (x * c) + (y * s), (y * c) - (x * s)
        end
        k = scales ? scales[i] : 1.0
        next [pts[i]] if k.abs < 1e-6

        grow = stretch - 1
        # Straight to numbers: this runs for every corner of every ring.
        mx = x.dot(m) * grow
        my = y.dot(m) * grow
        ux = (x.x + (m.x * mx)) * k
        uy = (x.y + (m.y * mx)) * k
        uz = (x.z + (m.z * mx)) * k
        vx = (y.x + (m.x * my)) * k
        vy = (y.y + (m.y * my)) * k
        vz = (y.z + (m.z * my)) * k
        o = pts[i]
        profile.map { |a, b| V3.new(o.x + (ux * a) + (vx * b), o.y + (uy * a) + (vy * b), o.z + (uz * a) + (vz * b)) }
      end
    end

    def spread(list, t)
      return list[0].to_f if list.size == 1

      x = t * (list.size - 1)
      i = [x.floor, list.size - 2].min
      list[i] + ((list[i + 1] - list[i]) * (x - i))
    end

    def unit_circle(n) = Array.new(n) { |i| a = 2 * Math::PI * i / n; [Math.cos(a), Math.sin(a)] }

    # Round pipe. radii are spread evenly along the curve. ends: 'flat', 'round' or 'open'.
    # notes: gets a line of text when there is no room for a corner.
    def pipe(curve, radii, sides, ends: 'flat', corners: 'square', notes: [])
      raise CricketError, 'The pipe radius cannot be negative' if radii.any?(&:negative?)

      big = radii.max
      positive!(big, 'The pipe radius')
      curve = curve.fillet(big * 1.5, 15.0) if corners == 'round' && !curve.smooth
      wanted = radii.size > 1 ? (0...radii.size).map { |i| i / (radii.size - 1.0) } : []
      pts, ts = path_points(curve, at: wanted)
      rs = ts.map { |t| spread(radii, t) }
      last = rs.size - 1
      rs = rs.each_with_index.map { |r, i| r < big * 1e-3 && (curve.closed || (i.positive? && i < last)) ? big * 1e-3 : r }
      circle = unit_circle(sides)
      rs = rs.map { |r| r < big * 1e-4 ? 0.0 : r }
      tight = Bends.tight?(pts, curve.closed, mitres(pts, curve.closed), rs)
      out, same, bad = tight ? Bends.rings(pts, curve.closed, ts, rs, circle) : [rings(pts, curve.closed, ts, circle, scales: rs), {}, []]
      notes << Bends.advice(pts, curve.closed, ts, rs, bad) if bad.any?
      first = []
      if ends == 'round' && !curve.closed
        first = dome(out[0], pts[0], (pts[0] - pts[1]).normalize, rs[0], sides)
        final = dome(out[-1], pts[-1], (pts[-1] - pts[-2]).normalize, rs[-1], sides)
        out = first.reverse + out + final
      end
      mesh = skin(out, closed: curve.closed, caps: ends != 'open')
      same.empty? ? mesh : Bends.joined(mesh, out, same, first.size)
    end

    # Rings that close a pipe with half a ball.
    def dome(ring, centre, dir, radius, sides)
      return [] if ring.size == 1

      steps = [(sides / 4.0).round, 2].max
      (1...steps).map do |k|
        a = k * Math::PI / 2 / steps
        ring.map { |p| centre + ((p - centre) * Math.cos(a)) + (dir * (radius * Math.sin(a))) }
      end << [centre + (dir * radius)]
    end

    # Any profile (drawn on the XY plane) along a path.
    def sweep(profile, path, mode: 'level', twist: 0.0, scales: [1.0], caps: true, up: V3::Z)
      shape = profile.closed ? Poly.clean_loop(profile.points) : Curve.distinct(profile.points, false, 1e-3)
      raise CricketError, 'The profile is too small to sweep' if shape.size < (profile.closed ? 3 : 2)
      raise CricketError, 'The scale cannot be negative' if scales.any?(&:negative?)

      flat = shape.map { |p| [p.x, p.y] }
      if profile.closed
        a = Poly.area_2d(flat)
        raise CricketError, 'Draw the profile on the XY plane (seen from above)' if a.abs < 1e-6

        flat.reverse! if a.negative?
      end
      steps = twist.zero? ? 0 : [(twist.abs / Finer.turn(7.5)).ceil, 400].min
      pts, ts = path_points(path, steps: steps, at: scales.size > 1 ? (0...scales.size).map { |i| i / (scales.size - 1.0) } : [])
      if path.closed && !twist.zero? && !(twist % 360).zero?
        raise CricketError, 'On a closed path the twist must be a whole number of turns (360, 720...)'
      end

      ks = ts.map { |t| spread(scales, t) }
      ks = ks.each_with_index.map { |k, i| k < 1e-3 && (path.closed || (i.positive? && i < ks.size - 1)) ? 1e-3 : k }
      ks = nil if ks.all? { |k| k == 1.0 }
      out = rings(pts, path.closed, ts, flat, mode: mode, scales: ks, up: up, turns: twist.zero? ? nil : ts.map { |t| twist * t })
      skin(out, closed: path.closed, caps: caps, open_section: !profile.closed, soften: profile.smooth || path.smooth || !twist.zero? ? 30 : 0)
    end

    # Straight rectangular bar.
    def beam(a, b, width, height, up = V3::Z)
      positive!(width, 'The width')
      positive!(height, 'The height')
      d = b - a
      raise CricketError, 'The two ends of the beam are in the same place' if d.length < 1e-3

      t = d.normalize
      x = t.cross(up)
      x = t.cross(V3::Y) if x.length < 1e-3
      x = x.normalize
      f = Frame.new(a, x, t)
      # Frame z is x cross t: turn it so the height still points up.
      box(f, -width / 2.0, width / 2.0, 0, d.length, -height / 2.0, height / 2.0)
    end

    def ball(centre, radius, sides)
      n = [(sides / 2.0).round, 2].max
      circle = unit_circle(sides)
      rings = (0..n).map do |k|
        a = (k * Math::PI / n) - (Math::PI / 2)
        next [centre + V3.new(0, 0, k.zero? ? -radius : radius)] if k.zero? || k == n

        r = radius * Math.cos(a)
        z = radius * Math.sin(a)
        circle.map { |x, y| centre + V3.new(x * r, y * r, z) }
      end
      skin(rings, soften: sides > 11 ? 40 : 0)
    end

    # Icosahedron with every side split into `detail` parts, pushed out to a ball.
    def geodesic(centre, radius, detail, dome)
      ico = [[0, 0, 1]] # turned so that one corner points straight up
      z = 1 / Math.sqrt(5)
      r = 2 * z
      5.times { |i| a = i * 2 * Math::PI / 5; ico << [r * Math.cos(a), r * Math.sin(a), z] }
      5.times { |i| a = (i + 0.5) * 2 * Math::PI / 5; ico << [r * Math.cos(a), r * Math.sin(a), -z] }
      ico << [0, 0, -1]
      ico = ico.map { |p| V3.new(*p) }
      faces = (0...5).flat_map do |i|
        j = (i + 1) % 5
        [[0, 1 + i, 1 + j], [1 + i, 6 + i, 1 + j], [1 + j, 6 + i, 6 + j], [11, 6 + j, 6 + i]]
      end
      raise CricketError, 'Too many faces. Use less detail' if detail > 40

      verts = []
      out = []
      d = detail.to_f
      faces.each do |a, b, c|
        pa = ico[a]
        pb = ico[b]
        pc = ico[c]
        id = {}
        (0..detail).each do |u|
          (0..(detail - u)).each do |v|
            id[[u, v]] = verts.size
            verts << (pa + ((pb - pa) * (u / d)) + ((pc - pa) * (v / d))).normalize
          end
        end
        detail.times do |u|
          (detail - u).times do |v|
            out << [id[[u, v]], id[[u + 1, v]], id[[u, v + 1]]]
            out << [id[[u + 1, v]], id[[u + 1, v + 1]], id[[u, v + 1]]] if u + v < detail - 1
          end
        end
      end
      out = out.select { |f| f.sum { |i| verts[i].z } > -1e-6 } if dome
      Mesh.new(verts.map { |p| centre + (p * radius) }, out).compact.weld(radius * 1e-5)
    end

    # Many bars as one mesh.
    def struts(lines, radii, ends, sides, joints)
      raise CricketError, 'Each strut needs two points' if lines.any? { |c| c.points.size < 2 }

      circle = unit_circle(sides)
      verts = []
      faces = []
      others = []
      balls = {}
      lines.each_with_index do |c, i|
        r = (radii.size == 1 ? radii[0] : radii[i]).to_f
        e = (ends.size == 1 ? ends[0] : ends[i]).to_f
        if joints.positive? && !c.closed
          [[c.points[0], r], [c.points[-1], e]].each do |p, k|
            key = [(p.x * 20).round, (p.y * 20).round, (p.z * 20).round]
            balls[key] = [p, k] if balls[key].nil? || balls[key][1] < k
          end
        end
        if c.closed || c.points.size > 2
          others << pipe(c, r == e ? [r] : [r, e], sides)
          next
        end
        a, b = c.points
        d = b - a
        next if d.length < 1e-2

        t = d.normalize
        x = t.perpendicular
        y = t.cross(x)
        o = verts.size
        tip = e < r * 1e-3
        circle.each { |p, q| verts << V3.new(a.x + (((x.x * p) + (y.x * q)) * r), a.y + (((x.y * p) + (y.y * q)) * r), a.z + (((x.z * p) + (y.z * q)) * r)) }
        if tip
          verts << b
          sides.times { |k| faces << [o + k, o + ((k + 1) % sides), o + sides] }
        else
          circle.each { |p, q| verts << V3.new(b.x + (((x.x * p) + (y.x * q)) * e), b.y + (((x.y * p) + (y.y * q)) * e), b.z + (((x.z * p) + (y.z * q)) * e)) }
          sides.times { |k| j = (k + 1) % sides; faces << [o + k, o + j, o + j + sides, o + k + sides] }
          faces << (0...sides).map { |k| o + sides + k }
        end
        faces << (0...sides).map { |k| o + sides - 1 - k }
      end
      round = sides > 6 ? 360.0 / sides + 1 : 0
      others.unshift(Mesh.new(verts, faces, soften: round)) unless faces.empty?
      balls.each_value { |p, k| others << ball(p, k * joints, [sides, 6].max) if k * joints > 1e-2 }
      raise CricketError, 'The lines have no length' if others.empty?

      Mesh.join(others)
    end

    # ---- through sections ----------------------------------------------------

    # Gives every curve the same number of points, matching directions, seams and corners.
    def match(curves)
      raise CricketError, 'Give at least 2 curves' if curves.size < 2

      closed = curves.first.closed
      raise CricketError, 'Use only closed curves or only open curves, not a mixture' unless curves.all? { |c| c.closed == closed }

      curves = curves.map(&:clean)
      low = closed ? 3 : 2
      raise CricketError, 'One of the curves is too small to use' if curves.any? { |c| c.points.size < low }

      same = curves.map { |c| c.points.size }.uniq.size == 1
      placed = [[curves[0], 0.0]]
      curves[1..].each { |c| placed << (closed ? turn_to(placed[-1], c, same) : face(placed[-1][0], c)) }
      if same
        return placed.map do |c, t|
          next c.points if t.zero?

          ls = c.lengths
          c.points.rotate(ls.index { |l| (l / ls[-1] - t).abs < 1e-9 } || 0)
        end
      end
      if curves.all?(&:smooth)
        n = [curves.map { |c| c.points.size }.max, 24].max
        ts = closed ? (0...n).map { |i| i / n.to_f } : (0...n).map { |i| i / (n - 1.0) }
        return placed.map { |c, s| ts.map { |t| c.at((t + s) % (closed ? 1.0 : 2.0)) } }
      end
      # Mixed shapes: use every curve's own corners on all of them.
      marks = placed.map do |c, s|
        ls = c.lengths
        list = c.points.each_index.map { |i| ((ls[i] / ls[-1]) - s) % (closed ? 1.0 : 2.0) }
        closed ? list.map { |t| t > 1 - 1e-6 ? 0.0 : t } : list
      end
      ts = [0.0]
      marks.flatten.sort.each { |t| ts << t if t - ts[-1] > 2e-3 }
      ts.pop while closed && ts[-1] > 1 - 2e-3
      ts[-1] = 1.0 unless closed
      placed.each_with_index.map do |(c, s), k|
        pool = marks[k].sort
        ts.map do |t|
          near = pool.bsearch { |m| m >= t - 2e-3 }
          near = t unless near && (near - t).abs <= 2e-3
          near = t if t.zero? || (!closed && t == 1.0)
          c.at(closed ? (near + s) % 1.0 : near)
        end
      end
    end

    # An open curve, turned round if that brings it closer to the one before.
    def face(before, c)
      a = before.points
      b = c.points
      straight = a[0].distance(b[0]) + a[-1].distance(b[-1])
      crossed = a[0].distance(b[-1]) + a[-1].distance(b[0])
      [crossed < straight - 1e-9 ? c.reverse : c, 0.0]
    end

    SEAM = 240

    # SEAM evenly spaced points round a closed loop of straight sides.
    def round_table(pts)
      run = [0.0]
      pts.each_with_index { |p, i| run << (run[-1] + p.distance(pts[(i + 1) % pts.size])) }
      total = run[-1]
      i = 0
      Array.new(SEAM) do |k|
        want = total * k / SEAM
        i += 1 while run[i + 1] < want
        pts[i].lerp(pts[(i + 1) % pts.size], (want - run[i]) / [run[i + 1] - run[i], 1e-12].max)
      end
    end

    # A closed curve, turned round if needed, and the place on it that sits best opposite the
    # start of the one before.
    def turn_to(placed, c, corners_only)
      prev, shift = placed
      return turn_corners(prev, shift, c) if corners_only && c.points.size <= 24

      o = shift * SEAM
      ref = round_table(prev.points)
      ref = (0...24).map { |i| ref[(o + (i * 10)).round % SEAM] }
      mid = Poly.average(ref)
      ref = ref.map { |p| p - mid }
      size = Math.sqrt(ref.sum(&:length2) / 24)
      best = nil
      [c, c.reverse].each do |k|
        dots = round_table(k.points)
        m = Poly.average(dots)
        dots = dots.map { |p| p - m }
        fit = size / Math.sqrt([dots.sum(&:length2) / SEAM, 1e-12].max)
        ls = k.lengths
        spots = ls[0...-1].map { |l| l / ls[-1] }
        spots = spots.select.with_index { |_, i| (i % ((spots.size / 120) + 1)).zero? } unless corners_only
        spots += (0...48).map { |i| i / 48.0 } if !corners_only && spots.size < 24
        spots.each do |s|
          o = s * SEAM
          cost = 0.0
          24.times do |i|
            q = dots[(o + (i * 10)).round % SEAM]
            r = ref[i]
            dx = (q.x * fit) - r.x
            dy = (q.y * fit) - r.y
            dz = (q.z * fit) - r.z
            cost += (dx * dx) + (dy * dy) + (dz * dz)
            break if best && cost > best[0]
          end
          best = [cost, k, s] if best.nil? || cost < best[0] - (size * size * 1e-6)
        end
      end
      [best[1], best[2]]
    end

    # The same for two curves with equally few corners: corner goes to corner, which is much quicker.
    def turn_corners(prev, shift, c)
      n = c.points.size
      ls = prev.lengths
      from = shift.zero? ? 0 : ls.index { |l| (l / ls[-1] - shift).abs < 1e-9 } || 0
      mid = Poly.average(prev.points)
      ref = prev.points.rotate(from).map { |p| p - mid }
      size = ref.sum(&:length2)
      best = nil
      [c, c.reverse].each do |k|
        m = Poly.average(k.points)
        dots = k.points.map { |p| p - m }
        fit = Math.sqrt(size / [dots.sum(&:length2), 1e-12].max)
        n.times do |s|
          cost = 0.0
          n.times { |i| cost += ((dots[(s + i) % n] * fit) - ref[i]).length2 }
          best = [cost, k, s] if best.nil? || cost < best[0] - (size * 1e-6)
        end
      end
      ls = best[1].lengths
      [best[1], ls[best[2]] / ls[-1]]
    end

    # Extra rows between the given ones, curving smoothly through them.
    def smooth_rows(rows, detail, closed)
      return rows if rows.size < 3

      s = Surface.new(rows, closed_v: closed)
      n = (closed ? rows.size : rows.size - 1) * detail
      us = (0...rows[0].size).map { |i| i / (rows[0].size - 1.0) }
      s.grid(us, s.steps_v(n))
    end

    # ---- turned round an axis --------------------------------------------------

    def revolve(profile, origin, axis, angle, sides, fill: true)
      raise CricketError, 'The angle must not be 0' if angle.abs < 1e-6
      raise CricketError, 'The axis has no direction' if axis.zero?

      ax = axis.normalize
      pts = profile.closed ? Poly.clean_loop(profile.points) : Curve.distinct(profile.points, false, 1e-3)
      foot = ->(p) { origin + (ax * (p - origin).dot(ax)) }
      out = pts.map { |p| p - foot.(p) }
      wide = out.max_by(&:length2)
      raise CricketError, 'The profile lies on the axis' if wide.length < 1e-3
      raise CricketError, 'The profile must stay on one side of the axis' if out.any? { |r| r.dot(wide) < -1e-3 * wide.length }

      pts = pts.each_with_index.map { |p, i| out[i].length < 0.03 ? foot.(p) : p }
      on = ->(p) { p.distance(foot.(p)) < 1e-6 }
      solid = profile.closed || fill
      if !profile.closed && fill
        pts.unshift(foot.(pts[0])) unless on.(pts[0])
        pts.push(foot.(pts[-1])) unless on.(pts[-1])
        raise CricketError, 'The profile has no area to turn' if Poly.area_vector(pts).length < 1e-6
      end
      full = angle.abs >= 360 - 1e-6
      steps = [(sides * [angle.abs, 360].min / 360.0).ceil, full ? 3 : 1].max
      count = full ? steps : steps + 1
      verts = []
      fixed = pts.map(&on)
      ids = Array.new(count) { [] }
      count.times do |k|
        a = (full ? 360.0 * (angle <=> 0) : angle) * k / steps
        pts.each_with_index do |p, i|
          if fixed[i] && k.positive?
            ids[k] << ids[0][i]
            next
          end
          ids[k] << verts.size
          verts << (k.zero? || fixed[i] ? p : origin + (p - origin).rotate(ax, a))
        end
      end
      faces = []
      n = pts.size
      sidesn = solid ? n : n - 1
      steps.times do |k|
        a = ids[k]
        b = ids[(k + 1) % count]
        sidesn.times do |i|
          j = (i + 1) % n
          f = Mesh.tidy_loop([a[i], b[i], b[j], a[j]])
          faces << f if f.size > 2
        end
      end
      if solid && !full
        faces.concat(cap(pts, ids[0]).first)
        faces.concat(cap(pts.each_index.map { |i| verts[ids[-1][i]] }.reverse, ids[-1].reverse).first)
      end
      m = Mesh.new(verts, faces, soften: 30)
      solid && m.volume.negative? ? m.flip : m
    end

    # ---- skins with thickness ----------------------------------------------------

    # Gives a sheet thickness. low..high = how far the two faces lie from it, along its normals.
    def thicken(mesh, low, high)
      raise CricketError, 'The thickness must not be 0' if (high - low).abs < 1e-6

      low, high = high, low if low > high
      m = split_pinches(mesh.weld(0.01))
      edges = m.half_edges or raise CricketError, 'Some faces share an edge the wrong way round, so this mesh cannot be thickened'
      raise CricketError, 'There are no faces to thicken' if m.faces.empty?

      push = corner_push(m)
      top = m.verts.each_with_index.map { |p, i| p + (push[i] * high) }
      bottom = m.verts.each_with_index.map { |p, i| p + (push[i] * low) }
      both = [top, bottom]
      bad = m.faces.each_index.select do |f|
        (m.faces[f].size > 4 || m.holes[f]) && both.any? { |vs| !Poly.flat?(m.loops(f).flat_map { |l| l.map { |i| vs[i] } }) }
      end
      faces = []
      holes = {}
      m.faces.each_with_index do |f, i|
        if bad.include?(i)
          faces.concat(m.face_triangles(f, m.holes[i]))
        else
          holes[faces.size] = m.holes[i] if m.holes[i]
          faces << f
        end
      end
      n = m.verts.size
      count = faces.size
      under = faces.map { |f| f.reverse.map { |i| i + n } }
      holes.keys.each { |k| holes[k + count] = holes[k].map { |l| l.reverse.map { |i| i + n } } }
      walls = edges.keys.filter_map do |k|
        a, b = k.divmod(n)
        [b, a, a + n, b + n] unless edges.key?((b * n) + a)
      end
      Mesh.new(top + bottom, faces + under + walls, holes: holes, soften: mesh.soften, color: mesh.color)
    end

    # How far each point moves so that its faces move by 1.
    def corner_push(m)
      normals = m.vertex_normals
      sum = Array.new(m.verts.size, 0.0)
      count = Array.new(m.verts.size, 0)
      m.faces.each_index do |f|
        fn = m.face_normal(f)
        m.loops(f).each do |l|
          l.each do |i|
            sum[i] += fn.dot(normals[i])
            count[i] += 1
          end
        end
      end
      normals.each_with_index.map { |n, i| count[i].zero? ? n : n / [sum[i] / count[i], 0.4].max }
    end

    # Where faces touch only at a point, each group gets its own copy of it.
    def split_pinches(m)
      n = m.verts.size
      edges = {}
      m.faces.each_index { |f| m.loops(f).each { |l| l.each_with_index { |b, i| edges[(l[i - 1] * n) + b] = f } } }
      open_at = Hash.new(0)
      edges.each_key { |k| a, b = k.divmod(n); open_at[a] += 1 unless edges.key?((b * n) + a) }
      pinched = open_at.select { |_, c| c > 1 }.keys
      return m if pinched.empty?

      verts = m.verts.dup
      faces = m.faces.map(&:dup)
      holes = m.holes.transform_values { |ls| ls.map(&:dup) }
      pinched.each do |v|
        corners = [] # [loop, position, index before, index after]
        faces.each_index { |f| [faces[f], *holes[f]].each { |l| l.each_with_index { |x, i| corners << [l, i, l[i - 1], l[(i + 1) % l.size]] if x == v } } }
        first = true
        until corners.empty?
          group = [corners.shift]
          while (k = corners.index { |c| group.any? { |g| g[2] == c[3] || g[3] == c[2] } })
            group << corners.delete_at(k)
          end
          unless first
            group.each { |l, i,| l[i] = verts.size }
            verts << m.verts[v]
          end
          first = false
        end
      end
      m.rebuild(verts, faces, holes)
    end

    # ---- wrapped round points ------------------------------------------------------

    def hull(points)
      lo, hi = Mesh.bounds_of(points)
      size = lo.distance(hi)
      raise CricketError, 'A hull needs at least 4 points that are not all in one plane' if points.size < 4 || size < 1e-6

      eps = size * 1e-9
      pts = Mesh.new(points, [(0...points.size).to_a]).weld([size * 1e-6, 1e-3].max).verts
      a = pts.each_index.min_by { |i| pts[i].x + (pts[i].y * 1e-3) + (pts[i].z * 1e-6) }
      b = pts.each_index.max_by { |i| pts[i].distance(pts[a]) }
      ab = (pts[b] - pts[a]).normalize
      c = pts.each_index.max_by { |i| ab.cross(pts[i] - pts[a]).length2 }
      nrm = ab.cross(pts[c] - pts[a])
      flat = nrm.length < size * 1e-6
      nrm = nrm.normalize
      d = pts.each_index.max_by { |i| (pts[i] - pts[a]).dot(nrm).abs }
      raise CricketError, 'The points all lie in one plane, so there is no solid hull' if flat || (pts[d] - pts[a]).dot(nrm).abs < size * 1e-6

      b, c = c, b if (pts[d] - pts[a]).dot(nrm).positive?
      make = lambda do |i, j, k|
        n = (pts[j] - pts[i]).cross(pts[k] - pts[i]).normalize
        [i, j, k, n.x, n.y, n.z, n.dot(pts[i])]
      end
      faces = [make.(a, b, c), make.(a, d, b), make.(b, d, c), make.(c, d, a)]
      count = pts.size
      pts.each_with_index do |p, i|
        next if i == a || i == b || i == c || i == d

        x = p.x
        y = p.y
        z = p.z
        seen, kept = faces.partition { |f| (f[3] * x) + (f[4] * y) + (f[5] * z) - f[6] > eps }
        next if seen.empty?

        rim = {}
        seen.each do |q, r, s,|
          rim[(q * count) + r] = true
          rim[(r * count) + s] = true
          rim[(s * count) + q] = true
        end
        rim.each_key do |k|
          q, r = k.divmod(count)
          kept << make.(q, r, i) unless rim.key?((r * count) + q)
        end
        faces = kept
      end
      merge_flat(Mesh.new(pts, faces.map { |f| f[0, 3] })).compact
    end

    # Joins neighbouring faces that lie in one plane.
    def merge_flat(m, tol = Poly::FLAT)
      n = m.verts.size
      edges = m.half_edges or return m
      done = Array.new(m.faces.size)
      faces = []
      m.faces.each_index do |f|
        next if done[f]

        normal = m.face_normal(f)
        d = normal.dot(m.verts[m.faces[f][0]])
        group = [f]
        done[f] = true
        group.each do |g|
          l = m.faces[g]
          l.each_with_index do |b, i|
            o = edges[(b * n) + l[i - 1]]
            next if o.nil? || done[o] || m.face_normal(o).dot(normal) < 0.9999
            next unless m.faces[o].all? { |v| (m.verts[v].dot(normal) - d).abs <= tol / 2 }

            done[o] = true
            group << o
          end
        end
        faces << (group.size == 1 ? m.faces[f] : rim_of(m, group) || group.map { |g| m.faces[g] })
      end
      faces = faces.flat_map { |f| f[0].is_a?(Array) ? f : [f] }
      uses = Hash.new(0)
      faces.each { |f| f.each { |v| uses[v] += 1 } }
      m.rebuild(m.verts, faces.map { |f| f.reject { |v| uses[v] == 2 } })
    end

    def rim_of(m, group)
      nxt = {}
      group.each { |g| l = m.faces[g]; l.each_with_index { |b, i| nxt[[l[i - 1], b]] = true } }
      follow = {}
      nxt.each_key do |a, b|
        next if nxt.key?([b, a])
        return nil if follow.key?(a)

        follow[a] = b
      end
      out = [follow.keys.first]
      out << follow[out[-1]] while follow[out[-1]] != out[0] && out.size <= follow.size
      out.size == follow.size ? out : nil
    end

    # ---- frames from panels ----------------------------------------------------------

    # Shrinks a loop towards its middle. amount 0..1; even = same width all round.
    def shrink(pts, amount, normal, even)
      c = Poly.centroid(pts)
      (even && shrink_even(pts, c, amount, normal)) || pts.map { |p| c + ((p - c) * amount) }
    end

    # nil when a side would vanish. Plain numbers, as this runs for every panel of a facade.
    def shrink_even(pts, c, amount, normal)
      nx = normal.x
      ny = normal.y
      nz = normal.z
      n = pts.size
      room = Float::INFINITY
      sides = Array.new(n) do |i|
        a = pts[i]
        b = pts[i + 1 == n ? 0 : i + 1]
        x = b.x - a.x
        y = b.y - a.y
        z = b.z - a.z
        ox = (y * nz) - (z * ny)
        oy = (z * nx) - (x * nz)
        oz = (x * ny) - (y * nx)
        l = Math.sqrt((ox * ox) + (oy * oy) + (oz * oz))
        return nil if l < 1e-9

        ox /= l
        oy /= l
        oz /= l
        d = (((a.x - c.x) * ox) + ((a.y - c.y) * oy) + ((a.z - c.z) * oz)).abs
        room = d if d < room
        [ox, oy, oz, x, y, z]
      end
      d = -room * (1 - amount)
      out = Array.new(n) do |i|
        ax, ay, az, = sides[i - 1]
        bx, by, bz, = sides[i]
        k = 1 + (ax * bx) + (ay * by) + (az * bz)
        return nil if k < 0.05

        k = d / k
        p = pts[i]
        V3.new(p.x + ((ax + bx) * k), p.y + ((ay + by) * k), p.z + ((az + bz) * k))
      end
      n.times do |i|
        a = out[i]
        b = out[i + 1 == n ? 0 : i + 1]
        _, _, _, x, y, z = sides[i]
        return nil if ((b.x - a.x) * x) + ((b.y - a.y) * y) + ((b.z - a.z) * z) <= 0
      end
      out
    end

    # A ring of material between two loops with matching corners.
    def ring_plate(outer, inner, low, high)
      n = outer.size
      both = outer + inner
      verts = both.map { |p| p + low }.concat(both.map { |p| p + high })
      faces = []
      n.times do |i|
        j = (i + 1) % n
        faces << [i, i + n, j + n, j] << [i + (2 * n), j + (2 * n), j + (3 * n), i + (3 * n)]
        faces << [i, j, j + (2 * n), i + (2 * n)] << [j + n, i + n, i + (3 * n), j + (3 * n)]
      end
      Mesh.new(verts, faces)
    end

    # ---- ribs ---------------------------------------------------------------------------

    # Evenly spaced plane positions across the extent of `verts` along `dir`.
    # Either a spacing or a count. margin keeps the end planes inside the shape.
    def levels(verts, dir, spacing: nil, count: nil, margin: 0.0)
      lo, hi = verts.map { |p| p.dot(dir) }.minmax
      lo += margin
      hi -= margin
      return [(lo + hi) / 2] if hi - lo < 1e-6

      if count
        return [(lo + hi) / 2] if count == 1

        return (0...count).map { |i| lo + ((hi - lo) * i / (count - 1.0)) }
      end
      n = (((hi - lo) / spacing) + 1e-6).floor
      raise CricketError, 'That spacing makes more than 2000 slices' if n > 2000

      first = lo + ((hi - lo - (n * spacing)) / 2)
      (0..n).map { |i| first + (i * spacing) }
    end

    # Flat outlines where a plane cuts the mesh: [[outer, [holes]], ...]. An open skin gives a band
    # `depth` deep below the cut line.
    def rib_outlines(mesh, tris, dir, at, depth, down)
      found = Section.cut(mesh, dir * at, dir, tris)
      return found.reject(&:closed).filter_map { |c| band(c.points, down * depth) } if found.any? { |c| !c.closed }

      outer, inner = found.partition { |c| Poly.area_vector(c.points).dot(dir).positive? }
      fr = Frame.from_normal(V3::O, dir)
      flat = outer.map { |c| Poly.to_2d(c.points, fr) }
      groups = outer.map { |c| [c.points, []] }
      inner.each do |h|
        x, y = Poly.to_2d(h.points, fr)[0]
        i = flat.each_index.select { |k| Poly.inside_2d?(flat[k], x, y) }.min_by { |k| Poly.area_2d(flat[k]).abs }
        groups[i][1] << h.points if i
      end
      groups
    end

    def band(pts, down)
      loop_ = Poly.clean_loop(pts + pts.reverse.map { |p| p + down })
      loop_.size < 3 || Poly.area_vector(loop_).length < 1e-3 ? nil : [loop_, []]
    end

    # Cuts a slot into an outline [[x, z]] at x = at, from the middle of the material to its top
    # (top: true) or bottom. Returns the new outline, or nil when the slot does not fit.
    def slot(poly, at, width, top)
      a = at - (width / 2.0)
      b = at + (width / 2.0)
      ys_a = heights(poly, a)
      ys_b = heights(poly, b)
      ys = heights(poly, at)
      return nil if ys.size != 2 || ys_a.size != 2 || ys_b.size != 2

      mid = (ys[0][0] + ys[1][0]) / 2
      k = top ? 1 : 0
      ya, ia = ys_a[k]
      yb, ib = ys_b[k]
      return nil if top ? [ya, yb].min <= mid + 1e-3 : [ya, yb].max >= mid - 1e-3

      # poly runs anticlockwise: along the top from b to a, along the bottom from a to b.
      from, to = top ? [ib, ia] : [ia, ib]
      n = poly.size
      out = []
      i = (to + 1) % n
      loop do
        out << poly[i]
        break if i == from

        i = (i + 1) % n
      end
      cut = [[b, yb], [b, mid], [a, mid], [a, ya]]
      cut = [[a, ya], [a, mid], [b, mid], [b, yb]] unless top
      Poly.clean_2d(out + cut, 1e-3)
    end

    # Where the vertical line at x meets the outline: [[y, side index], ...] from low to high.
    def heights(poly, x)
      out = []
      n = poly.size
      n.times do |i|
        a = poly[i]
        b = poly[(i + 1) % n]
        out << [a[1] + ((b[1] - a[1]) * (x - a[0]) / (b[0] - a[0])), i] if (a[0] > x) != (b[0] > x)
      end
      out.sort_by(&:first)
    end
  end
end
