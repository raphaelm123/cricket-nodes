# frozen_string_literal: true

require_relative '../geom/mesh_tools'

module Cricket
  node 'simplify_mesh', 'Simplify mesh', category: 'Meshes',
       keywords: %w[reduce decimate fewer triangles polygons lighter quadric lowpoly low poly optimise],
       doc: 'The same shape with far fewer triangles. Flat areas go first, details last. Good for scans, field solids and downloaded models. ' \
            'A closed solid stays closed.' do
    input :mesh, :mesh
    input :keep, :number, default: 0.3, min: 0, max: 1, doc: 'Share of the triangles to keep. 0.3 keeps 30 percent, 0 keeps as few as possible'
    input :max_error, :number, default: 0, min: 0, doc: 'Stop before the surface moves further than about this many mm. 0 = no limit'
    input :keep_edges, :bool, default: true, doc: 'Open borders and edges sharper than 40 degrees stay sharp and in place'
    output :mesh, :mesh
    compute do |i, ctx|
      m, reached = MeshTools.simplify(i[:mesh], i[:keep].to_f, max_error: i[:max_error].to_f, keep_edges: i[:keep_edges])
      if !reached && i[:keep].positive?
        ctx.warn("Stopped at #{m.triangles.size} triangles, because fewer would damage the shape#{'. Turn off Keep edges to go further' if i[:keep_edges]}")
      end
      m
    end
  end

  node 'merge_flat_faces', 'Merge flat faces', category: 'Meshes',
       keywords: %w[coplanar clean join planar flat faces triangles ngon cleanup combine holes],
       doc: 'Joins neighbouring faces that lie in one plane into single large faces, with holes where needed. ' \
            'Clears the triangles off the flat sides of a solid. Uneven sides need a larger tolerance; they come out truly flat.' do
    input :mesh, :mesh
    input :tolerance, :number, default: 0.01, min: 0, doc: 'How far points may lie from the common plane, in mm. Try 0.5 for scans and field solids'
    input :angle, :number, default: 1, min: 0, max: 45, doc: 'How much the direction of the faces may differ, in degrees'
    output :mesh, :mesh
    compute { |i| MeshTools.merge_flat(i[:mesh], tol: i[:tolerance].to_f, angle: i[:angle].to_f) }
  end

  node 'remesh', 'Even out mesh', category: 'Meshes',
       keywords: %w[isotropic retopology triangles even equal quality regular uniform rebuild quad remesher],
       doc: 'Covers the same shape with nearly equal triangles of the size you choose. Use it before Smooth mesh or panel patterns, ' \
            'or to repair long thin triangles.' do
    input :mesh, :mesh
    input :edge, :number, default: 50, min: 0.0001, doc: 'Length of the triangle sides in mm. Half the length makes four times as many triangles'
    input :rounds, :int, default: 4, min: 0, max: 20, doc: 'More rounds give more even triangles and take longer'
    input :keep_edges, :number, default: 40, min: 0, max: 180, doc: 'Edges sharper than this angle stay sharp. 180 = round everything but open borders'
    output :mesh, :mesh
    compute { |i| MeshTools.remesh(i[:mesh], i[:edge].to_f, rounds: i[:rounds], angle: i[:keep_edges].to_f) }
  end
end
