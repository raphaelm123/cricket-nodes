# frozen_string_literal: true

require_relative '../geom/frame_tools'
require_relative '../geom/surface_map'

# Fitting things onto surfaces: modules, drawings, scattered points and dropped curves.
module Cricket
  node 'morph_to_surface', 'Fit module to surface', category: 'Surfaces',
       keywords: %w[box_morph surface_morph twisted_box paneling lunchbox facade cladding tile pattern component wrap],
       doc: 'Repeats a module over a surface and bends it into every cell, so that neighbours meet exactly and closed surfaces join up. ' \
            'Draw the module lying on the ground: its x goes along u, its y along v and its height away from the surface. ' \
            'For many equal copies that need not bend, Place copies is lighter.' do
    input :module, :mesh, access: :list, doc: 'One module, or several to use in turn. Join the parts of one module with Join meshes first'
    input :surface, :surface
    input :u, :int, default: 10, min: 1, max: 1000, doc: 'Modules along u'
    input :v, :int, default: 10, min: 1, max: 1000, doc: 'Rows of modules'
    input :height, :number, access: :list, default: [0],
          doc: '0 keeps the height as drawn; below 0 goes to the other side. Also takes one number for each cell, or one for each corner of the ' \
               'cells, row by row, for a height that changes smoothly'
    input :alternate, :text, default: 'none', options: SurfaceMap::TURNS.keys,
          doc: 'Turns or mirrors every second module. "mirror to match" mirrors them so that any pattern meets its own image at every joint'
    input :detail, :int, default: 0, min: 0, max: 40,
          doc: 'Cuts long faces so they follow the curve: 4 cuts a cell in 4 each way, 1 cuts nothing, 0 chooses from how much the surface bends'
    input :index, :int, access: :list, default: [], doc: 'With several modules: which one goes in each cell (0 is the first)'
    input :join, :bool, default: false, doc: 'Also make the Joined output'
    output :meshes, :mesh, access: :list, doc: 'One mesh per cell, row by row'
    output :joined, :mesh, doc: 'All modules as one mesh, without the walls between neighbours. Only when Join is on'
    output :uv, :point, access: :list, doc: 'Middle of each cell on the surface as (u, v, 0), both 0 to 1'
    compute do |i, ctx|
      s = i[:surface]
      nu = i[:u]
      nv = i[:v]
      raise CricketError, 'There is no module' if i[:module].empty?
      raise CricketError, "That is #{nu * nv} modules. Use at most 40000" if nu * nv > 40_000

      if i[:alternate] != 'none' || (i[:module].size > 1 && i[:index].empty?)
        if s.closed_u && nu.odd?
          nu += 1
          ctx.warn("Modules along u rounded up to #{nu} so the pattern meets itself")
        end
        if s.closed_v && nv.odd?
          nv += 1
          ctx.warn("Rows rounded up to #{nv} so the pattern meets itself")
        end
      end
      hs = i[:height]
      raise CricketError, 'The height is an empty list' if hs.empty?

      index = i[:index].empty? ? [] : Values.fit(i[:index], nu * nv, 'Index')
      meshes, joined = SurfaceMap.morph(s, i[:module], nu, nv, heights: hs.size == 1 && hs[0].zero? ? nil : hs, turn: i[:alternate],
                                                               detail: i[:detail], index: index, join: i[:join])
      gone = meshes.count(nil)
      ctx.warn("#{gone} cells are too small for a module") if gone.positive?
      { meshes: meshes, joined: joined, uv: Array.new(nu * nv) { |c| V3.new(((c % nu) + 0.5) / nu, ((c / nu) + 0.5) / nv, 0) } }
    end
  end

  node 'map_to_surface', 'Map onto surface', category: 'Surfaces',
       keywords: %w[map_to_srf surface_morph flow sporph wrap project pattern text uv engrave],
       doc: 'Lays a flat drawing on a surface: curves, points, meshes or solids drawn on the ground. x becomes u, y becomes v, and z becomes ' \
            'the height above the surface. The rectangle round the whole drawing covers the surface, unless you give its size. ' \
            'Long lines and faces are divided so that they follow the curve.' do
    input :geometry, :geometry, access: :tree, doc: 'Everything here counts as one drawing'
    input :surface, :surface
    input :width, :number, default: 0, min: 0, doc: 'Width of the drawing area, along x. 0 uses the drawing itself'
    input :depth, :number, default: 0, min: 0, doc: 'Depth of the drawing area, along y. 0 uses the drawing itself'
    input :corner, :point, required: false, doc: 'Lowest corner of the drawing area. Left empty, the corner of the drawing itself'
    input :repeat_u, :int, default: 1, min: 1, max: 500, doc: 'How many times the drawing is repeated along u'
    input :repeat_v, :int, default: 1, min: 1, max: 500
    output :geometry, :geometry, doc: 'In the same order as the drawing. Repeats follow one after another in one list'
    output :planes, :plane, access: :list, doc: 'For drawn points: a plane at each, x along u, z away from the surface. For Place copies'
    compute do |i, ctx|
      leaves = [i[:geometry]].flatten.compact
      raise CricketError, 'There is nothing to map' if leaves.empty?

      lo, hi = FrameTools.bounds(SurfaceMap.finite!(FrameTools.points_of(leaves)))
      raise CricketError, 'The drawing is empty' unless lo

      at = i[:corner] || lo
      x, w = [at.x, i[:width]]
      y, d = [at.y, i[:depth]]
      w, d = [[w, hi.x - lo.x], [d, hi.y - lo.y]].map { |given, own| given.zero? ? own : given }
      # A drawing without width or depth goes in the middle.
      if w < 1e-9
        w = 1.0
        x = at.x - 0.5
        ctx.warn('The drawing has no width, so it is placed in the middle. Set a width to change that')
      end
      if d < 1e-9
        d = 1.0
        y = at.y - 0.5
        ctx.warn('The drawing has no depth, so it is placed in the middle. Set a depth to change that')
      end
      ru = i[:repeat_u]
      rv = i[:repeat_v]
      raise CricketError, "This makes more than #{SurfaceMap::MOST_POINTS} points. Use fewer repeats or a simpler drawing" if ru * rv * leaves.size > SurfaceMap::MOST_POINTS

      wrap = SurfaceMap::Wrap.new(i[:surface], [x, y], w, d, [ru, rv])
      copies = Array.new(ru * rv) { |c| Bending.each_leaf(i[:geometry]) { |g| wrap.lay(g, [c % ru, c / ru]) } }
      out = copies.size == 1 ? copies[0] : copies.flat_map { |c| c.is_a?(Array) ? c : [c] }
      { geometry: out, planes: wrap.planes }
    end
  end

  node 'surface_patch', 'Part of a surface', category: 'Surfaces',
       keywords: %w[isotrim subsurface sub_surface trim crop domain split piece],
       doc: 'The piece of a surface between two u and two v values, still a surface. Give lists of values for several pieces.' do
    input :surface, :surface
    input :u_from, :number, default: 0, doc: '0 is the start of the surface, 1 the end'
    input :u_to, :number, default: 0.5, doc: 'Where the surface closes on itself, a value below From goes on through the seam'
    input :v_from, :number, default: 0
    input :v_to, :number, default: 1
    output :surface, :surface
    compute { |i| SurfaceMap.patch(i[:surface], i[:u_from], i[:u_to], i[:v_from], i[:v_to]) }
  end

  node 'scatter_on', 'Scatter on', category: 'Surfaces',
       keywords: %w[populate_geometry populate random points distribute trees rivets poisson spread],
       doc: 'Random points spread evenly by area over a surface, mesh or solid, with a smallest distance between them. ' \
            'Wire the planes into Place copies to put something on each.' do
    input :geometry, :geometry, doc: 'Surface, mesh or solid. Points on a surface lie on the true curved shape'
    input :count, :int, default: 200, min: 0, max: 20_000
    input :spacing, :number, default: 0, min: 0, doc: 'Smallest straight distance between two points. There may be fewer points when they no longer fit'
    input :seed, :int, default: 1
    input :align, :text, default: 'surface', options: %w[surface upright], doc: 'Way the planes stand: square to the surface, or straight up'
    input :random_turn, :bool, default: false, doc: 'Turns every plane by chance about its own normal'
    output :points, :point, access: :list
    output :normals, :vector, access: :list
    output :planes, :plane, access: :list
    output :uv, :point, access: :list, doc: 'Position of each point as (u, v, 0). Only for a surface'
    compute do |i, ctx|
      target = SurfaceMap::Target.new(i[:geometry])
      hits = SurfaceMap.scatter(target, i[:count], i[:spacing], i[:seed])
      SurfaceMap.finite!(hits.map(&:point))
      ctx.warn("Only #{hits.size} of #{i[:count]} points fit with this spacing") if hits.size < i[:count]
      rng = Rng.new(i[:seed] + 7919)
      planes = hits.map do |h|
        f = i[:align] == 'upright' ? Frame.new(h.point) : h.frame
        i[:random_turn] ? f.spin(rng.float * 360) : f
      end
      { points: hits.map(&:point), normals: hits.map(&:normal), planes: planes, uv: hits.filter_map { |h| h.uv && V3.new(*h.uv, 0) } }
    end
  end

  node 'drop_onto', 'Drop onto', category: 'Transform',
       keywords: %w[project_point project_curve pull_point pull_curve mesh_ray surface_closest_point terrain drape snap land],
       doc: 'Moves points and curves along a direction until they land on a mesh, solid or surface. Curves are divided finely so that they ' \
            'follow it. Other shapes move as a whole until the middle of their underside lands. What misses leaves a gap.' do
    input :geometry, :geometry, access: :tree, doc: 'Points, curves, or whole shapes'
    input :onto, :geometry, doc: 'Mesh, solid or surface to land on'
    input :direction, :vector, default: [0, 0, -1]
    input :way, :text, default: 'direction', options: ['direction', 'either way', 'nearest'],
          doc: 'either way also looks backwards; nearest ignores the direction and goes to the closest place'
    input :step, :number, default: 0, min: 0, doc: 'Distance between the points of a dropped curve. 0 chooses from the target'
    output :geometry, :geometry, doc: 'In the same order. A curve that lands only in parts gives a list of its pieces'
    output :hit, :bool, doc: 'Whether it landed. For a curve: whether all of it landed'
    output :planes, :plane, doc: 'Plane where each point or shape landed, z looking back. For a curve, one at each of its points'
    compute do |i, ctx|
      raise CricketError, 'There is nothing to drop' if [i[:geometry]].flatten.compact.empty?

      drop = SurfaceMap::Drop.new(SurfaceMap::Target.new(i[:onto]), i[:direction], i[:way], i[:step])
      missed = 0
      done = Bending.each_leaf(i[:geometry]) do |g|
        SurfaceMap.finite!(FrameTools.points_of(g))
        r = drop.move(g)
        missed += 1 unless r[1]
        SurfaceMap::Landed.new(*r)
      end
      ctx.warn("#{missed} did not land, or only partly") if missed.positive?
      { geometry: Bending.each_leaf(done, &:geometry), hit: Bending.each_leaf(done, &:hit), planes: Bending.each_leaf(done, &:planes) }
    end
  end
end
