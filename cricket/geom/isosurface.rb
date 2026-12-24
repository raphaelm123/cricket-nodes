# frozen_string_literal: true

module Cricket
  # Closed meshes around the places where a field of numbers is below zero (marching cubes).
  # The cases are worked out here from one rule per cube face, so neighbouring cubes always
  # agree and the result never has gaps.
  module Isosurface
    MAX_NODES = 260_000

    # Corner k of a cube sits at (k & 1, k >> 1 & 1, k >> 2 & 1).
    # The six sides, corners anticlockwise from outside.
    SIDES = [[0, 4, 6, 2], [1, 3, 7, 5], [0, 1, 5, 4], [2, 6, 7, 3], [0, 2, 3, 1], [4, 5, 7, 6]].freeze
    # Edges as [lower corner, axis].
    EDGES = [[0, 0], [2, 0], [4, 0], [6, 0], [0, 1], [1, 1], [4, 1], [5, 1], [0, 2], [1, 2], [2, 2], [3, 2]].freeze

    module_function

    def edge_of(a, b)
      EDGES.index([[a, b].min, (a ^ b).bit_length - 1])
    end

    # For each of the 256 corner patterns: loops of edge numbers cut into triangles.
    # Numbers from 12 up stand for the middle of a loop, kept in the second list. Third: edges used.
    def cases = @cases ||= Array.new(256) { |mask| case_for(mask) }.freeze

    def case_for(mask)
      follow = {}
      SIDES.each do |side|
        ins = side.map { |c| mask[c] == 1 }
        next if ins.all? || ins.none?

        4.times do |i|
          next unless ins[i] && !ins[(i + 1) % 4] # leaving a run of inside corners here

          k = i
          k -= 1 while ins[k - 1]
          follow[edge_of(side[k - 1], side[k])] = edge_of(side[i], side[(i + 1) % 4])
        end
      end
      tris = []
      middles = []
      until follow.empty?
        first = cur = follow.keys.first
        l = []
        while (to = follow.delete(cur))
          l << cur
          cur = to
          break if cur == first
        end
        if (t = split(l))
          tris.concat(t)
        else
          l.each_with_index { |b, i| tris << [l[i - 1], b, 12 + middles.size] }
          middles << l
        end
      end
      [tris, middles, tris.flatten.uniq.select { |e| e < 12 }]
    end

    # Triangles for a loop, never drawing a line between two edges of the same cube side
    # (the next cube might draw the same line). nil when that cannot be done.
    def split(l)
      return [l] if l.size == 3

      (1...(l.size - 1)).each do |k|
        next if k > 1 && on_side?(l[0], l[k])
        next if k < l.size - 2 && on_side?(l[-1], l[k])

        a = k > 1 ? split(l[0..k]) : []
        b = k < l.size - 2 ? split(l[k..]) : []
        return a + b + [[l[0], l[k], l[-1]]] if a && b
      end
      nil
    end

    def on_side?(e, f)
      a = ends(e)
      b = ends(f)
      SIDES.any? { |s| (a - s).empty? && (b - s).empty? }
    end

    def ends(e) = [EDGES[e][0], EDGES[e][0] | (1 << EDGES[e][1])]

    # values: flat list, x fastest, nx * ny * nz numbers; inside where negative. The outermost
    # layer must be outside. Returns a closed mesh. snap: [low, high] pulls points onto a box.
    def march(values, nx, ny, nz, origin, cell, snap: nil)
      table = cases
      nxy = nx * ny
      step = [1, nx, nxy]
      off = Array.new(8) { |c| (c & 1) + ((c >> 1 & 1) * nx) + ((c >> 2 & 1) * nxy) }
      slot = EDGES.map { |c, axis| (off[c] * 3) + axis } # where each edge keeps its point number
      inside = values.map(&:negative?)
      ids = Array.new(values.size * 3)
      verts = []
      faces = []
      o1, o2, o3, o4, o5, o6, o7 = off[1..]
      (nz - 1).times do |k|
        (ny - 1).times do |j|
          a = (k * nxy) + (j * nx) - 1
          i = -1
          while (i += 1) < nx - 1
            a += 1
            mask = inside[a] ? 1 : 0
            mask |= 2 if inside[a + o1]
            mask |= 4 if inside[a + o2]
            mask |= 8 if inside[a + o3]
            mask |= 16 if inside[a + o4]
            mask |= 32 if inside[a + o5]
            mask |= 64 if inside[a + o6]
            mask |= 128 if inside[a + o7]
            next if mask.zero? || mask == 255

            tris, middles, edges = table[mask]
            base = a * 3
            edges.each do |e|
              next if ids[base + slot[e]]

              c, axis = EDGES[e]
              p = a + off[c]
              va = values[p]
              t = va / (va - values[p + step[axis]])
              t = 0.06 if t < 0.06
              t = 0.94 if t > 0.94
              x = i + (c & 1)
              y = j + (c >> 1 & 1)
              z = k + (c >> 2)
              if axis.zero? then x += t
              elsif axis == 1 then y += t
              else z += t
              end
              ids[base + slot[e]] = verts.size
              verts << V3.new(origin.x + (x * cell), origin.y + (y * cell), origin.z + (z * cell))
            end
            if middles.empty?
              tris.each { |p, q, r| faces << [ids[base + slot[p]], ids[base + slot[q]], ids[base + slot[r]]] }
            else
              mids = middles.map do |l|
                verts << Poly.average(l.map { |e| verts[ids[base + slot[e]]] })
                verts.size - 1
              end
              tris.each { |t| faces << t.map { |e| e < 12 ? ids[base + slot[e]] : mids[e - 12] } }
            end
          end
        end
      end
      return Mesh.new([], []) if faces.empty?

      mesh = Mesh.new(verts, faces, soften: 45)
      return mesh unless snap

      lo, hi = snap
      Mesh.new(verts.map { |p| V3.new(p.x.clamp(lo.x, hi.x), p.y.clamp(lo.y, hi.y), p.z.clamp(lo.z, hi.z)) }, faces, soften: 45).weld(cell * 1e-3)
    end

    # Cell size and counts for a box, kept within MAX_NODES. Returns [cell, nx, ny, nz, coarser?].
    def lattice(size, resolution, most = MAX_NODES)
      longest = [size.x, size.y, size.z].max
      raise CricketError, 'This shape has no size, so there is nothing to make a solid of' unless longest.positive?

      cell = longest / resolution.to_f
      coarse = false
      loop do
        n = [size.x, size.y, size.z].map { |s| (s / cell).ceil + 3 }
        return [cell, *n, coarse] if n.inject(:*) <= most

        cell *= 1.05
        coarse = true
      end
    end

    # Balls and thick lines that melt together. shapes: [[points, radius], ...]. A ball on its own
    # has exactly its radius when level = 1; a lower level makes everything fatter.
    def blobs(shapes, level, resolution)
      reach = 2.0 # how far each shape is felt, in radii
      lo, hi = Mesh.bounds_of(shapes.flat_map { |ps, r| v = V3.new(r, r, r) * reach; ps.flat_map { |p| [p - v, p + v] } })
      cell, nx, ny, nz, coarse = lattice(hi - lo, resolution)
      o = lo - V3.new(cell, cell, cell)
      nxy = nx * ny
      field = Array.new(nxy * nz, level.to_f)
      norm = 1 / ((1 - (1 / (reach * reach)))**2)
      budget = 0
      shapes.each do |ps, r|
        big = r * reach
        b2 = big * big
        segs = ps.size == 1 ? [[ps[0], ps[0]]] : ps.each_cons(2).to_a
        near = segs.size > 1 ? {} : nil
        segs.each do |a, b|
          x0, x1 = [a.x, b.x].minmax
          y0, y1 = [a.y, b.y].minmax
          z0, z1 = [a.z, b.z].minmax
          i0 = ((x0 - big - o.x) / cell).ceil
          i1 = ((x1 + big - o.x) / cell).floor
          j0 = ((y0 - big - o.y) / cell).ceil
          j1 = ((y1 + big - o.y) / cell).floor
          k0 = ((z0 - big - o.z) / cell).ceil
          k1 = ((z1 + big - o.z) / cell).floor
          budget += (i1 - i0 + 1) * (j1 - j0 + 1) * (k1 - k0 + 1)
          raise CricketError, 'This is too much to melt together. Use a lower resolution, fewer shapes or smaller radii' if budget > 12_000_000

          dx = b.x - a.x
          dy = b.y - a.y
          dz = b.z - a.z
          l2 = (dx * dx) + (dy * dy) + (dz * dz)
          k0.upto(k1) do |k|
            pz = o.z + (k * cell) - a.z
            j0.upto(j1) do |j|
              py = o.y + (j * cell) - a.y
              row = (k * nxy) + (j * nx)
              i = i0
              while i <= i1
                px = o.x + (i * cell) - a.x
                if l2.zero?
                  d2 = (px * px) + (py * py) + (pz * pz)
                else
                  t = ((px * dx) + (py * dy) + (pz * dz)) / l2
                  t = 0.0 if t < 0
                  t = 1.0 if t > 1
                  ex = px - (dx * t)
                  ey = py - (dy * t)
                  ez = pz - (dz * t)
                  d2 = (ex * ex) + (ey * ey) + (ez * ez)
                end
                if d2 < b2
                  if near
                    q = row + i
                    old = near[q]
                    near[q] = d2 if old.nil? || d2 < old
                  else
                    w = 1 - (d2 / b2)
                    field[row + i] -= w * w * norm
                  end
                end
                i += 1
              end
            end
          end
        end
        near&.each { |q, d2| w = 1 - (d2 / b2); field[q] -= w * w * norm }
      end
      [Dual.mesh(field, nx, ny, nz, o, cell, crisp: 180, soften: 60), coarse]
    end

    # The part of a box where the block, given (x, y, z) from the box corner, is negative.
    # Cut sides are flat and lie exactly on the box. rows: the block fills a whole row of x at once.
    def in_box(low, size, resolution)
      cell, = lattice(size, resolution)
      # Whole cells along every side, so the box faces fall on grid lines.
      n = [size.x, size.y, size.z].map { |s| [(s / cell).round, 2].max }
      steps = [size.x / n[0], size.y / n[1], size.z / n[2]]
      nx, ny, nz = n.map { |c| c + 3 }
      field = Array.new(nx * ny * nz, 1.0)
      xs = (0..n[0]).map { |i| i * steps[0] }
      (0..n[2]).each do |k|
        (0..n[1]).each do |j|
          vals = yield(xs, j * steps[1], k * steps[2])
          o = ((k + 1) * nx * ny) + ((j + 1) * nx) + 1
          vals.each_with_index { |v, i| field[o + i] = v.zero? ? 1e-9 : v }
        end
      end
      m = march(field, nx, ny, nz, V3.new(-1, -1, -1), 1.0, snap: [V3::O, V3.new(*n)])
      Mesh.new(m.verts.map { |p| V3.new(low.x + (p.x * steps[0]), low.y + (p.y * steps[1]), low.z + (p.z * steps[2])) }, m.faces, soften: 45)
    end

    LATTICES = %w[gyroid diamond primitive].freeze

    # Minimal-surface infill. thickness is close to the wall thickness in mm.
    def infill(kind, low, size, cell, thickness, resolution)
      w = 2 * Math::PI / cell
      half = thickness * w / 2
      Field.drop_crumbs(in_box(low, size, resolution) do |xs, y, z|
        sy = Math.sin(y * w)
        cy = Math.cos(y * w)
        sz = Math.sin(z * w)
        cz = Math.cos(z * w)
        @wave = [w, xs, xs.map { |x| [Math.sin(x * w), Math.cos(x * w)] }] unless @wave && @wave[0] == w && @wave[1] == xs
        @wave[2].map do |sx, cx|
          case kind
          when 'primitive'
            f = cx + cy + cz
            gx = sx
            gy = sy
            gz = sz
          when 'diamond'
            f = (cx * cy * cz) - (sx * sy * sz)
            gx = (sx * cy * cz) + (cx * sy * sz)
            gy = (cx * sy * cz) + (sx * cy * sz)
            gz = (cx * cy * sz) + (sx * sy * cz)
          else
            f = (sx * cy) + (sy * cz) + (sz * cx)
            gx = (cx * cy) - (sz * sx)
            gy = (cy * cz) - (sx * sy)
            gz = (cz * cx) - (sy * sz)
          end
          # Dividing by the slope keeps the wall an even thickness.
          (f.abs / Math.sqrt([(gx * gx) + (gy * gy) + (gz * gz), 0.15].max)) - half
        end
      end)
    end
  end
end
