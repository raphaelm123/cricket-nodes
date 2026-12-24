# frozen_string_literal: true

require_relative '../geom/assembly'
require_relative '../geom/flock'
require_relative '../geom/polyhedra'

module Cricket
  node 'polyhedron', 'Polyhedron', category: 'Solids',
       keywords: %w[platonic archimedean catalan tetrahedron octahedron dodecahedron icosahedron cuboctahedron rhombicuboctahedron icosidodecahedron
                    snub truncated rhombic triakis pentakis bipyramid trapezohedron prism antiprism dual regular solid gem crystal dice football],
       doc: 'A solid with regular faces: the 5 Platonic and 13 Archimedean solids, prisms and antiprisms. All its edges are equally long. ' \
            'Partner gives the solid with a corner for every face: a cube becomes an octahedron, a cuboctahedron a rhombic dodecahedron ' \
            '(the Catalan solids), a prism a double pyramid.' do
    input :shape, :text, default: 'icosahedron', options: Polyhedra::NAMES
    input :partner, :bool, default: false, doc: 'The dual solid instead'
    input :size, :number, default: 500, doc: 'In mm'
    input :size_by, :text, default: 'radius', options: %w[radius edge], doc: 'radius: from the middle to the furthest corner. edge: length of the longest edge'
    input :sides, :int, default: 5, min: 3, max: 120, doc: 'Only for a prism and an antiprism'
    input :plane, :plane, default: GROUND
    input :stand, :bool, default: true, doc: 'On: it stands on the plane. Off: the plane goes through its middle'
    output :mesh, :mesh
    output :name, :text
    output :sides, :int, access: :list, doc: 'Number of sides of each face, for Colour faces'
    output :edge, :number, doc: 'Length of the longest edge'
    output :radius, :number, doc: 'From the middle to the furthest corner'
    compute do |i|
      Solids.positive!(i[:size], 'The size')
      m = Polyhedra.solid(i[:shape], i[:sides], i[:partner])
      edge = m.edges.map { |a, b| m.verts[a].distance(m.verts[b]) }.max
      k = i[:size] / (i[:size_by] == 'edge' ? edge : Polyhedra::WORK)
      raise CricketError, 'This size is too small. Edges must be at least 0.01 mm long' if edge * k < 0.01

      up = i[:stand] ? -m.verts.map(&:z).min : 0.0
      f = i[:plane]
      { mesh: Mesh.new(m.verts.map { |p| f.point(p.x * k, p.y * k, (p.z + up) * k) }, m.faces), sides: m.faces.map(&:size),
        name: i[:partner] ? Polyhedra::PARTNERS.fetch(i[:shape]) : i[:shape], edge: edge * k, radius: Polyhedra::WORK * k }
    end
  end

  node 'reshape_solid', 'Reshape solid', category: 'Solids',
       keywords: %w[conway operator polyhedron dual ambo rectify truncate kis stellate expand cantellate snub canonical goldberg facets spikes],
       doc: 'Makes a new solid from the faces, edges and corners of a closed one. dual: a corner for every face. ambo: cuts the corners off up to ' \
            'the middles of the edges. truncate: cuts them off less far. kis: a pyramid on every face. expand: moves the faces apart and fills ' \
            'the gaps. snub: the same with a twist. Use several after each other for endless patterns.' do
    input :mesh, :mesh, doc: 'A closed solid with few faces, such as a Polyhedron or a Box'
    input :operation, :text, default: 'truncate', options: Polyhedra::Conway::OPERATIONS
    input :amount, :number, required: false, doc: 'Leave out for the most even look. truncate: how much of each edge goes, 0 to 0.5. kis: height of the ' \
                                                  'pyramids compared to the edges, negative goes inwards. expand, snub: how much the faces shrink, 0 to 1'
    input :times, :int, default: 1, min: 0, max: 6
    input :round, :bool, default: false, doc: 'Moves the corners until all faces are flat and every edge touches the same ball. Not for shapes with a hole or a dent'
    output :mesh, :mesh
    output :sides, :int, access: :list, doc: 'Number of sides of each face, for Colour faces'
    compute do |i, ctx|
      m = i[:mesh]
      i[:times].times do
        c = Polyhedra::Conway.new(m)
        m = c.run(i[:operation], i[:amount])
        ctx.warn('The pyramids are lower than asked, so that they do not run into each other') if c.limited
      end
      m = Polyhedra::Conway.new(m).round if i[:round]
      m = m.with(soften: 0)
      flat = m.flatten_faces
      unless flat.equal?(m)
        ctx.warn("Some faces cannot be flat, so they are split into triangles#{'. Round makes them flat' unless i[:round]}")
      end
      { mesh: flat, sides: flat.faces.map(&:size) }
    end
  end

  node 'assembly_part', 'Part to assemble', category: 'Growth',
       keywords: %w[wasp fox module component connection socket plug joint discrete aggregation building block lego],
       doc: 'A part with the places where others can be joined to it, for Assemble. A connection is a plane whose normal points out of the part. ' \
            'Two parts meet normal against normal, with their y the same way. Leave the planes out to connect at the middles of flat faces.' do
    input :geometry, :geometry, access: :tree, doc: 'Everything connected here is one part'
    input :planes, :plane, access: :list, default: [], doc: 'Where others connect'
    input :faces, :text, default: 'every face', options: ['every face', 'ends', 'rim', 'broad sides'],
                         doc: 'Only without planes. ends: both ends of a long part. rim: all but the two broad sides, for tiles'
    input :kinds, :text, access: :list, default: [], doc: 'A name for each connection, such as A or plug, or one for all. Leave out to number them from 0'
    input :name, :text, default: 'Part'
    input :collision, :mesh, required: false, doc: 'A simpler or smaller solid to test for collisions with. Leave out to use the shape itself'
    output :part, :any
    output :planes, :plane, access: :list, doc: 'The connections, in the order of Kinds'
    output :kinds, :text, access: :list
    compute do |i, ctx|
      piece, notes = Assembly.part(i[:name], [i[:geometry]].flatten.compact, i[:planes], i[:faces], i[:kinds], i[:collision])
      notes.each { |n| ctx.warn(n) }
      { part: piece, planes: piece.joints, kinds: piece.kinds }
    end
  end

  node 'assemble', 'Assemble', category: 'Growth',
       keywords: %w[wasp fox aggregation aggregate discrete combinatorial grow snap stack modules blocks coral branching stochastic],
       doc: 'Snaps many copies of a few parts together at their connections, without letting them run into each other. The first part goes on ' \
            'the start plane, and each new one is joined to a free connection. Make the parts with Part to assemble. The same seed gives the same result.' do
    input :parts, :any, access: :list, doc: 'From Part to assemble. The first one is where it starts'
    input :count, :int, default: 200, min: 1, max: 5000
    input :rules, :text, default: '', doc: 'Which kinds go together, such as "A_B, B_A": A_B joins the B of a new part to a free A. ' \
                                           'With the name of the part: beam.A_node.B. Leave empty to allow everything'
    input :grow, :text, default: 'random', options: %w[random compact direction guide],
                        doc: 'random: anywhere. compact: close to the start. direction: as far that way as it can. guide: close to the guide'
    input :direction, :vector, default: [0, 0, 1], doc: 'For grow = direction'
    input :guide, :geometry, access: :list, default: [], doc: 'For grow = guide: points, curves, surfaces or solids'
    input :wander, :number, default: 0.2, min: 0, max: 5, doc: 'How freely it strays from the best place. 0 is strict. Not used with random'
    input :turns, :number, access: :list, default: [0], doc: 'Angles a new part may be turned at its connection, in degrees, such as 0, 90, 180, 270. Anticlockwise as you look at the connection'
    input :shares, :number, access: :list, default: [], doc: 'How often each part is used: 3 and 1 gives three times as many of the first. Used with random'
    input :start, :plane, access: :list, default: GROUND, doc: 'Several planes start several clusters that grow at the same time'
    input :boundary, :mesh, required: false, doc: 'A closed solid. Every part stays inside'
    input :obstacles, :geometry, access: :list, default: [], doc: 'Solids or surfaces that nothing may touch'
    input :overlap, :number, default: 1, min: 0.001, doc: 'Parts may run into each other this far, in mm. Touching is always fine'
    input :seed, :int, default: 1
    output :copies, :geometry, access: :list, doc: 'The parts, in the order they were added'
    output :planes, :plane, access: :list, doc: 'Where each part stands: the ground plane it was drawn on, moved along'
    output :which, :int, access: :list, doc: 'Which of the parts each copy is, from 0'
    output :parents, :int, access: :list, doc: 'The number of the copy that each was joined to. -1 for a first one'
    output :links, :curve, access: :list, doc: 'A line from the middle of each part to the middle of the one it was joined to'
    output :steps, :int, access: :list, doc: 'How many joints each lies away from the start, for colours'
    output :free, :plane, access: :list, doc: 'Connections that nothing is joined to'
    compute do |i, ctx|
      pieces = i[:parts]
      raise CricketError, 'Connect one or more parts from Part to assemble' if pieces.empty? || !pieces.all?(Assembly::Piece)
      raise CricketError, 'There is no start plane' if i[:start].empty?
      raise CricketError, 'Give at least one angle in Turns' if i[:turns].empty?
      raise CricketError, 'The boundary must be a closed solid' if i[:boundary] && !i[:boundary].weld(1e-3).closed?

      shares = i[:shares].empty? ? nil : Values.fit(i[:shares], pieces.size, 'Shares').map(&:to_f)
      raise CricketError, 'Shares must be 0 or more, and not all 0' if shares && (shares.any?(&:negative?) || shares.sum.zero?)

      first = i[:start][0].origin
      score = case i[:grow]
              when 'compact' then i[:start].size == 1 ? ->(p) { p.distance(first) } : Assembly.nearness(i[:start].map(&:origin))
              when 'direction'
                raise CricketError, 'The direction has no length' if i[:direction].zero?

                way = i[:direction].normalize
                ->(p) { -p.dot(way) }
              when 'guide'
                raise CricketError, 'Connect a guide, or choose another way to grow' if i[:guide].empty?

                Assembly.nearness(i[:guide].flat_map { |g| g.is_a?(Instance) ? FrameTools.bake(g) : [g] })
              end
      walls = i[:obstacles].flat_map { |g| g.is_a?(Instance) ? FrameTools.bake(g) : [g] }.map { |g| Assembly::Wall.new(Coerce.convert(g, :mesh)) }
      b = Assembly::Builder.new(pieces, rules: Assembly.rules(i[:rules], pieces), turns: i[:turns], shares: shares, slack: i[:overlap].to_f,
                                        wander: i[:wander].to_f, boundary: i[:boundary] && Assembly::Wall.new(i[:boundary]), obstacles: walls,
                                        seed: i[:seed], score: score)
      parts = b.run(i[:start], i[:count]).parts
      raise CricketError, "The first part does not fit at the start#{'. Move the start, or make the boundary larger' if i[:boundary]}" if parts.empty?

      begun = parts.count { |p| p.parent.negative? }
      ctx.warn("Only #{begun} of #{i[:start].size} starts have room for a part") if begun < [i[:start].size, i[:count]].min
      if parts.size < i[:count]
        why = if b.tired? then 'finding room takes too long. Use a simpler shape, fewer connections or more room'
              elsif b.stuck? then 'every way to join a part runs into the part it is joined to. Check that the connections lie on the outside with their normals pointing outwards, or allow more overlap'
              else 'there is no room for more. Try other rules, turns or another seed'
              end
        ctx.warn("#{parts.size} of #{i[:count]} parts were placed: #{why}")
      end
      middles = parts.map { |p| pieces[p.piece].box.middle.transform(Assembly.xform(p.place)) }
      { copies: parts.map { |p| Instance.new(pieces[p.piece].shape, Assembly.xform(p.place), name: pieces[p.piece].name) },
        planes: parts.map { |p| Assembly.frame(p.place) }, which: parts.map(&:piece), parents: parts.map(&:parent),
        links: parts.each_index.filter_map { |k| Curve.new([middles[parts[k].parent], middles[k]]) unless parts[k].parent.negative? },
        steps: parts.map(&:step), free: b.loose.map(&:last) }
    end
  end

  node 'flock', 'Flock', category: 'Growth',
       keywords: %w[boids swarm agents birds fish trails paths crowd steering separation alignment cohesion slime stigmergy lines sculpture],
       doc: 'Things that move together like birds or fish, and the trails they leave. Each looks at the others within Sight: it keeps its distance, ' \
            'goes the same way and stays with them. They can circle round points and curves, follow the trails of others, stay in a box, or ' \
            'move over a surface. Wire the trails into Pipe or Beam along curve.' do
    input :starts, :point, access: :list, default: [], doc: 'One mover for each point. Leave out to spread Count of them by chance, in the box or on the surface'
    input :count, :int, default: 60, min: 1, max: 5000, doc: 'Only without starts'
    input :steps, :int, default: 150, min: 1, max: 5000
    input :step, :number, default: 40, doc: 'Length of each step in mm'
    input :direction, :vector, access: :list, default: [], doc: 'Way they set off: one for all, or one each. Leave out for any way'
    input :sight, :number, default: 600, doc: 'How far each one sees, in mm'
    input :space, :number, default: 150, min: 0, doc: 'Distance they keep from each other, in mm'
    input :separation, :number, default: 1, min: 0, max: 10, doc: 'How strongly they keep that distance'
    input :alignment, :number, default: 1, min: 0, max: 10, doc: 'How strongly they go the same way'
    input :cohesion, :number, default: 1, min: 0, max: 10, doc: 'How strongly they stay together'
    input :attractors, :geometry, access: :list, default: [], doc: 'Points and curves. Each mover goes for the nearest'
    input :attraction, :number, default: 1, min: -10, max: 10, doc: 'Negative pushes them away'
    input :orbit, :number, default: 0, min: -10, max: 10, doc: 'Makes them circle round the attractors, along the way in or out'
    input :follow, :number, default: 0, min: 0, max: 10, doc: 'How strongly they follow the trails of others. The trails gather into strands'
    input :wander, :number, default: 0.5, min: 0, max: 10, doc: 'Strength of the winds that blow them about'
    input :wind_size, :number, default: 1500, doc: 'Size of those winds in mm. Larger is calmer'
    input :turn, :number, default: 15, min: 0.1, max: 180, doc: 'Sharpest turn in one step, in degrees. Low gives long, smooth trails'
    input :box, :geometry, access: :list, default: [], doc: 'They stay inside the box around this shape'
    input :surface, :geometry, required: false, doc: 'A surface or mesh to move on'
    input :seed, :int, default: 1
    output :trails, :curve, access: :list
    output :ends, :plane, access: :list, doc: 'Where each one ended. The normal is the way it was going, to place a shape on'
    output :directions, :vector, access: :list
    compute do |i|
      %i[step sight wind_size].each { |k| Solids.positive!(i[k], Registry['flock'].inputs[k].label) }
      ground = i[:surface] && Flock.ground(i[:surface])
      box = i[:box].empty? ? nil : FrameTools.bounds(FrameTools.points_of(i[:box]))
      rng = Rng.new(i[:seed])
      starts = i[:starts]
      if starts.empty?
        box ||= [V3.new(-2000, -2000, 0), V3.new(2000, 2000, 2500)] unless ground
        starts = Array.new(i[:count]) { ground ? ground.any(rng) : V3.new(*box[0].to_a.zip(box[1].to_a).map { |a, b| rng.between(a, b) }) }
      end
      n = starts.size
      raise CricketError, "#{n} movers and #{i[:steps]} steps are too many. Use at most #{Flock::MOST} together, for example 300 x 1000" if n * i[:steps] > Flock::MOST

      ways = i[:direction].empty? ? Array.new(n) { rng.direction } : Values.fit(i[:direction], n, 'Direction').map(&:normalize)
      raise CricketError, 'A direction has no length' if ways.any?(&:zero?)

      targets = i[:attractors].flat_map do |g|
        case g
        when V3 then [g]
        when Curve then g.closed ? [g] : [g.clean]
        else raise CricketError, "Attractors must be points or curves, not #{Coerce.describe(g)}"
        end
      end
      habits = Flock::Habits.new(step: i[:step].to_f, turn: i[:turn], sight: i[:sight].to_f, space: i[:space].to_f, apart: i[:separation],
                                 align: i[:alignment], together: i[:cohesion], pull: i[:attraction], orbit: i[:orbit], follow: i[:follow],
                                 wander: i[:wander], swirl: i[:wind_size].to_f, seed: i[:seed])
      f = Flock.new(starts, ways, habits, targets: targets, box: box, ground: ground).run(i[:steps])
      raise CricketError, 'The numbers are too large to use. Check the sizes' unless f.trails.all? { |t| t.last.finite? }

      { trails: f.trails.map { |t| Curve.new(t, smooth: true) }, ends: f.trails.each_with_index.map { |t, k| Frame.from_normal(t.last, f.headings[k]) },
        directions: f.headings }
    end
  end
end
