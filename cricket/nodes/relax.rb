# frozen_string_literal: true

require_relative '../geom/relax'

# Form finding: shapes that find their own balance, and repeated growth.
module Cricket
  module RelaxNodes
    KINDS = { 'shell' => { stretch: 1.15, load: 1.0, pressure: 0.0 }, 'sail' => { stretch: 0.6, load: 0.0, pressure: 0.0 },
              'cushion' => { stretch: 1.1, load: 0.0, pressure: 1.0 } }.freeze

    module_function

    # { point of the mesh => where it is held }
    def held(m, anchors, hold, kind, ctx)
      return Relax.snap(m.verts, anchors) if anchors.any?

      near = Relax.border(m)
      if near.empty?
        return {} if kind == 'cushion'

        raise CricketError, 'This mesh has no open border to hold it by. Connect Anchors, or choose cushion'
      end
      hold = kind == 'cushion' ? 'border' : 'corners' if hold == 'automatic'
      list = hold == 'corners' ? Relax.corners(m, near) : near.keys
      if list.empty?
        ctx.warn('The border has no corners, so all of it is held. Connect Anchors to choose')
        list = near.keys
      end
      list.to_h { |v| [v, m.verts[v]] }
    end

    def number(v) = v >= 1 ? v.round(1) : v.round(3)

    def report(ctx, r, size, rounds)
      moves = r[:moves]
      loose = r[:loose]
      advice = r[:rounds] < rounds ? 'This mesh is too fine to finish in reasonable time: make it coarser' : 'Give it more rounds'
      ctx.warn("Not settled yet: points still move #{number(moves)} mm a round. #{advice}") if moves > size * 3e-4
      return unless loose.positive?

      ctx.warn("#{loose == 1 ? 'One loose piece is' : "#{loose} loose pieces are"} not held anywhere and stay#{'s' if loose == 1} as before")
    end
  end

  node 'form_find', 'Hang, stretch or inflate', category: 'Surfaces',
       keywords: %w[kangaroo physics relax form finding funicular gaudi hanging chain vault shell tensile membrane sail tent inflate balloon pillow
                    cushion force density spring],
       doc: 'Lets a mesh or surface settle until every point is in balance. shell hangs it like a chain net and turns it over, ' \
            'so it stands in pure compression; sail pulls it tight; cushion blows it up. The lines of the mesh are the threads, ' \
            'so its pattern shapes the result.' do
    input :mesh, :mesh, doc: 'Mesh or surface. About 20 to 40 faces each way works well'
    input :anchors, :point, access: :list, default: [], doc: 'Points that hold it. The nearest corner of the mesh moves to each one. Left empty: see Hold'
    input :hold, :text, default: 'automatic', options: %w[automatic corners border],
                        doc: 'What to hold without anchors. automatic = the corners, and for a cushion the whole border'
    input :kind, :text, default: 'shell', options: RelaxNodes::KINDS.keys
    input :stretch, :number, required: false, min: 0.05, max: 10,
                             doc: 'Length of the lines compared with now. More than 1 rises higher, less than 1 pulls tighter. Left out: 1.15 for a shell, 0.6 for a sail, 1.1 for a cushion'
    input :load, :number, required: false, min: -1000, max: 1000,
                          doc: 'Weight. Lines give way about 1% at 1. It lifts a shell and pulls the others down; negative turns it round. Left out: 1 for a shell, otherwise 0'
    input :pressure, :number, required: false, min: -200, max: 200,
                              doc: 'Air pressure towards the side the faces look at. Above 20 it swells like rubber. Left out: 1 for a cushion, otherwise 0'
    input :edge, :number, default: 4, min: 0.01, max: 1000, doc: 'Strength of the open edges compared with the lines inside. High keeps the edge of a sail straighter'
    input :rounds, :int, default: 100, min: 1, max: 1000, doc: 'At most this many. It stops when nothing moves any more'
    output :mesh, :mesh
    output :lines, :curve, access: :list, doc: 'Every line of the net, for Struts or Pipe'
    output :forces, :number, access: :list, doc: 'Pull (or push, in a shell) in each line; the strongest is 1'
    output :held, :point, access: :list, doc: 'Where it is held'
    output :moves, :number, doc: 'How far points still moved in the last round, in mm'
    compute do |i, ctx|
      m = Relax.clean(i[:mesh])
      kind = i[:kind]
      usual = RelaxNodes::KINDS[kind]
      load = i[:load] || usual[:load]
      # Without any weight a slack net has no shape at all.
      load = 1e-3 if kind == 'shell' && load.abs < 1e-3
      load = -load unless kind == 'shell'
      held = RelaxNodes.held(m, i[:anchors], i[:hold], kind, ctx)
      r = Relax.form(m, held, stretch: (i[:stretch] || usual[:stretch]).to_f, load: load.to_f, pressure: (i[:pressure] || usual[:pressure]).to_f,
                              rounds: i[:rounds], edge: i[:edge].to_f, free: kind == 'cushion')
      ctx.warn('Every point is held, so nothing can move') if held.size == m.verts.size
      RelaxNodes.report(ctx, r, Relax.size_of(m.verts), i[:rounds])
      v = r[:verts]
      { mesh: m.rebuild(v, m.faces).with(soften: [m.soften, 30].max).flatten_faces,
        lines: r[:edges].map { |a, b| Curve.new([v[a], v[b]]) }, forces: r[:forces], held: held.values, moves: r[:moves] }
    end
  end

  node 'soap_film', 'Smallest surface', category: 'Surfaces',
       keywords: %w[minimal surface soap film catenoid membrane plateau millipede kangaroo smallest area bubble],
       doc: 'The surface with the smallest area between fixed borders, like a soap film in a wire. Start from any mesh with the right borders, ' \
            'for example Loft surface between two rings. A closed curve works too: set Detail to 3 or more.' do
    input :mesh, :mesh, doc: 'Mesh, surface or closed curve. Its open edges stay where they are'
    input :fixed, :point, access: :list, default: [], doc: 'More points to hold. The nearest corner of the mesh moves to each one'
    input :detail, :int, default: 0, min: 0, max: 5, doc: 'Splits the faces first, each level in 4'
    input :rounds, :int, default: 60, min: 1, max: 1000, doc: 'At most this many. It stops when nothing moves any more'
    output :mesh, :mesh
    output :area, :number, doc: 'Square mm'
    output :moves, :number, doc: 'How far points still moved in the last round, in mm'
    compute do |i, ctx|
      m = Relax.clean(i[:mesh])
      raise CricketError, 'This mesh has no open border, so its smallest surface is nothing at all. Connect a mesh with open edges, or Fixed points' if i[:fixed].empty? && Relax.border(m).empty?

      made = m.faces.size * (4**i[:detail])
      raise CricketError, "Detail #{i[:detail]} would make #{made} faces of this mesh. Use a lower Detail (at most 12000 faces)" if i[:detail].positive? && made > 12_000

      # Coarse first: each finer mesh then starts close to its answer.
      r = nil
      (i[:detail] + 1).times do |level|
        m = Relax.clean(Subdivide.run(m.rebuild(r[:verts], m.faces), 'flat', 1)) if level.positive?
        near = Relax.border(m)
        snap = Relax.snap(m.verts, i[:fixed])
        m = m.rebuild(m.verts.each_with_index.map { |p, k| near.key?(k) ? p : snap[k] || p }, m.faces)
        r = Relax.soap(m, near.merge(snap).to_h { |k, _| [k, true] }, i[:rounds])
      end
      out = m.rebuild(r[:verts], m.faces).with(soften: [m.soften, 30].max).flatten_faces
      size = Relax.size_of(m.verts)
      RelaxNodes.report(ctx, r, size, i[:rounds])
      least = m.edges.map { |a, b| r[:verts][a].distance(r[:verts][b]) }.min
      ctx.warn('The film has shrunk to a thread somewhere: the borders are too far apart') if least < size * 1e-5
      { mesh: out, area: out.area, moves: r[:moves] }
    end
  end

  node 'flatten_panels', 'Make panels flat', category: 'Surfaces',
       keywords: %w[planarize planarise planar quads pq mesh glass facade kangaroo coplanar rationalise flat panels],
       doc: 'Moves the points of a mesh a little until every panel is flat, so it can be cut from glass or sheet. Warp is how far the corners of a ' \
            'panel lie from its middle plane.' do
    input :mesh, :mesh, doc: 'Mesh of panels with four or more corners. Join panels into one mesh first'
    input :tolerance, :number, default: 0.01, min: 0.0001, doc: 'Largest warp allowed, in mm'
    input :keep_border, :bool, default: false, doc: 'Open edges stay where they are. Often there is then no flat answer for every panel'
    input :fixed, :point, access: :list, default: [], doc: 'Points to keep in place. The nearest corner of the mesh is held'
    input :rounds, :int, default: 30, min: 0, max: 500
    output :mesh, :mesh
    output :panels, :curve, access: :list, doc: 'Outline of each panel'
    output :before, :number, access: :list, doc: 'Warp of each panel before, in mm'
    output :after, :number, access: :list, doc: 'Warp of each panel after, in mm'
    output :moved, :number, doc: 'Farthest any point moved, in mm'
    compute do |i, ctx|
      m = Relax.clean(i[:mesh])
      before = Relax.warps(m)
      stay = Relax.snap(m.verts, i[:fixed]).transform_values { true }
      Relax.border(m).each_key { |v| stay[v] = true } if i[:keep_border]
      flat = m.rebuild(Relax.flatten(m, stay, i[:tolerance].to_f, i[:rounds]), m.faces)
      after = Relax.warps(flat)
      left = after.count { |w| w > i[:tolerance] }
      if left.positive?
        ctx.warn("#{left} of #{after.size} panels #{left == 1 ? 'is' : 'are'} still warped, by up to #{RelaxNodes.number(after.max)} mm. Hold fewer points, or use smaller panels")
      end
      thin = Relax.thin(flat) - Relax.thin(m)
      if thin.positive?
        ctx.warn("#{thin} panel#{'s' if thin > 1} became very thin: this pattern does not suit the shape there. Allow more warp, or let the panels follow the curves of the shape")
      end
      { mesh: flat.flatten_faces, panels: flat.faces.map { |f| Curve.new(flat.points_of(f), closed: true) }, before: before, after: after,
        moved: m.verts.each_index.map { |k| m.verts[k].distance(flat.verts[k]) }.max }
    end
  end

  node 'mesh_frame', 'Mesh to frame', category: 'Meshes',
       keywords: %w[weaverbird picture frame window wireframe lattice organic openings skeleton exoskeleton bones],
       doc: 'Cuts an opening in every face and keeps the rims joined, as one frame. Give it a thickness for a closed solid, then use Subdivide mesh ' \
            'to melt it into a smooth organic lattice.' do
    input :mesh, :mesh, doc: 'Any mesh, open or closed'
    input :amount, :number, access: :list, default: [0.3], min: 0, doc: 'Width of the rim. One value, or one for each face'
    input :measure, :text, default: 'share', options: %w[share distance], doc: 'share = part of the way to the middle of the face, 0 to 1. distance = mm, the same all round'
    input :thickness, :number, default: 0, min: 0, doc: '0 gives a sheet with openings, more gives a closed solid'
    output :mesh, :mesh
    output :openings, :curve, access: :list, doc: 'Outline of each opening, for glass'
    compute do |i|
      m = Relax.clean(i[:mesh])
      raise CricketError, 'There is no amount' if i[:amount].empty?
      raise CricketError, "This would make #{m.faces.sum(&:size) * 4} faces. Use a coarser mesh" if m.faces.sum(&:size) > 60_000

      widths = Values.fit(i[:amount], m.faces.size, 'Amount')
      raise CricketError, 'The amount must be more than 0' if widths.any? { |w| w <= 0 }

      share = i[:measure] == 'share'
      widths = widths.map { |w| [w, 0.95].min.to_f } if share
      frame, openings = Relax.frame(m, widths, share)
      frame = Solids.thicken(frame, -i[:thickness] / 2.0, i[:thickness] / 2.0) if i[:thickness].positive?
      { mesh: frame, openings: openings.map { |l| Curve.new(l, closed: true) } }
    end
  end

  node 'repeat_transform', 'Repeat and grow', category: 'Growth',
       keywords: %w[recursive loop anemone iterate growth spiral shrink stack tower array echo fractal],
       doc: 'Moves, turns and scales geometry again and again, each time starting from the last copy: shrinking spirals, shells, stacked twisting ' \
            'towers. The move shrinks and turns along. The original counts as the first. Solids become light copies.' do
    input :geometry, :geometry
    input :count, :int, default: 12, min: 0, max: 20_000
    input :move, :vector, default: [0, 0, 100], doc: 'From the first copy to the second'
    input :turn, :number, default: 0, doc: 'Degrees, for each step'
    input :axis, :vector, default: [0, 0, 1]
    input :scale, :number, default: 1, min: 0.001, max: 1000, doc: 'Size of each copy compared with the last. 0.9 shrinks'
    input :centre, :point, default: [0, 0, 0], doc: 'Turning and scaling happen about this point'
    output :geometry, :geometry, access: :list
    output :planes, :plane, access: :list, doc: 'The ground plane at the centre, carried along with every copy'
    compute do |i, ctx|
      raise CricketError, 'The axis has no length' if i[:axis].zero? && i[:turn] != 0

      axis = i[:axis].zero? ? V3::Z : i[:axis]
      step = Xform.translate(i[:move]) * Xform.rotate(i[:centre], axis, i[:turn]) * Xform.scale(i[:centre], i[:scale].to_f)
      size = [Relax.size_of(FrameTools.points_of(i[:geometry])), 1e-9].max
      at = Xform.identity
      grown = 1.0
      xforms = []
      i[:count].times do
        # Copies too small to see, or beyond any drawing, are left out.
        break if (i[:scale] < 1 && size * grown < 0.01) || size * grown > 1e9 || at.o.length > 1e10

        xforms << at
        at = step * at
        grown *= i[:scale]
      end
      ctx.warn("Stopped after #{xforms.size} copies: the next ones are too #{i[:scale] < 1 ? 'small' : 'large or too far away'}") if xforms.size < i[:count]
      ground = Frame.new(i[:centre])
      { geometry: Shapes.spread(i[:geometry], xforms), planes: xforms.map { |x| ground.transform(x) } }
    end
  end
end
