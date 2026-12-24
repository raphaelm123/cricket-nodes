# frozen_string_literal: true

require_relative '../geom/round_edges'

module Cricket
  node 'round_edges', 'Round edges', category: 'Solids',
       keywords: ['fillet', 'chamfer', 'bevel', 'fillet edge', 'round corner', 'radius', 'blend edges', 'soft edges', 'bullnose', 'ease', 'rounded'],
       doc: 'Rounds the edges of a solid, or chamfers them with 1 segment. Edges flatter than Angle are left alone, so a cylinder keeps ' \
            'its sides and only its rims are rounded. Flat sides stay flat. When the radius does not fit, the largest that does is used.' do
    input :mesh, :mesh, doc: 'A closed solid'
    input :radius, :number, default: 10, min: 0, doc: 'In mm. For a chamfer of a square edge: how far it cuts back on both sides'
    input :segments, :int, default: 4, min: 1, max: 32, doc: '1 = chamfer. More is rounder and heavier'
    input :angle, :number, default: 30, min: 1, max: 175, doc: 'Only edges where the surface turns more than this many degrees'
    input :which, :text, default: 'all', options: %w[all outer inner], doc: 'Outer edges stick out, inner edges lie in a corner'
    input :near, :geometry, access: :list, default: [], doc: 'Points or curves that choose edges. A point takes the edges close to it, a curve those ' \
                                                             'that run along it. Edges that go on smoothly come along. Leave out for all edges'
    input :distance, :number, default: 10, min: 0, doc: 'How close to Near an edge has to be, in mm'
    output :mesh, :mesh
    output :edges, :curve, access: :list, doc: 'The edges that were rounded, where they were before'
    compute do |i, ctx|
      mesh, edges, notes = RoundEdges.run(i[:mesh], i[:radius].to_f, segments: i[:segments], angle: i[:angle].to_f, which: i[:which],
                                                                    near: i[:near].flatten.compact, distance: i[:distance].to_f)
      notes.each { |n| ctx.warn(n) }
      { mesh: mesh, edges: edges }
    end
  end
end
