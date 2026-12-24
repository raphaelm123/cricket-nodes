# frozen_string_literal: true

require_relative '../geom/along'

module Cricket
  node 'follow_me', 'Follow Me', category: 'Solids',
       keywords: ['extrude along', 'sweep', 'profile', 'moulding', 'rail', 'tube', 'hollow section', 'frame', 'native', 'procedural', 'path'],
       doc: "SketchUp's own Follow Me: runs a profile along a path, with sharp mitred corners. A curve inside the profile makes it hollow, so a tube needs two circles. " \
            'Draw the profile on the XY plane around the origin: the origin follows the path, x points right and y up. For twisting, tapering or hundreds of bars, use Sweep or Pipe: those are quicker.' do
    input :profile, :curve, access: :list, doc: 'One closed curve, and closed curves inside it for the hollows'
    input :path, :curve, doc: 'Straight or bent, open or closed'
    input :round, :number, default: 0, min: 0, label: 'Round corners', doc: 'Radius for the corners of the path. 0 keeps them sharp'
    output :mesh, :mesh
    output :length, :number, doc: 'Of the path, in mm'
    compute do |i|
      raise CricketError, 'There is no profile' if i[:profile].empty?
      raise CricketError, 'The profile must be a closed curve' unless i[:profile].all?(&:closed?)

      outer, *holes = i[:profile].sort_by { |c| -Poly.area_2d(c.points.map { |p| [p.x, p.y] }).abs }
      rim = outer.points.map { |p| [p.x, p.y] }
      raise CricketError, 'Draw the profile on the XY plane (seen from above)' if Poly.area_2d(rim).abs < 1e-6
      raise CricketError, 'The other curves must lie inside the largest one. Use one Follow Me for each profile' unless holes.all? { |h| h.points.all? { |p| Poly.inside_2d?(rim, p.x, p.y) } }

      path = i[:path]
      path = path.fillet(i[:round], 15.0) if i[:round].positive? && !path.smooth
      { mesh: Along.follow([outer, *holes].map { |c| c.points.map { |p| [p.x, p.y] } }, path.points, closed: path.closed?, soften: outer.smooth || path.smooth || i[:round].positive? ? 30 : 0),
        length: path.length }
    end
  end

  node 'copy_along', 'Copy Along', category: 'Transform',
       keywords: ['array', 'path', 'fence', 'posts', 'lamps', 'trees', 'spacing', 'gap', 'native', 'procedural', 'distribute', 'repeat'],
       doc: "SketchUp's own Copy Along: copies along a path by number, by distance or with a gap between them, over the whole path, on every side or only at the corners. " \
            'Draw the shape at the origin with its x along the path.' do
    input :geometry, :geometry, access: :tree
    input :path, :curve
    input :where, :text, default: 'whole path', options: ['whole path', 'every side', 'corners'], doc: 'every side starts again at each corner'
    input :by, :text, default: 'number', options: %w[number distance gap], label: 'Spaced by', doc: 'distance: from one copy to the next. gap: the space left between two copies'
    input :count, :int, default: 5, min: 1, max: Along::MOST, label: 'Number'
    input :distance, :number, default: 500, min: 0, doc: 'mm. The distance or the gap'
    input :exact, :bool, default: false, label: 'Keep exactly', doc: 'Off: the distance is stretched a little, so that the last copy ends up at the end'
    input :turn, :text, default: 'road', options: %w[road turn keep], doc: 'road: turns and climbs with the path. turn: stays upright, as on stairs. keep: does not turn'
    input :start, :number, default: 0, min: 0, label: 'Free at start', doc: 'mm of the path without copies'
    input :end, :number, default: 0, min: 0, label: 'Free at end'
    output :copies, :geometry, access: :list
    output :planes, :plane, access: :list, doc: 'Where each copy is'
    output :count, :int
    compute do |i|
      parts = [i[:geometry]].flatten.compact
      raise CricketError, 'There is no shape to copy' if parts.empty?

      size = 0.0
      if i[:by] == 'gap'
        xs = parts.flat_map { |g| g.is_a?(Instance) ? FrameTools.bake(g) : [g.is_a?(Surface) ? g.to_mesh : g] }.flat_map { |g| g.is_a?(Curve) ? g.points : g.is_a?(Mesh) ? g.verts : [g] }.map(&:x).minmax
        size = xs[1] - xs[0]
      end
      xs = Along.places(i[:path].points, closed: i[:path].closed?, each: i[:where], by: i[:by], count: i[:count], distance: i[:distance], size: size, exact: i[:exact],
                                         orientation: i[:turn], from: i[:start], to: i[:end])
      { copies: Shapes.copies(parts, xs), planes: xs.map { |x| Frame.new(x.point(V3::O), x.vector(V3::X), x.vector(V3::Y)) }, count: xs.size }
    end
  end
end
