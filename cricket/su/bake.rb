# frozen_string_literal: true

module Cricket
  # Turns what a recipe made into ordinary SketchUp geometry. Copies of one shape stay copies of one
  # component, so a baked model is as light as the live one.
  module Bake
    DICT = Host::DICT
    GAP = 1000 / 25.4

    module_function

    # A plain copy beside the live component, which stays as it is.
    def copy(d)
      whole!(d)
      from = d.instances.first
      Host.operation("Bake #{d.name}") do |m|
        n = m.definitions.add("#{d.name} (baked)")
        parts(d).each do |c|
          i = n.entities.add_instance(c.definition, c.transformation)
          i.name = c.name
          i.material = c.material
          i.layer = c.layer
        end
        raise CricketError, 'There is nothing to bake: this recipe shows no geometry yet' if n.entities.length.zero?

        own(n.entities, {})
        b = from ? from.bounds : d.bounds
        t = from && from.parent.is_a?(Sketchup::Model) ? from.transformation : Geom::Transformation.new
        i = m.entities.add_instance(n, Geom::Transformation.new([b.width + GAP, 0, 0]) * t)
        m.selection.clear
        m.selection.add(i) if m.active_entities == m.entities
        i
      end
    end

    # The component itself becomes plain, everywhere it is used. Undo brings the recipe back.
    def replace(d)
      whole!(d)
      raise CricketError, 'There is nothing to bake: this recipe shows no geometry yet' if parts(d).empty?

      Host.operation("Bake #{d.name}") do |m|
        n = m.definitions.add("#{d.name} (baked)")
        parts(d).each do |c|
          i = n.entities.add_instance(c.definition, c.transformation)
          i.name = c.name
          i.material = c.material
          i.layer = c.layer
        end
        own(n.entities, {})
        spots = d.instances
        spots.each { |i| i.definition = n }
        m.definitions.remove(d)
        m.selection.clear
        spots.find { |i| i.valid? && i.parent == m }&.then { |i| m.selection.add(i) if m.active_entities == m.entities }
        spots.first
      end
    end

    def parts(d) = Writer.pieces(d)

    # A draft leaves things out, and baking would lose them for good.
    def whole!(d)
      raise CricketError, 'Draft is on, so the model does not show everything. Switch Draft off first, then bake' if Draft.on?(Host.graph(d))

      Host.report(d)
      r = Host.state(d).result
      return if r.nil? || r.up_to_date?

      raise CricketError, 'A Data gate is off, so the model does not show everything. Turn it on first, then bake' if r.gated.to_a.any?

      raise CricketError, 'A Freeze may hold an older result, so the model is not up to date. Turn its On off first, then bake'
    end

    # Gives the baked copy definitions of its own, one for each shape: editing it leaves the live one alone.
    def own(ents, made)
      ents.grep(Sketchup::ComponentInstance).each do |i|
        old = i.definition
        next unless old.get_attribute(DICT, 'made') # a component of the model itself, placed by the recipe

        if made[old]
          i.definition = made[old]
          next
        end
        i.make_unique
        n = i.definition
        made[old] = made[n] = n
        n.name = old.name if n != old # SketchUp adds a number when the name is taken
        n.delete_attribute(DICT)
        own(n.entities, made)
      end
    end

    # From a menu or button: says what went wrong instead of failing silently.
    def ask(d, replace: false)
      replace ? replace(d) : copy(d)
    rescue CricketError => e
      UI.messagebox(e.message)
    rescue StandardError => e
      Cricket.log(e)
      UI.messagebox("Baking failed: #{e.message}")
    end
  end
end
