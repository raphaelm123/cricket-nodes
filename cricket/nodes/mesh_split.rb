# frozen_string_literal: true

require_relative '../geom/mesh_split'

module Cricket
  node 'split_mesh', 'Split mesh into pieces', category: 'Meshes',
       keywords: ['segment', 'segmentation', 'patches', 'cluster', 'partition', 'explode mesh', 'charts', 'kmeans', 'lloyd', 'parts', 'ivy', 'ngon', 'clothing', 'panels', 'crease', 'unweld'],
       doc: 'Divides the faces of a mesh over pieces that can each be made: at its sharp edges, into a number of patches of about equal size, by the way the faces look, or into pieces ' \
            'that are nearly flat. The faces stay as they are. Wire Pieces into Unfold with tabs, or Colour numbers into Colour by value.' do
    input :mesh, :mesh
    input :by, :text, default: 'patches', options: %w[patches crease direction flatness numbers],
                      doc: 'patches: a number of compact pieces. crease: cut at edges sharper than Angle. direction: faces that look the same way. ' \
                           'flatness: no face leans more than Angle from the direction of its piece. numbers: touching faces with the same number'
    input :count, :int, default: 8, min: 1, max: 1000, label: 'Patches', doc: 'For patches: how many'
    input :angle, :number, default: 30, min: 0, max: 180, doc: 'Degrees, for crease and flatness'
    input :points, :point, access: :list, default: [], doc: 'For patches: one starts near each of these points, instead of Patches'
    input :directions, :vector, access: :list, default: [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]], doc: 'For direction. Left out: the six sides of a box'
    input :numbers, :number, access: :list, default: [], doc: 'For numbers: one for each face, in face order. For example distances from Distance over a mesh, rounded'
    input :smallest, :number, default: 0, min: 0, max: 1, doc: 'Pieces smaller than this share of an average piece join a neighbour. 0.2 clears away crumbs'
    input :seed, :int, default: 1, doc: 'For patches: another division'
    output :pieces, :mesh, access: :list, doc: 'From the bottom up'
    output :numbers, :int, access: :list, doc: 'The piece of each face, from 1. For Colour faces'
    output :borders, :curve, access: :list, doc: 'Lines between the pieces'
    output :planes, :plane, access: :list, doc: 'On the middle of each piece, looking outwards. For Label as lines'
    output :tints, :int, access: :list, label: 'Colour numbers', doc: 'A small number for each piece, from 0. Pieces that touch never have the same one'
    compute do |i, ctx|
      g = FaceGraph.new(i[:mesh])
      n = g.count
      raise CricketError, "This mesh has #{n} faces. Use at most 50000" if n > 50_000

      piece = case i[:by]
              when 'crease' then MeshPieces.by_crease(g, i[:angle])
              when 'flatness' then MeshPieces.by_flatness(g, [i[:angle], 179].min)
              when 'direction'
                ways = i[:directions]
                raise CricketError, 'A direction needs a length' if ways.empty? || ways.any?(&:zero?)

                MeshPieces.by_direction(g, ways)
              when 'numbers'
                raise CricketError, "Numbers has #{i[:numbers].size} values, but the mesh has #{n} faces" if i[:numbers].size != n

                MeshPieces.by_number(g, i[:numbers])
              else
                near = i[:points].map { |p| g.centres.each_index.min_by { |f| g.centres[f].distance(p) } }.uniq
                count = near.empty? ? i[:count] : near.size
                ctx.warn("The mesh has only #{n} faces, so there are no more pieces than that") if count > n
                MeshPieces.by_patches(g, [count, n].min, seeds: near, seed: i[:seed])
              end
      piece = MeshPieces.without_small(g, piece, i[:smallest]) if i[:smallest].positive?
      piece = MeshPieces.in_order(g, piece)
      members = piece.each_index.group_by { |f| piece[f] }.sort.map(&:last)
      if i[:by] == 'patches' && i[:smallest].zero?
        asked = near.empty? ? [i[:count], n].min : near.size
        ctx.warn("The mesh has loose parts, so there are #{members.size} pieces") if members.size > asked
      end
      { pieces: MeshPieces.meshes(i[:mesh], piece), numbers: piece.map { |k| k + 1 }, borders: MeshPieces.borders(g, piece).values.flatten(1),
        planes: members.map { |fs| MeshPieces.plane(g, fs) }, tints: MeshPieces.tints(g, piece) }
    end
  end

  node 'mesh_distance', 'Distance over a mesh', category: 'Meshes',
       keywords: ['geodesic', 'shortest path', 'shortest walk', 'heat method', 'distance field', 'walk', 'route', 'ant', 'isolines', 'stripes', 'travel', 'fast marching', 'string'],
       doc: 'How far every spot of a mesh is from the nearest of some points, measured along the surface as an ant would walk, and the shortest ways over the surface as curves. ' \
            'Exact on a flat mesh; over edges and bends the distances are usually within one percent, at most some five. The ways are straightened afterwards, so their lengths are better still. Wire At faces into Colour faces, or Rings into Pipe.' do
    input :mesh, :mesh
    input :from, :point, access: :list, doc: 'The nearest spot on the mesh counts'
    input :to, :point, access: :list, default: [], doc: 'One way for each of these points, to the nearest point of From'
    input :spacing, :number, default: 0, min: 0, doc: 'Distance between the rings, in mm. 0 = no rings'
    output :at_faces, :number, access: :list, doc: 'Distance at the middle of each face, in face order'
    output :at_points, :number, access: :list, doc: 'Distance at each point of the mesh, in the order of Points of Mesh edges'
    output :rings, :curve, access: :grid, doc: 'Lines at the same distance, a row for each distance'
    output :ways, :curve, access: :list, doc: 'The shortest way for each point of To, starting at From. Round a bump it may take the side that is a little longer'
    output :lengths, :number, access: :list, doc: 'Length of each way'
    output :nearest, :int, access: :list, doc: 'Which point of From each way starts at. 0 is the first'
    output :largest, :number, doc: 'The largest distance on the mesh'
    compute do |i, ctx|
      raise CricketError, 'Give at least one point to start from' if i[:from].empty?
      raise CricketError, "This mesh has #{i[:mesh].faces.size} faces. Use at most 20000, or Simplify mesh first" if i[:mesh].faces.size > 20_000
      raise CricketError, "#{[i[:from], i[:to]].map(&:size).max} points are too many. Use at most 1000" if [i[:from], i[:to]].any? { |l| l.size > 1000 }

      walk = MeshWalk.new(i[:mesh])
      walk.run(i[:from])
      faces = walk.face_distances
      points = walk.point_distances
      ctx.warn('Some faces cannot be reached, because the mesh has loose parts. They get no distance') if faces.any?(&:nil?)
      ways = i[:to].map { |p| walk.way(p) }
      ctx.warn("#{Fabrication.count(ways.count(nil), 'point')} cannot be reached, because the mesh has loose parts") if ways.any?(&:nil?)
      curves = ways.map { |w| w && Curve.new(MeshWalk.straight_runs(w[0])) }
      { at_faces: faces, at_points: points, rings: i[:spacing].positive? ? walk.level_lines(i[:spacing].to_f) : [], ways: curves,
        lengths: curves.map { |c| c&.length }, nearest: ways.map { |w| w && w[1] }, largest: walk.far.select(&:finite?).max }
    end
  end

  node 'dual_mesh', 'Swap faces and points', category: 'Meshes',
       keywords: ['dual', 'dual mesh', 'honeycomb', 'hexagons', 'goldberg', 'football', 'polyhedron', 'ngon', 'planar panels', 'voronoi'],
       doc: 'Puts a face round every point of a mesh, with its corners in the middle of the old faces: triangles become hexagons, and a geodesic sphere a football. Four-cornered faces stay ' \
            'four-cornered. The new faces are often a little bent: wire them into Make panels flat to cut them from sheet.' do
    input :mesh, :mesh
    output :mesh, :mesh
    output :panels, :curve, access: :list, doc: 'Outline of each new face'
    compute do |i|
      m = MeshDual.run(i[:mesh])
      raise CricketError, 'This mesh has too few faces to swap' if m.faces.empty?

      { mesh: m, panels: m.faces.map { |f| Curve.new(m.points_of(f), closed: true) } }
    end
  end

  node 'unfold_mesh', 'Unfold with tabs', category: 'Making',
       keywords: ['paper model', 'papercraft', 'pepakura', 'net', 'unroll', 'flatten', 'develop', 'glue', 'flaps', 'cardboard', 'sheet metal', 'origami', 'ivy', 'mountain', 'valley', 'cut lines'],
       doc: 'Unfolds any mesh into flat pieces for paper, card or sheet metal, seen from outside, in as few pieces as it can find. Every cut has the same number on both sides, ' \
            'and a tab to glue on one of them. Meshes of a list are cut apart, but numbered together where they touch, so the pieces of Split mesh into pieces can go straight in. ' \
            'Wire Outlines, Holes, Folds and Labels into Lay out on sheets. For strips without tabs and numbers use Unroll flat.' do
    input :meshes, :mesh, access: :list, doc: 'Thin shapes: the outside of the model. At most 4000 faces; a few hundred is pleasant to glue'
    input :tab, :number, default: 10, min: 0, label: 'Tab height', doc: 'In mm. Tabs get smaller where there is little room. 0 = no tabs'
    input :room, :bool, default: true, label: 'Room for every tab', doc: 'On: rather makes another piece than a slit too narrow for a tab. Slits so narrow that they close by themselves get none. Off: fewer pieces, more cuts without a tab'
    input :text, :number, default: 6, min: 0, label: 'Number height', doc: 'In mm. Numbers get smaller in small faces. 0 = no numbers'
    input :max_angle, :number, default: 180, min: 0, max: 180, label: 'Cut folds above', doc: 'Edges that fold sharper than this many degrees are cut'
    input :max_size, :number, default: 0, min: 0, label: 'Largest piece', doc: 'Pieces get no longer or wider than this, without the tabs. 0 = no limit'
    input :min_fold, :number, default: 1, min: 0, max: 180, label: 'Hide folds below', doc: 'Folds flatter than this many degrees are not drawn'
    input :dash, :number, default: 0, min: 0, label: 'Dash length', doc: 'Draws the valley folds in Folds as dashes of this length, to tell them apart. 0 = whole lines'
    input :plane, :plane, default: GROUND, doc: 'Where the pieces are laid out. Its origin is the lower left corner'
    input :gap, :number, default: 20, min: 0, doc: 'Space between the pieces'
    output :outlines, :curve, access: :list, doc: 'One for each piece, with its tabs'
    output :holes, :curve, access: :grid, doc: 'A row for each piece'
    output :folds, :curve, access: :grid, doc: 'All fold lines, also of the tabs, a row for each piece'
    output :labels, :curve, access: :grid, doc: 'The numbers of the cuts as lines, a row for each piece'
    output :mountain, :curve, access: :grid, label: 'Mountain folds', doc: 'Fold these away from you'
    output :valley, :curve, access: :grid, label: 'Valley folds', doc: 'Fold these towards you'
    output :flat, :mesh, access: :list, doc: 'Each piece as a flat mesh, in the colour of its shape'
    output :label_planes, :plane, access: :list, doc: 'A plane inside each flat piece, for Label as lines'
    output :shape_planes, :plane, access: :list, doc: 'The same spot on the real shape, to write the same number there'
    output :shape_index, :int, access: :list, doc: 'Which mesh of the list each piece came from. 0 is the first'
    output :faces, :int, access: :grid, doc: 'The faces of the mesh in each piece, in the order of the faces of Flat. A list of meshes is counted through'
    output :cut_numbers, :int, access: :grid, doc: 'The numbers beside the cuts, a row for each piece'
    output :cut_planes, :plane, access: :grid, doc: 'Where each of those numbers stands'
    output :report, :text
    compute do |i, ctx|
      meshes = i[:meshes].reject { |m| m.faces.empty? }
      raise CricketError, 'There is nothing to unfold' if meshes.empty?

      groups = meshes.each_with_index.flat_map { |m, k| [k] * m.faces.size }
      model = PaperModel.new(Mesh.join(meshes), groups: groups, split: i[:max_angle].to_f, longest: i[:max_size].to_f,
                                                       tab: i[:tab].to_f, room: i[:room])
      sheets = model.run(text: i[:text].to_f, fold: i[:min_fold].to_f)
      model.notes.each { |n| ctx.warn(n) }
      spots = Fabrication.rows(sheets.map { |s| [s.width, s.height] }, i[:gap].to_f)
      f = i[:plane]
      put = ->(k, p) { f.point(p[0] + spots[k][0], p[1] + spots[k][1]) }
      rows = ->(field, closed) { sheets.each_with_index.map { |s, k| s[field].map { |l| Curve.new(l.map { |p| put.(k, p) }, closed: closed) } } }
      mountain = rows.(:mountain, false)
      valley = rows.(:valley, false)
      dashed = i[:dash].positive? ? valley.map { |row| row.flat_map { |c| PaperModel.dashes(c, i[:dash].to_f) } } : valley
      planes = sheets.each_with_index.map { |s, k| s.marks.map { |_, at, way, _| Frame.new(put.(k, at), f.x * way[0] + f.y * way[1], f.y * way[0] - f.x * way[1]) } }
      { outlines: sheets.each_with_index.map { |s, k| Curve.new(s.outline.map { |p| put.(k, p) }, closed: true) }, holes: rows.(:holes, true),
        folds: mountain.zip(dashed).map { |a, b| a + b },
        labels: sheets.each_with_index.map { |s, k| s.marks.each_with_index.flat_map { |m, j| Fabrication::Strokes.write(PaperModel.unmixed(m[0]), planes[k][j], m[3], true) } },
        mountain: mountain, valley: valley,
        flat: sheets.each_with_index.map { |s, k| m = meshes[groups[s.from[0]]]; Mesh.new(s.points.map { |p| put.(k, p) }, s.flat, color: m.color) },
        label_planes: sheets.each_with_index.map { |s, k| f.at(put.(k, s.spot)) }, shape_planes: sheets.map(&:place),
        shape_index: sheets.map { |s| groups[s.from[0]] }, faces: sheets.map(&:from), cut_numbers: sheets.map { |s| s.marks.map(&:first) },
        cut_planes: planes, report: model.report(sheets) }
    end
  end
end
