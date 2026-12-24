# frozen_string_literal: true

module Cricket
  # Shapes too large for SketchUp must not get into the model: they spoil the view and the file.
  module Reach
    MOST = 1e9 # mm, a thousand kilometres

    module_function

    def check(shapes, seen = {}.compare_by_identity)
      shapes.each do |g|
        next check(g, seen) if g.is_a?(Array)
        next if seen[g]

        seen[g] = true
        if g.is_a?(Instance)
          x = g.xform
          fits(x.o, x.x, x.y, x.z)
          check([g.shape], seen)
        else
          g = g.to_mesh if g.is_a?(Surface)
          fits(*(g.is_a?(Mesh) ? g.verts : (g.is_a?(Curve) ? g.points : [g].grep(V3))))
        end
      end
    end

    def fits(*points)
      return if points.all? { |p| p.x.abs < MOST && p.y.abs < MOST && p.z.abs < MOST } # false for "not a number" as well

      raise CricketError, 'This is larger than 1000 km, or lies that far away. SketchUp cannot show it: check the sizes'
    end
  end

  node 'output', 'Output', category: 'Finish', keywords: %w[result bake show build],
       doc: 'Sends geometry to SketchUp. Use one Output per kind of part, so each gets its own name, material and tag.' do
    input :geometry, :geometry, access: :tree
    input :name, :text, default: 'Part'
    input :material, :color, default: '', doc: 'A colour (#rrggbb) or the name of a material in the model'
    input :tag, :text, default: ''
    input :see_through, :number, default: 0, min: 0, max: 100, doc: 'For glass: 0 is solid, 100 is invisible. Needs a colour'
    input :enabled, :bool, default: true
    output :part, :any
    compute do |i|
      next nil unless i[:enabled]

      blank = ->(s) { s.nil? || s.empty? ? nil : s }
      # The colour gets two more digits: #rrggbbaa.
      clear = ->(c) { i[:see_through].positive? && c&.match?(/\A#\h{6}\z/) ? c + format('%02x', (255 * (1 - (i[:see_through].clamp(0, 100) / 100.0))).round) : c }
      shapes = [i[:geometry]].flatten.compact
      Reach.check(shapes)
      shapes = shapes.map { |g| (g.is_a?(Mesh) || g.is_a?(Instance)) && g.color ? g.with(color: clear.(g.color)) : g } if i[:see_through].positive?
      Part.new(name: i[:name], geometry: shapes, material: clear.(blank.(i[:material])), tag: blank.(i[:tag]))
    end
  end
end
