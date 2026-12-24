# frozen_string_literal: true

require_relative 'solids'
require_relative 'solid_cut'

module Cricket
  # A block in two halves around a shape, to cast it in.
  module Moulds
    LEAN = 0.02 # sine; walls this close to upright still slide out

    module_function

    # Area that would hold the shape back when the halves are pulled apart at height z. => [area, faces]
    def stuck(mesh, z, tol)
      total = 0.0
      ids = mesh.faces.each_index.select do |i|
        n = mesh.face_normal(i).z
        next if n.abs < LEAN

        lo, hi = mesh.faces[i].map { |v| mesh.verts[v].z }.minmax
        deep = n.positive? ? z - lo : hi - z # how far it reaches into the half where it is wrong
        next if deep <= tol || deep * n.abs / Math.sqrt([1 - (n * n), 1e-12].max) <= tol * 3 # the flat bits of a round shape

        total += mesh.face_area(i) * (hi - lo > 1e-9 ? [deep / (hi - lo), 1].min : 1)
      end
      [total, ids]
    end

    def best(mesh, lo, hi, tol)
      hs = mesh.verts.map { |p| p.z.round(4) }.uniq.sort
      hs = Array.new(60) { |i| hs[(i * (hs.size - 1) / 59.0).round] }.uniq if hs.size > 60
      hs |= hs.each_cons(2).map { |a, b| (a + b) / 2 }
      hs << ((lo + hi) / 2)
      all = hs.map { |z| [stuck(mesh, z, tol)[0], z] }
      least = all.map(&:first).min
      all.select { |a, _| a <= least + (mesh.area * 1e-6) }.min_by { |_, z| (z - ((lo + hi) / 2)).abs }[1]
    end

    def cone(at, r0, r1, from, to, n = 24)
      Solids.skin([[r0, from], [r1, to]].map { |r, z| Solids.unit_circle(n).map { |x, y| V3.new(at[0] + (x * r), at[1] + (y * r), z) } })
    end

    # The shape stands in its own frame here: z is the way the upper half goes. split: height or nil.
    # => { lower:, upper:, stuck:, split: }
    def halves(shape, wall:, split:, pins:, slack:, pour:)
      raise CricketError, 'The shape has gaps, so it has no inside to cast. Try Cap holes or Mesh repair first' unless shape.closed?

      shape = shape.outward
      lo, hi = shape.bounds
      tol = [(hi - lo).to_a.max * 0.002, 0.01].max
      z = split ? split.clamp(lo.z, hi.z) : best(shape, lo.z, hi.z, tol)
      _, bad = stuck(shape, z, tol)
      box = ->(a, b) { Solids.box(Frame.new, lo.x - wall, hi.x + wall, lo.y - wall, hi.y + wall, a, b) }
      low = SolidCut.one(box.(lo.z - wall, z), shape, :cut)
      high = SolidCut.one(box.(z, hi.z + wall), shape, :cut)
      raise CricketError, 'Nothing is left of the mould. Make the wall thicker' unless low && high

      if pins
        r = wall * 0.25
        long = [wall * 0.5, hi.z + (wall * 0.7) - z].min
        spots = [lo.x - (wall / 2), hi.x + (wall / 2)].product([lo.y - (wall / 2), hi.y + (wall / 2)])
        # One pin sits further in, so the halves only fit one way.
        spots[3] = [spots[3][0], spots[3][1] - [(hi.y - lo.y) * 0.2, wall].min]
        spots.each do |s|
          low = SolidCut.one(low, cone(s, r, r * 0.8, z, z + long), :join)
          high = SolidCut.one(high, cone(s, r + slack, (r * 0.8) + slack, z - 1, z + long + slack), :cut)
        end
      end
      if pour.positive?
        top = shape.verts.max_by(&:z)
        near = shape.verts.select { |p| p.z > top.z - tol }
        at = near.reduce(V3::O) { |a, b| a + b } / near.size
        high = SolidCut.one(high, cone([at.x, at.y], pour / 2, pour * 0.9, [top.z - (pour * 0.2), z + 0.01].max, hi.z + wall + 1), :cut)
      end
      wrong = Mesh.new(shape.verts, bad.map { |i| shape.faces[i] }, holes: bad.each_with_index.filter_map { |i, k| [k, shape.holes[i]] if shape.holes[i] }.to_h).compact if bad.any?
      { lower: low, upper: high, stuck: wrong, split: z }
    end
  end

  # Two outlines that a hot wire follows at the same time, one at each end of a block of foam.
  module HotWire
    # rows: [x, y, x, y] at both frames of the machine. Goes along with the solid to Export.
    Path = Struct.new(:rows, :wide) do
      def mark = [rows.size, wide.round(1)]
      def transform(_) = self
      def extras(name, csv) = { "Hot wire/#{name}.csv" => csv.([['Step', 'Left X mm', 'Left Y mm', 'Right X mm', 'Right Y mm']] + rows.each_with_index.map { |r, i| [i + 1, *r.map { |v| v.round(3) }] }) }
    end

    module_function

    SHARP = 30.0 # degrees

    def loop_of(curve, frame)
      pts = Poly.clean_loop(curve.points).map { |p| l = frame.local(p); [l.x, l.y] }
      raise CricketError, 'An outline is too small' if pts.size < 3

      pts = pts.reverse if Poly.area_2d(pts).negative?
      k = pts.each_index.max_by { |i| [pts[i][0].round(4), -pts[i][1]] }
      pts.rotate(k)
    end

    def bends(pts)
      pts.each_index.select do |i|
        a, b, c = pts[i - 1], pts[i], pts[(i + 1) % pts.size]
        t = Math.atan2(c[1] - b[1], c[0] - b[0]) - Math.atan2(b[1] - a[1], b[0] - a[0])
        ((((t + Math::PI) % (2 * Math::PI)) - Math::PI).abs * 180 / Math::PI) > SHARP
      end
    end

    def measure(pts) = pts.each_cons(2).reduce([0.0]) { |l, (a, b)| l << (l[-1] + Math.hypot(b[0] - a[0], b[1] - a[1])) }

    def at(pts, sums, t)
      d = t * sums[-1]
      i = (sums.bsearch_index { |s| s >= d } || (sums.size - 1)).clamp(1, sums.size - 1)
      span = sums[i] - sums[i - 1]
      f = span.zero? ? 0 : (d - sums[i - 1]) / span
      [0, 1].map { |k| pts[i - 1][k] + ((pts[i][k] - pts[i - 1][k]) * f) }
    end

    # Corners go with corners when both have as many, the rest by its share of the length. => [[p, q], ...], back at the start
    def pairs(a, b)
      ca, cb = bends(a), bends(b)
      same = ca.size == cb.size && ca.any?
      a, b = a.rotate(ca[0]), b.rotate(cb[0]) if same
      cut = lambda do |pts, cs|
        ring = pts + [pts[0]]
        next [ring] unless same

        (cs.map { |c| c - cs[0] } + [pts.size]).each_cons(2).map { |i, j| ring[i..j] }
      end
      out = cut[a, ca].zip(cut[b, cb]).flat_map do |p, q|
        sp, sq = measure(p), measure(q)
        ts = (sp.map { |s| s / sp[-1] } + sq.map { |s| s / sq[-1] }).sort.each_with_object([]) { |t, l| l << t if l.empty? || t - l[-1] > 1e-6 }
        ts[-1] = 1.0
        ts[0...-1].map { |t| [at(p, sp, t), at(q, sq, t)] }
      end
      [out << out[0], same]
    end

    # left, right: closed curves in parallel planes. room: from the foam to where the machine holds the wire.
    def cut(left, right, kerf:, room:, lead:)
      raise CricketError, 'Both outlines must be closed' unless left.closed? && right.closed?

      n = left.normal
      n *= -1 if (right.centre - left.centre).dot(n).negative?
      raise CricketError, 'The two outlines must lie in parallel planes' unless left.planar?(0.05) && right.planar?(0.05) && n.cross(right.normal).length < 1e-3

      wide = (right.centre - left.centre).dot(n)
      raise CricketError, 'The outlines lie in the same plane. Move one to the other end of the foam' if wide < 1

      up = (V3::Z - (n * n.z))
      up = V3::Y - (n * n.y) if up.length < 1e-3
      y = up.normalize
      home = left.centre - (n * 0)
      frame = Frame.new(home, y.cross(n), y)
      made, same = pairs(loop_of(left, frame), loop_of(right, frame))
      body = ->(p, h) { frame.origin + (frame.x * p[0]) + (frame.y * p[1]) + (n * h) }
      rings = [[0, 0.0], [1, wide]].map { |k, h| made[0...-1].map { |pq| body[pq[k], h] } }
      solid = Solids.skin(rings, soften: 30)
      wire = made
      if kerf.positive?
        grown = [left, right].map { |c| loop_of(c.offset(kerf / 2), frame) }
        wire, same = pairs(*grown)
      end
      start = [0, 1].map { |k| [made.map { |pq| pq[k][0] }.max + lead, wire[0][k][1]] }
      wire = [start, *wire, start] if lead.positive?
      ends = wire.map do |p, q|
        slope = [0, 1].map { |i| (q[i] - p[i]) / wide }
        [[0, 1].map { |i| p[i] - (slope[i] * room) }, [0, 1].map { |i| q[i] + (slope[i] * room) }]
      end
      xs, ys = ends.flatten(1).transpose.map(&:min)
      rows = ends.map { |p, q| [p[0] - xs, p[1] - ys, q[0] - xs, q[1] - ys] }
      { solid: solid.with(making: Path.new(rows, wide)), rows: rows, same: same,
        left: Curve.new(ends.map { |p, _| body[p, -room] }), right: Curve.new(ends.map { |_, q| body[q, wide + room] }) }
    end
  end
end
