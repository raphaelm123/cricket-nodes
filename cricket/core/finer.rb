# frozen_string_literal: true

module Cricket
  # The opposite of Draft: for files the recipe runs once more, with smaller steps than the model on screen has. Round
  # things get three times the sides. Everything is worked out here and not by SketchUp, which joins points closer than 0.025 mm.
  # A finer shape is used only where it is clearly the same part as the one in the model: see FabricationPack#refine.
  module Finer
    TIMES = 3
    BUDGET = 90.0 # seconds

    # Inputs that say in how many steps something round is made. What a person sets low on purpose (a hexagonal bar) stays.
    ROUND = {
      'circle' => %i[segments], 'arc' => %i[segments], 'arc_3_points' => %i[segments], 'tangent_arcs' => %i[segments], 'ellipse' => %i[segments], 'superellipse' => %i[segments],
      'curve_through' => %i[samples], 'control_curve' => %i[samples], 'spiral' => %i[segments], 'wave' => %i[segments], 'torus_knot' => %i[segments], 'catenary' => %i[segments],
      'cylinder' => %i[sides], 'cone' => %i[sides], 'sphere' => %i[sides], 'torus' => %i[segments sides], 'revolve' => %i[sides], 'pipe' => %i[sides], 'drill' => %i[sides],
      'round_edges' => %i[segments], 'bent_tube' => %i[sides], 'tube_joints' => %i[sides], 'fastener' => %i[detail], 'geodesic_sphere' => %i[detail], 'loft' => %i[detail],
      'field_mesh' => %i[resolution], 'metaballs' => %i[resolution], 'isosurface' => %i[resolution], 'infill' => %i[resolution]
    }.freeze
    SMALL = 12 # this many sides or fewer may be meant, unless it is what the node starts with
    STEPS = %i[samples detail].freeze # these count steps, not sides, so a low number means nothing

    class << self
      def on? = !@on.nil?

      # Degrees that one step of something round may turn.
      def turn(normal) = on? ? normal / TIMES : normal
      def count(normal) = on? ? normal * TIMES : normal

      def args(spec, args)
        (ROUND[spec.id] || []).each do |k|
          port = spec.inputs[k] or next
          args[k] = Draft.each(args[k]) { |v| v.is_a?(Integer) ? more(spec.id, port, v) : v } if args[k]
        end
        args
      end

      def more(type, port, v)
        return v if v <= 0 || (type == 'round_edges' && v < 2)
        return v if port.name == :sides && v <= SMALL && (v != port.default || v < 8)
        return v if port.name == :segments && type != 'round_edges' && v <= SMALL

        times = port.name == :resolution ? 2 : TIMES
        high = STEPS.include?(port.name) || type == 'round_edges' ? 40 : 240
        [v * times, [port.max || high, [high, v].max].min].min
      end

      # What the Outputs give, or what is connected to an Export node (its id), in smaller steps. nil when that does not work.
      def shapes(graph, context, export: nil)
        fine = graph.dup
        fine.draft = nil
        fine[export]&.inputs&.delete('drawings') if export # those are not needed and take long
        r = within { Evaluator.new(budget: BUDGET).run(fine, context, only: export, later: true) }
        return if r.errors.any?

        export ? [r.values.dig(export, :file)].flatten.compact : r.parts
      end

      def within
        before = @on
        native = SolidCut.native
        SolidCut.native = nil
        @on = true
        yield
      ensure
        @on = before
        SolidCut.native = native
      end
    end
  end
end
