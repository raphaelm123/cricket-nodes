# frozen_string_literal: true

module Cricket
  node 'planar_regions', 'Planar regions', category: 'Curves', keywords: %w[polygonize join edges cells],
       doc: 'Find bounded faces between coplanar lines or polylines, splitting crossings. Nested loops bound both the island and the surrounding region.' do
    input :curves, :curve, access: :list
    input :plane, :plane, required: false
    output :outlines, :curve, access: :list
    output :holes, :curve, access: :grid
    output :areas, :number, access: :list
    compute do |i|
      pts = i[:curves].flat_map(&:points)
      raise CricketError, 'Give at least three points' if pts.size < 3
      raise CricketError, 'Too many input points' if pts.size > Fabrication::Arrangement::MOST
      f = i[:plane] || Curve.new(pts).plane
      sources = i[:curves].flat_map do |c|
        next [] if c.points.size < 2
        xy = c.points.map do |p|
          q = f.local(p)
          raise CricketError, 'All curves must lie in one plane' if q.z.abs > 0.01
          [q.x, q.y]
        end
        xy << xy.first if c.closed
        xy.each_cons(2).map { |pair| Fabrication::Arrangement::Source.new(pair, 0, false, false) }
      end
      raise CricketError, 'Give lines or polylines' if sources.empty?
      regions = Fabrication::Cells.new(sources, segments: true).regions
      rows = regions.map { |r| r.map { |l| Curve.new(l.map { |x, y| f.point(x, y) }, closed: true) } }
      { outlines: rows.map(&:first), holes: rows.map { |r| r.drop(1) }, areas: regions.map { |r| r.sum { |l| Poly.area_2d(l) } } }
    end
  end

  node 'silhouette', 'Silhouette', category: 'Measure', keywords: %w[projection outline shadow],
       doc: 'Project a mesh square onto a plane and merge triangle outlines. Holes stay open where nothing covers them.' do
    input :mesh, :mesh
    input :plane, :plane, default: GROUND
    output :outlines, :curve, access: :list
    output :holes, :curve, access: :grid
    compute do |i|
      f = i[:plane]
      pts = i[:mesh].verts.map { |p| p - f.z * (p - f.origin).dot(f.z) }
      faces = i[:mesh].triangles.filter_map do |tri|
        points = tri.map { |j| pts[j] }
        next if Poly.area_vector(points).length < EPS
        Curve.new(points, closed: true)
      end
      result = Fabrication.combine(faces, [], [], [], 'union')
      { outlines: result.map(&:first), holes: result.map(&:last) }
    end
  end

  node 'texture_mapping', 'Texture mapping', category: 'Finish', keywords: %w[uv image tile grain],
       doc: 'Apply an existing textured SketchUp material by name. Set the origin, tile size in mm and angle. Faces edge-on to the mapping plane keep default mapping. Connect directly to Output.' do
    input :mesh, :mesh
    input :material, :text
    input :plane, :plane, default: GROUND
    input :width, :number, default: 1000, min: 0.1
    input :height, :number, default: 1000, min: 0.1
    input :angle, :number, default: 0
    output :mesh, :mesh
    compute do |i|
      raise CricketError, 'Name a textured material' if i[:material].strip.empty?
      f = i[:plane].spin(i[:angle])
      i[:mesh].with(color: i[:material], mapping: [f.origin, f.point(i[:width], 0), f.point(0, i[:height])])
    end
  end

  node 'build_mesh', 'Build mesh', category: 'Meshes', keywords: %w[vertices indices faces],
       doc: 'Build from vertices and one row of zero-based indices per face. List each corner once, counterclockwise as seen from outside.' do
    input :vertices, :point, access: :list
    input :faces, :int, access: :grid
    output :mesh, :mesh
    compute do |i|
      pts = i[:vertices]
      raise CricketError, 'Give at least one face' if i[:faces].empty?
      i[:faces].each_with_index do |face, k|
        unless face.is_a?(Array) && face.size >= 3 && face.uniq.size == face.size && face.all? { |j| j.is_a?(Integer) && j.between?(0, pts.size - 1) }
          raise CricketError, "Check vertex indices on face #{k}"
        end
        points = face.map { |j| pts[j] }
        raise CricketError, "Face #{k} is degenerate or warped" unless Poly.area_vector(points).length > EPS && Poly.flat?(points)
      end
      Mesh.new(pts, i[:faces])
    end
  end

  node 'mesh_topology', 'Mesh topology', category: 'Meshes', keywords: %w[adjacent edges vertices neighbours],
       doc: 'Zero-based indices. Returns outer face loops, edge endpoints, faces per edge, neighbours per face and boundary edge indices. Hole edges count too.' do
    input :mesh, :mesh
    output :vertices, :point, access: :list
    output :faces, :int, access: :grid
    output :edges, :int, access: :grid
    output :edge_faces, :int, access: :grid
    output :neighbours, :int, access: :grid
    output :boundary, :int, access: :list
    compute do |i|
      m = i[:mesh]
      edges = Hash.new { |h, k| h[k] = [] }
      m.faces.each_index do |j|
        m.loops(j).each { |l| l.each_index { |k| edges[[l[k - 1], l[k]].minmax] << j } }
      end
      adj = Array.new(m.faces.size) { [] }
      border = []
      edges.each_value.with_index do |fs, k|
        raise CricketError, 'Too many faces on a single edge' if fs.size > 64
        border << k if fs.size == 1
        fs.each { |j| adj[j].concat(fs - [j]) }
      end
      { vertices: m.verts, faces: m.faces, edges: edges.keys, edge_faces: edges.values, neighbours: adj.map(&:uniq), boundary: border }
    end
  end

  node 'shell_solid', 'Shell solid', category: 'Solids', keywords: %w[hollow wall thickness],
       doc: 'Remove listed faces by zero-based index and thicken the remaining skin inward. Use a simple solid and a small thickness. Check for self-intersections at tight corners.' do
    input :mesh, :mesh
    input :openings, :int, access: :list, default: []
    input :thickness, :number, default: 2, min: 0.01
    output :mesh, :mesh
    compute do |i|
      m = i[:mesh]
      raise CricketError, 'Give a closed solid' unless m.closed?
      m = m.outward
      ids = m.faces.each_index.to_a
      raise CricketError, 'Check opening face numbers' unless (i[:openings] - ids).empty?
      keep = ids - i[:openings]
      raise CricketError, 'Keep at least one face' if keep.empty?
      holes = {}
      keep.each_with_index { |j, k| holes[k] = m.holes[j] if m.holes[j] }
      skin = Mesh.new(m.verts, keep.map { |j| m.faces[j] }, holes: holes, color: m.color, soften: m.soften).compact
      # Reject inverted offsets before writing them as apparently closed solids.
      pushes = Solids.corner_push(skin)
      inside = skin.verts.each_with_index.map { |v, j| v - pushes[j] * i[:thickness] }
      if skin.edges.any? { |a, b| (inside[a] - inside[b]).dot(skin.verts[a] - skin.verts[b]) <= 0 }
        raise CricketError, 'Wall thickness collapses an edge'
      end
      shell = Solids.thicken(skin, -i[:thickness], 0.0)
      raise CricketError, 'Check openings or reduce wall thickness' unless shell.closed? && shell.volume.positive? && shell.volume < m.volume
      shell
    end
  end
end
