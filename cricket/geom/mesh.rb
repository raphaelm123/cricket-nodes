# frozen_string_literal: true

module Cricket
  # Small helpers for loops of 3D points and flat [x, y] polygons.
  module Poly
    FLAT = 0.005 # mm

    module_function

    # Length = area, direction = normal (right-hand rule). Works for concave loops.
    def area_vector(pts)
      a = pts[0]
      ax = a.x
      ay = a.y
      az = a.z
      x = y = z = px = py = pz = 0.0
      i = 1
      n = pts.size
      while i < n
        p = pts[i]
        qx = p.x - ax
        qy = p.y - ay
        qz = p.z - az
        x += (py * qz) - (pz * qy)
        y += (pz * qx) - (px * qz)
        z += (px * qy) - (py * qx)
        px = qx
        py = qy
        pz = qz
        i += 1
      end
      V3.new(x * 0.5, y * 0.5, z * 0.5)
    end

    def average(pts)
      x = y = z = 0.0
      pts.each do |p|
        x += p.x
        y += p.y
        z += p.z
      end
      n = pts.size.to_f
      V3.new(x / n, y / n, z / n)
    end

    # Area-weighted middle of a (roughly flat) loop.
    def centroid(pts)
      n = area_vector(pts)
      return average(pts) if pts.size < 4 || n.length2 < 1e-12

      a = pts[0]
      sum = 0.0
      c = V3::O
      (1...(pts.size - 1)).each do |i|
        u = pts[i] - a
        v = pts[i + 1] - a
        w = u.cross(v).dot(n)
        c += (u + v) * (w / 3)
        sum += w
      end
      a + (c / sum)
    end

    def flat?(pts, tol = FLAT)
      return true if pts.size < 4

      n = area_vector(pts).normalize
      o = average(pts)
      d = o.dot(n)
      pts.all? { |p| (p.dot(n) - d).abs <= tol }
    end

    def frame(pts) = Frame.from_normal(average(pts), area_vector(pts))

    def to_2d(pts, frame)
      o = frame.origin
      x = frame.x
      y = frame.y
      ox = o.dot(x)
      oy = o.dot(y)
      pts.map { |p| [p.dot(x) - ox, p.dot(y) - oy] }
    end

    def to_3d(poly, frame) = poly.map { |x, y| frame.point(x, y) }

    def area_2d(poly)
      s = 0.0
      ax, ay = poly[-1]
      poly.each do |bx, by|
        s += (ax * by) - (bx * ay)
        ax = bx
        ay = by
      end
      s * 0.5
    end

    def centroid_2d(poly)
      ox, oy = poly[0]
      s = cx = cy = 0.0
      ax = ay = 0.0
      poly.each do |px, py|
        bx = px - ox
        by = py - oy
        w = (ax * by) - (bx * ay)
        s += w
        cx += (ax + bx) * w
        cy += (ay + by) * w
        ax = bx
        ay = by
      end
      return [poly.sum(&:first) / poly.size, poly.sum(&:last) / poly.size] if s.abs < 1e-12

      [ox + (cx / (3 * s)), oy + (cy / (3 * s))]
    end

    def inside_2d?(poly, x, y)
      inside = false
      ax, ay = poly[-1]
      poly.each do |bx, by|
        inside = !inside if (ay > y) != (by > y) && x < ((ax - bx) * (y - by) / (ay - by)) + bx
        ax = bx
        ay = by
      end
      inside
    end

    def distance_2d(poly, x, y)
      best = Float::INFINITY
      ax, ay = poly[-1]
      poly.each do |bx, by|
        dx = bx - ax
        dy = by - ay
        l = (dx * dx) + (dy * dy)
        t = l.zero? ? 0.0 : (((x - ax) * dx) + ((y - ay) * dy)) / l
        t = 0.0 if t.negative?
        t = 1.0 if t > 1
        ex = ax + (dx * t) - x
        ey = ay + (dy * t) - y
        d = (ex * ex) + (ey * ey)
        best = d if d < best
        ax = bx
        ay = by
      end
      Math.sqrt(best)
    end

    def crossing_2d?(p, q)
      a = p[-1]
      p.each do |b|
        c = q[-1]
        q.each do |d|
          return true if segments_cross?(a, b, c, d)

          c = d
        end
        a = b
      end
      false
    end

    def segments_cross?(a, b, c, d)
      # Boxes first: rounding can make two separate pieces of one line look crossed.
      return false unless [0, 1].all? { |k| [a[k], b[k]].max >= [c[k], d[k]].min && [c[k], d[k]].max >= [a[k], b[k]].min }

      o1 = ((b[0] - a[0]) * (c[1] - a[1])) - ((b[1] - a[1]) * (c[0] - a[0]))
      o2 = ((b[0] - a[0]) * (d[1] - a[1])) - ((b[1] - a[1]) * (d[0] - a[0]))
      return false if (o1.positive? && o2.positive?) || (o1.negative? && o2.negative?)

      o3 = ((d[0] - c[0]) * (a[1] - c[1])) - ((d[1] - c[1]) * (a[0] - c[0]))
      o4 = ((d[0] - c[0]) * (b[1] - c[1])) - ((d[1] - c[1]) * (b[0] - c[0]))
      !((o3.positive? && o4.positive?) || (o3.negative? && o4.negative?))
    end

    # Removes repeated points, and points in the middle of a straight run.
    def clean_2d(poly, tol = 0.03)
      out = []
      t2 = tol * tol
      poly.each { |p| out << p if out.empty? || (((p[0] - out[-1][0])**2) + ((p[1] - out[-1][1])**2)) > t2 }
      out.pop while out.size > 1 && (((out[0][0] - out[-1][0])**2) + ((out[0][1] - out[-1][1])**2)) <= t2
      return out if out.size < 4

      n = out.size
      out.each_index.reject do |i|
        a = out[i - 1]
        b = out[i]
        c = out[(i + 1) % n]
        ux = c[0] - a[0]
        uy = c[1] - a[1]
        l = Math.sqrt((ux * ux) + (uy * uy))
        l > 1e-9 && ((((b[0] - a[0]) * uy) - ((b[1] - a[1]) * ux)) / l).abs < 1e-6 * l &&
          (((b[0] - a[0]) * ux) + ((b[1] - a[1]) * uy)).between?(0, l * l)
      end.map { |i| out[i] }
    end

    # Keeps the part of a polygon where nx*x + ny*y <= c. A concave polygon may give several pieces.
    def cut_2d(poly, nx, ny, c)
      n = poly.size
      d = poly.map { |x, y| (nx * x) + (ny * y) - c }
      return [poly] if d.none? { |v| v > 1e-9 }
      return [] if d.none? { |v| v < -1e-9 }

      ins = d.map { |v| v <= 0 }
      chains = [] # [points, position along the line at start, at end]
      start = (0...n).find { |i| !ins[i] && ins[(i + 1) % n] }
      return [poly] unless start

      cur = nil
      n.times do |k|
        i = (start + k) % n
        j = (i + 1) % n
        a = poly[i]
        b = poly[j]
        if ins[i] == ins[j]
          cur[0] << b if ins[j]
          next
        end
        t = d[i] / (d[i] - d[j])
        p = [a[0] + ((b[0] - a[0]) * t), a[1] + ((b[1] - a[1]) * t)]
        along = (p[1] * nx) - (p[0] * ny)
        if ins[j]
          cur = [[p, b], along, nil]
        else
          cur[0] << p
          cur[2] = along
          chains << cur
          cur = nil
        end
      end
      # Going round the kept side, each way out leads along the line to the next way in.
      outs = (0...chains.size).sort_by { |i| chains[i][2] }
      ways_in = (0...chains.size).sort_by { |i| chains[i][1] }
      follow = {}
      outs.each_with_index { |o, i| follow[o] = ways_in[i] }
      pieces = []
      until follow.empty?
        first = i = follow.keys.first
        pts = []
        while (nxt = follow.delete(i))
          pts.concat(chains[i][0])
          i = nxt
          break if i == first
        end
        pieces << pts if pts.size > 2
      end
      pieces
    end
  end

  class Mesh
    def self.join(meshes)
      meshes = meshes.compact
      return new([], []) if meshes.empty?
      return meshes.first if meshes.size == 1

      verts = []
      faces = []
      holes = {}
      meshes.each do |m|
        o = verts.size
        f = faces.size
        verts.concat(m.verts)
        m.faces.each { |face| faces << face.map { |i| i + o } }
        m.holes.each { |k, loops| holes[k + f] = loops.map { |l| l.map { |i| i + o } } }
      end
      colors = meshes.map(&:color).uniq
      new(verts, faces, holes: holes, soften: meshes.map(&:soften).max, color: colors.size == 1 ? colors.first : nil)
    end

    # All outlines of a face: the outside first, then its holes.
    def loops(i) = @holes[i] ? [@faces[i], *@holes[i]] : [@faces[i]]

    def points_of(face) = face.map { |i| @verts[i] }

    def rebuild(verts, faces, holes = nil) = Mesh.new(verts, faces, holes: holes, soften: @soften, color: @color)

    # Merges points closer than tol and drops faces that collapse.
    def weld(tol = 1e-3)
      cell = tol * 8
      grid = {}
      verts = []
      t2 = tol * tol
      map = @verts.map do |p|
        x = p.x
        y = p.y
        z = p.z
        x0 = ((x - tol) / cell).floor
        x1 = ((x + tol) / cell).floor
        y0 = ((y - tol) / cell).floor
        y1 = ((y + tol) / cell).floor
        z0 = ((z - tol) / cell).floor
        z1 = ((z + tol) / cell).floor
        found = nil
        if x0 == x1 && y0 == y1 && z0 == z1 # nearly always: only one cube to look in
          key = (x0 * 73_856_093) ^ (y0 * 19_349_663) ^ (z0 * 83_492_791)
          near = grid[key]
          near&.each do |q|
            v = verts[q]
            dx = v.x - x
            dy = v.y - y
            dz = v.z - z
            next if (dx * dx) + (dy * dy) + (dz * dz) > t2

            found = q
            break
          end
          next found if found

          near ? near << verts.size : grid[key] = [verts.size]
          verts << p
          next verts.size - 1
        end
        x0.upto(x1) do |i|
          y0.upto(y1) do |j|
            z0.upto(z1) do |k|
              found ||= grid[(i * 73_856_093) ^ (j * 19_349_663) ^ (k * 83_492_791)]&.find do |q|
                v = verts[q]
                (((v.x - x)**2) + ((v.y - y)**2) + ((v.z - z)**2)) <= t2
              end
            end
          end
        end
        next found if found

        key = ((x / cell).floor * 73_856_093) ^ ((y / cell).floor * 19_349_663) ^ ((z / cell).floor * 83_492_791)
        (grid[key] ||= []) << verts.size
        verts << p
        verts.size - 1
      end
      return self if verts.size == @verts.size

      remap(verts, map)
    end

    def remap(verts, map)
      faces = []
      holes = {}
      @faces.each_with_index do |f, i|
        g = Mesh.tidy_loop(f.map { |v| map[v] })
        next if g.size < 3

        if @holes[i]
          hs = @holes[i].map { |l| Mesh.tidy_loop(l.map { |v| map[v] }) }.select { |l| l.size > 2 }
          holes[faces.size] = hs unless hs.empty?
        end
        faces << g
      end
      rebuild(verts, faces, holes).compact
    end

    def self.tidy_loop(l)
      out = []
      l.each { |v| out << v unless out[-1] == v }
      out.pop while out.size > 1 && out[0] == out[-1]
      # A spike (a, b, a) has no area.
      while out.size > 2 && (k = out.each_index.find { |i| out[i - 1] == out[(i + 1) % out.size] })
        out.delete_at(k)
        k = k.zero? ? out.size - 1 : k - 1
        out.delete_at(k)
      end
      out
    end

    # Drops points no face uses.
    def compact
      used = Array.new(@verts.size)
      @faces.each { |f| f.each { |i| used[i] = true } }
      @holes.each_value { |ls| ls.each { |l| l.each { |i| used[i] = true } } }
      return self if used.all?

      verts = []
      map = Array.new(@verts.size)
      used.each_with_index do |u, i|
        next unless u

        map[i] = verts.size
        verts << @verts[i]
      end
      rebuild(verts, @faces.map { |f| f.map { |i| map[i] } }, @holes.transform_values { |ls| ls.map { |l| l.map { |i| map[i] } } })
    end

    # Directed edges as { a * n + b => face }. nil when one is used twice.
    def half_edges
      n = @verts.size
      h = {}
      @faces.each_index do |f|
        loops(f).each do |l|
          a = l[-1]
          l.each do |b|
            k = (a * n) + b
            return nil if h.key?(k)

            h[k] = f
            a = b
          end
        end
      end
      h
    end

    def closed?
      return false if @faces.empty?

      h = half_edges or return false
      n = @verts.size
      h.each_key { |k| return false unless h.key?(((k % n) * n) + (k / n)) }
      true
    end

    def volume
      v = 0.0
      o = @verts[0] or return 0.0
      # Measured from the middle of each face, so a slightly twisted face counts the same from both sides.
      # Poly.area_vector(points).dot(Poly.average(points) - o), without making points on the way: this is asked of every solid.
      add = lambda do |l|
        a = @verts[l[0]]
        ax = a.x
        ay = a.y
        az = a.z
        x = y = z = px = py = pz = 0.0
        sx = 0.0 + ax
        sy = 0.0 + ay
        sz = 0.0 + az
        i = 1
        n = l.size
        while i < n
          p = @verts[l[i]]
          qx = p.x - ax
          qy = p.y - ay
          qz = p.z - az
          x += (py * qz) - (pz * qy)
          y += (pz * qx) - (px * qz)
          z += (px * qy) - (py * qx)
          sx += p.x
          sy += p.y
          sz += p.z
          px = qx
          py = qy
          pz = qz
          i += 1
        end
        v += (x * 0.5 * ((sx / n) - o.x)) + (y * 0.5 * ((sy / n) - o.y)) + (z * 0.5 * ((sz / n) - o.z))
      end
      @faces.each_index do |f|
        add.(@faces[f])
        @holes[f]&.each(&add)
      end
      v / 3
    end

    # Outward-facing copy, if the mesh is closed.
    def outward = volume.negative? && closed? ? flip : self

    def flip = rebuild(@verts, @faces.map(&:reverse), @holes.transform_values { |ls| ls.map(&:reverse) })

    def face_area(i)
      return outward_of(i).length unless @holes[i]

      @holes[i].reduce(outward_of(i)) { |v, l| v + Poly.area_vector(points_of(l)) }.length
    end

    # What others worked out about this mesh, so that it is done once. It goes when the mesh goes.
    def kept = @kept ||= {}

    # Square to a face and as long as its area without holes. A mesh never changes, so this is worked out once.
    def outward_of(i) = (@vectors ||= [])[i] ||= Poly.area_vector(points_of(@faces[i]))

    def area = @faces.each_index.sum { |i| face_area(i) }.to_f

    # [lowest corner, highest corner]
    def bounds = Mesh.bounds_of(@verts)

    def self.bounds_of(pts)
      return [V3::O, V3::O] if pts.empty?

      x0, x1 = pts.map(&:x).minmax
      y0, y1 = pts.map(&:y).minmax
      z0, z1 = pts.map(&:z).minmax
      [V3.new(x0, y0, z0), V3.new(x1, y1, z1)]
    end

    def center
      a, b = bounds
      a.lerp(b, 0.5)
    end

    # Centre of mass of a closed mesh; middle of the faces otherwise.
    def centroid
      if closed?
        o = @verts[0]
        sum = 0.0
        c = V3::O
        triangles.each do |i, j, k|
          p = @verts[i] - o
          q = @verts[j] - o
          r = @verts[k] - o
          w = p.dot(q.cross(r))
          c += (p + q + r) * (w / 4)
          sum += w
        end
        return o + (c / sum) if sum.abs > 1e-9
      end
      total = 0.0
      c = V3::O
      @faces.each_index do |i|
        a = face_area(i)
        c += face_center(i) * a
        total += a
      end
      total.zero? ? center : c / total
    end

    def face_center(i) = Poly.centroid(points_of(@faces[i]))
    def face_normal(i) = (@normals ||= [])[i] ||= outward_of(i).normalize

    def edges
      n = @verts.size
      seen = {}
      @faces.each_index do |f|
        loops(f).each do |l|
          a = l[-1]
          l.each do |b|
            seen[a < b ? (a * n) + b : (b * n) + a] = true
            a = b
          end
        end
      end
      seen.keys.map { |k| k.divmod(n) }
    end

    # Loops of points around the open edges, as index lists.
    def boundary_loops
      n = @verts.size
      h = {}
      @faces.each_index { |f| loops(f).each { |l| l.each_with_index { |b, i| h[(l[i - 1] * n) + b] = true } } }
      nxt = Hash.new { |hash, k| hash[k] = [] }
      h.each_key do |k|
        a, b = k.divmod(n)
        nxt[b] << a unless h.key?((b * n) + a)
      end
      out = []
      until nxt.empty?
        first = cur = nxt.keys.first
        loop_ = []
        while (l = nxt[cur]) && !l.empty?
          to = l.pop
          nxt.delete(cur) if l.empty?
          loop_ << cur
          cur = to
          break if cur == first
        end
        nxt.delete(cur) if nxt.key?(cur) && nxt[cur].empty?
        out << loop_ if loop_.size > 1
      end
      out
    end

    # Angle-weighted normals, one per point.
    def vertex_normals
      n = @verts.size
      nx = Array.new(n, 0.0)
      ny = Array.new(n, 0.0)
      nz = Array.new(n, 0.0)
      @faces.each_with_index do |face, fi|
        if face.size == 3 && !@holes[fi]
          triangle_normal(face, nx, ny, nz)
          next
        end
        fn = face_normal(fi)
        loops(fi).each do |l|
          m = l.size
          l.each_with_index do |v, i|
            p = @verts[v]
            a = @verts[l[i - 1]] - p
            b = @verts[l[(i + 1) % m]] - p
            d = a.length * b.length
            next if d < 1e-18

            w = m == 4 && l.equal?(@faces[fi]) ? Math.acos((a.dot(b) / d).clamp(-1.0, 1.0)) : corner_angle(a, b, d, fn)
            nx[v] += fn.x * w
            ny[v] += fn.y * w
            nz[v] += fn.z * w
          end
        end
      end
      Array.new(n) { |i| V3.new(nx[i], ny[i], nz[i]).normalize }
    end

    def triangle_normal(face, nx, ny, nz)
      i, j, k = face
      a = @verts[i]
      b = @verts[j]
      c = @verts[k]
      ux = b.x - a.x
      uy = b.y - a.y
      uz = b.z - a.z
      vx = c.x - a.x
      vy = c.y - a.y
      vz = c.z - a.z
      wx = vx - ux
      wy = vy - uy
      wz = vz - uz
      x = (uy * vz) - (uz * vy)
      y = (uz * vx) - (ux * vz)
      z = (ux * vy) - (uy * vx)
      area = Math.sqrt((x * x) + (y * y) + (z * z))
      return if area < 1e-12

      # Corner angles from twice the area and the dot products.
      wa = Math.atan2(area, (ux * vx) + (uy * vy) + (uz * vz))
      wb = Math.atan2(area, -((ux * wx) + (uy * wy) + (uz * wz)))
      wc = Math::PI - wa - wb
      x /= area
      y /= area
      z /= area
      nx[i] += x * wa
      ny[i] += y * wa
      nz[i] += z * wa
      nx[j] += x * wb
      ny[j] += y * wb
      nz[j] += z * wb
      nx[k] += x * wc
      ny[k] += y * wc
      nz[k] += z * wc
    end

    def corner_angle(a, b, d, normal)
      ang = Math.acos((a.dot(b) / d).clamp(-1.0, 1.0))
      b.cross(a).dot(normal).negative? ? (2 * Math::PI) - ang : ang
    end
    private :corner_angle, :triangle_normal

    # Every face as triangles of point indices.
    def triangles
      out = []
      @faces.each_with_index { |f, i| out.concat(face_triangles(f, @holes[i])) }
      out
    end

    def face_triangles(face, holes = nil)
      return [face] if face.size == 3 && !holes
      return Triangulate.quad(face, @verts) if face.size == 4 && !holes

      idx = holes ? face + holes.flatten : face
      Triangulate.loop3d(points_of(face), holes ? holes.map { |h| points_of(h) } : []).map { |t| t.map { |i| idx[i] } }
    end

    # Faces with more than 4 corners that are not flat become triangles.
    def flatten_faces(tol = Poly::FLAT)
      bad = @faces.each_index.select { |i| (@faces[i].size > 4 || @holes[i]) && !Poly.flat?(loops(i).flat_map { |l| points_of(l) }, tol) }
      return self if bad.empty?

      faces = []
      holes = {}
      @faces.each_with_index do |f, i|
        if bad.include?(i)
          faces.concat(face_triangles(f, @holes[i]))
        else
          holes[faces.size] = @holes[i] if @holes[i]
          faces << f
        end
      end
      rebuild(@verts, faces, holes)
    end
  end

  class Curve
    # A flat closed curve gives one face (facing up if it can). A bent one is filled with triangles.
    def to_mesh
      raise CricketError, 'Only a closed curve can become a face' unless @closed

      pts = Poly.clean_loop(@points)
      raise CricketError, 'The closed curve is too small to become a face' if pts.size < 3

      pts = pts.reverse if Poly.area_vector(pts).z < -1e-9
      Mesh.new(pts, [(0...pts.size).to_a]).flatten_faces
    end
  end

  module Poly
    module_function

    # Removes repeated and in-line points from a 3D loop.
    def clean_loop(pts, tol = 1e-3)
      return pts if tidy?(pts, tol)

      out = []
      pts.each { |p| out << p if out.empty? || p.distance(out[-1]) > tol }
      out.pop while out.size > 1 && out[0].distance(out[-1]) <= tol
      return out if out.size < 4

      n = out.size
      keep = out.each_index.reject do |i|
        a = out[i - 1]
        ac = out[(i + 1) % n] - a
        ab = out[i] - a
        l = ac.length
        l > tol && ab.cross(ac).length / l < 1e-5 && ab.dot(ac).between?(0, l * l)
      end
      keep.size < 3 ? out : keep.map { |i| out[i] }
    end
  end

  module Poly
    module_function

    # Quick look: no side is short and no corner is close to straight.
    def tidy?(pts, tol)
      return false if pts.size < 3

      a = pts[-2]
      b = pts[-1]
      ux = b.x - a.x
      uy = b.y - a.y
      uz = b.z - a.z
      ul = (ux * ux) + (uy * uy) + (uz * uz)
      t2 = tol * tol
      pts.each do |c|
        vx = c.x - b.x
        vy = c.y - b.y
        vz = c.z - b.z
        vl = (vx * vx) + (vy * vy) + (vz * vz)
        return false if vl <= t2

        x = (uy * vz) - (uz * vy)
        y = (uz * vx) - (ux * vz)
        z = (ux * vy) - (uy * vx)
        return false if (x * x) + (y * y) + (z * z) < 1e-6 * ul * vl

        b = c
        ux = vx
        uy = vy
        uz = vz
        ul = vl
      end
      true
    end
  end

  # Cutting a mesh with flat planes.
  module Section
    module_function

    # Curves where the mesh meets the plane through `origin`. Outlines run anticlockwise about
    # `normal`, holes clockwise.
    def cut(mesh, origin, normal, tris = mesh.triangles)
      n = normal.normalize
      d0 = origin.dot(n)
      side = mesh.verts.map { |p| p.dot(n) - d0 }
      cut_sides(mesh.verts, tris, side, n)
    end

    def cut_sides(verts, tris, side, normal)
      nv = verts.size
      follow = Hash.new { |h, k| h[k] = [] }
      into = Hash.new(0)
      tris.each do |a, b, c|
        ia = side[a] >= 0
        ib = side[b] >= 0
        ic = side[c] >= 0
        next if ia == ib && ib == ic

        # Turn the triangle so the odd corner out comes first.
        if ib == ic then p, q, r, up = a, b, c, ia
        elsif ia == ic then p, q, r, up = b, c, a, ib
        else p, q, r, up = c, a, b, ic
        end
        e = p < q ? (p * nv) + q : (q * nv) + p
        f = p < r ? (p * nv) + r : (r * nv) + p
        # The material is on the left, seen from the tip of the normal.
        from, to = up ? [e, f] : [f, e]
        follow[from] << to
        into[to] += 1
      end
      chains = []
      starts = follow.keys.select { |k| into[k] < follow[k].size }
      until follow.empty?
        first = cur = starts.pop || follow.keys.first
        next unless follow.key?(first)

        ids = [cur]
        closed = false
        while follow.key?(cur)
          to = follow[cur].pop
          follow.delete(cur) if follow[cur].empty?
          if to == first
            closed = true
            break
          end
          ids << to
          cur = to
        end
        chains << [ids, closed]
      end
      chains.filter_map do |ids, closed|
        pts = ids.map do |k|
          a, b = k.divmod(nv)
          t = side[a] / (side[a] - side[b])
          verts[a].lerp(verts[b], t)
        end
        tidy(pts, closed)
      end
    end

    def tidy(pts, closed)
      if closed
        pts = Poly.clean_loop(pts, 0.03)
        return pts.size < 3 || Poly.area_vector(pts).length < 1e-3 ? nil : Curve.new(pts, closed: true)
      end
      out = []
      pts.each { |p| out << p if out.empty? || p.distance(out[-1]) > 0.03 }
      return nil if out.size < 2

      keep = out.each_index.reject do |i|
        next false if i.zero? || i == out.size - 1

        ab = out[i] - out[i - 1]
        ac = out[i + 1] - out[i - 1]
        ab.cross(ac).length < 1e-5 * ac.length
      end
      Curve.new(keep.map { |i| out[i] })
    end
  end
end
