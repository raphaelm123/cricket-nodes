# frozen_string_literal: true

module Cricket
  # Making meshes finer and smoother.
  module Subdivide
    MAX_FACES = 60_000

    module_function

    def run(mesh, scheme, levels, crease: 180.0)
      m = mesh.weld(1e-3)
      levels.times do
        grown = scheme == 'loop' ? m.triangles.size * 4 : m.faces.sum(&:size)
        raise CricketError, "This would make #{grown} faces. Use fewer levels" if grown > MAX_FACES

        m = case scheme
            when 'loop' then loop_step(m, crease)
            when 'flat' then quads(m, false, crease)
            else quads(m, true, crease)
            end
      end
      m.with(soften: scheme == 'flat' ? mesh.soften : 60)
    end

    # Neighbours of every edge: { a * n + b (a < b) => [face, ...] }
    def edge_faces(m)
      n = m.verts.size
      h = {}
      m.faces.each_with_index do |f, i|
        f.each_with_index { |b, k| a = f[k - 1]; (h[a < b ? (a * n) + b : (b * n) + a] ||= []) << i }
      end
      h
    end

    # Open edges, and edges sharper than the crease angle, keep their own line.
    def sharp_edges(m, edges, crease)
      return edges.select { |_, fs| fs.size != 2 } if crease >= 180

      normals = m.faces.each_index.map { |i| m.face_normal(i) }
      limit = Math.cos(crease * Math::PI / 180)
      edges.select { |_, fs| fs.size != 2 || normals[fs[0]].dot(normals[fs[1]]) < limit }
    end

    def without_holes(m)
      return m if m.holes.empty?

      faces = m.faces.each_with_index.flat_map { |f, i| m.holes[i] ? m.face_triangles(f, m.holes[i]) : [f] }
      m.rebuild(m.verts, faces)
    end

    # Catmull-Clark: every face becomes quads round its middle.
    def quads(m, smooth, crease)
      m = without_holes(m)
      n = m.verts.size
      edges = edge_faces(m)
      sharp = sharp_edges(m, edges, crease)
      mids = m.faces.map { |f| Poly.average(m.points_of(f)) }
      verts = smooth ? moved_corners(m, edges, sharp, mids) : m.verts.dup
      face_id = mids.map { |p| verts << p; verts.size - 1 }
      edge_id = {}
      edges.each do |k, fs|
        a, b = k.divmod(n)
        mid = m.verts[a].lerp(m.verts[b], 0.5)
        mid = (mid * 0.5) + ((mids[fs[0]] + mids[fs[1]]) * 0.25) if smooth && !sharp.key?(k)
        edge_id[k] = verts.size
        verts << mid
      end
      faces = []
      m.faces.each_with_index do |f, i|
        ids = f.each_with_index.map { |b, k| a = f[k - 1]; edge_id[a < b ? (a * n) + b : (b * n) + a] } # edge before corner k
        f.each_with_index { |v, k| faces << [v, ids[(k + 1) % f.size], face_id[i], ids[k]] }
      end
      m.rebuild(verts, faces)
    end

    def moved_corners(m, edges, sharp, mids)
      n = m.verts.size
      fsum = Array.new(n, V3::O)
      fcount = Array.new(n, 0)
      m.faces.each_with_index { |f, i| f.each { |v| fsum[v] += mids[i]; fcount[v] += 1 } }
      esum = Array.new(n, V3::O)
      edges.each_key { |k| a, b = k.divmod(n); esum[a] += m.verts[b]; esum[b] += m.verts[a] }
      lines = sharp_neighbours(sharp, n)
      m.verts.each_with_index.map do |p, v|
        c = fcount[v]
        next p if c.zero?

        if (l = lines[v])
          next l.size == 2 ? (p * 0.75) + ((m.verts[l[0]] + m.verts[l[1]]) * 0.125) : p
        end
        # F/n + 2R/n + (n-3)P/n, with R the average of the edge middles
        f = fsum[v] / c
        r = ((esum[v] / c) + p) * 0.5
        (f + (r * 2) + (p * (c - 3))) / c
      end
    end

    def sharp_neighbours(sharp, n)
      lines = {}
      sharp.each_key { |k| a, b = k.divmod(n); (lines[a] ||= []) << b; (lines[b] ||= []) << a }
      lines
    end

    # Loop: every triangle becomes four.
    def loop_step(m, crease)
      m = m.rebuild(m.verts, m.triangles)
      n = m.verts.size
      edges = edge_faces(m)
      sharp = sharp_edges(m, edges, crease)
      lines = sharp_neighbours(sharp, n)
      sum = Array.new(n, V3::O)
      count = Array.new(n, 0)
      edges.each_key { |k| a, b = k.divmod(n); sum[a] += m.verts[b]; sum[b] += m.verts[a]; count[a] += 1; count[b] += 1 }
      verts = m.verts.each_with_index.map do |p, v|
        c = count[v]
        next p if c.zero?

        if (l = lines[v])
          next l.size == 2 ? (p * 0.75) + ((m.verts[l[0]] + m.verts[l[1]]) * 0.125) : p
        end
        w = (0.625 - ((0.375 + (0.25 * Math.cos(2 * Math::PI / c)))**2)) / c
        (p * (1 - (c * w))) + (sum[v] * w)
      end
      ids = {}
      edges.each do |k, fs|
        a, b = k.divmod(n)
        p = m.verts[a] + m.verts[b]
        if sharp.key?(k)
          p *= 0.5
        else
          far = fs.map { |f| m.faces[f].find { |v| v != a && v != b } }
          p = (p * 0.375) + ((m.verts[far[0]] + m.verts[far[1]]) * 0.125)
        end
        ids[k] = verts.size
        verts << p
      end
      key = ->(a, b) { ids[a < b ? (a * n) + b : (b * n) + a] }
      faces = m.faces.flat_map do |a, b, c|
        ab = key.(a, b)
        bc = key.(b, c)
        ca = key.(c, a)
        [[a, ab, ca], [b, bc, ab], [c, ca, bc], [ab, bc, ca]]
      end
      m.rebuild(verts, faces)
    end

    # Evens out bumps. keep_size: every pull inwards is followed by a slightly larger push out.
    def smooth(mesh, rounds, strength, keep_size: true, keep_edges: true)
      m = without_holes(mesh.weld(1e-3))
      n = m.verts.size
      edges = edge_faces(m)
      rim = {}
      edges.each { |k, fs| k.divmod(n).each { |v| rim[v] = true } if fs.size != 2 }
      near = Array.new(n) { [] }
      edges.each do |k, fs|
        a, b = k.divmod(n)
        border = fs.size != 2
        near[a] << b if border || !rim[a]
        near[b] << a if border || !rim[b]
      end
      pts = m.verts
      steps = keep_size ? [strength, -strength / (1 - (0.1 * strength))] : [strength]
      rounds.times do
        steps.each do |s|
          pts = pts.each_with_index.map do |p, i|
            l = near[i]
            next p if l.empty? || (keep_edges && rim[i])

            x = y = z = 0.0
            l.each { |q| q = pts[q]; x += q.x; y += q.y; z += q.z }
            c = l.size
            V3.new(p.x + (((x / c) - p.x) * s), p.y + (((y / c) - p.y) * s), p.z + (((z / c) - p.z) * s))
          end
        end
      end
      Mesh.new(pts, m.faces, soften: [mesh.soften, 30].max, color: mesh.color).flatten_faces
    end
  end
end
