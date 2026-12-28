# frozen_string_literal: true

module Cricket
  node 'fit_plane', 'Best-fit plane', category: 'Vectors', keywords: %w[least squares flatness],
       doc: 'Fit a plane through the average point. Returns projected points and signed distances in input order.' do
    input :points, :point, access: :list
    output :plane, :plane
    output :points, :point, access: :list
    output :distances, :number, access: :list
    output :maximum, :number
    compute do |i|
      pts = i[:points]
      raise CricketError, 'Give at least three points' if pts.size < 3
      mean = pts.sum(V3::O) / pts.size
      axis = pts.max_by { |p| p.distance(mean) } - mean
      raise CricketError, 'The points are collinear' if axis.zero? || pts.all? { |p| axis.cross(p - mean).length <= EPS * axis.length }
      f = Frame.from_normal(mean, Curve.new(pts).normal)
      ds = pts.map { |p| (p - mean).dot(f.z) }
      { plane: f, distances: ds, maximum: ds.map(&:abs).max, points: pts.zip(ds).map { |p, d| p - f.z * d } }
    end
  end

  node 'oriented_box', 'Best-fit bounding box', category: 'Measure', keywords: %w[oriented tight stock],
       doc: 'Fit an oriented box around a mesh using the stock directions of Parts list. This is an approximate fit. Margin grows each side.' do
    input :mesh, :mesh
    input :margin, :number, default: 0, min: 0
    output :box, :mesh
    output :plane, :plane
    output :size, :vector
    compute do |i|
      m = i[:mesh]
      raise CricketError, 'Use a mesh with faces' if m.faces.empty?
      frame = PartsList::Kind.new(m, nil, nil, 0.01).frame
      lo, hi = FrameTools.bounds(m.verts.map { |p| frame.local(p) })
      delta = V3.new(*Array.new(3, i[:margin]))
      lo -= delta
      hi += delta
      raise CricketError, 'Add a margin to a flat mesh' if (hi - lo).to_a.min < EPS
      { box: Solids.box(frame, lo.x, hi.x, lo.y, hi.y, lo.z, hi.z), plane: frame.at(lo.lerp(hi, 0.5)), size: hi - lo }
    end
  end

  node 'point_clusters', 'Point clusters', category: 'Vectors', keywords: %w[group cluster distance],
       doc: 'Connect points within the given radius. Each connected group gets a number from zero, in first appearance order.' do
    input :points, :point, access: :list
    input :radius, :number, default: 100, min: 0.0001
    output :groups, :point, access: :grid
    output :ids, :int, access: :list
    output :centres, :point, access: :list
    compute do |i|
      pts = i[:points]
      r = i[:radius].to_f
      cells = Hash.new { |h, k| h[k] = [] }
      coords = pts.map { |p| p.to_a.map { |x| (x / r).floor } }
      coords.each_with_index { |cell, j| cells[cell] << j }
      ids = Array.new(pts.size)
      groups = []
      steps = [-1, 0, 1].repeated_permutation(3).to_a
      pts.each_index do |j|
        next if ids[j]
        number = groups.size
        ids[j] = number
        todo = [j]
        todo.each do |k|
          x, y, z = coords[k]
          steps.each do |a, b, c|
            cells.fetch([x + a, y + b, z + c], nil)&.delete_if do |n|
              next true if ids[n]
              next false if pts[n].distance(pts[k]) > r
              ids[n] = number
              todo << n
              true
            end
          end
        end
        groups << todo.sort.map { |n| pts[n] }
      end
      { groups: groups, ids: ids, centres: groups.map { |g| g.sum(V3::O) / g.size } }
    end
  end

  node 'snap_geometry', 'Snap geometry', category: 'Transform', keywords: %w[grid target nearest magnet],
       doc: 'Move a whole object by its anchor to the nearest target point, or to a grid if no targets are given. Defaults to the centre of its bounds.' do
    input :geometry, :geometry
    input :anchor, :point, required: false
    input :targets, :point, access: :list, default: []
    input :step, :number, default: 100, min: 0.0001
    input :limit, :number, default: 0, min: 0, doc: '0 for no limit'
    output :geometry, :geometry
    output :move, :vector
    output :snapped, :bool
    compute do |i|
      p = i[:anchor]
      unless p
        lo, hi = FrameTools.bounds(FrameTools.points_of(i[:geometry]))
        raise CricketError, 'No points to snap' unless lo
        p = lo.lerp(hi, 0.5)
      end
      q = i[:targets].min_by { |t| t.distance(p) } || V3.new(*p.to_a.map { |v| (v / i[:step]).round * i[:step] })
      snap = i[:limit].zero? || p.distance(q) <= i[:limit]
      move = snap ? q - p : V3::O
      { geometry: i[:geometry].transform(Xform.translate(move)), move: move, snapped: snap }
    end
  end

  node 'multi_offset', 'Multi-offset', category: 'Curves', keywords: %w[parallel border inset],
       doc: 'Offset a planar curve at several signed distances from the original. Each row keeps all the pieces at one distance.' do
    input :curve, :curve
    input :distances, :number, access: :list, default: [10, 20, 30]
    output :pieces, :curve, access: :grid
    output :counts, :int, access: :list
    compute do |i|
      rows = i[:distances].map { |d| d.zero? ? [i[:curve]] : i[:curve].offsets(d) }
      { pieces: rows, counts: rows.map(&:size) }
    end
  end
end
