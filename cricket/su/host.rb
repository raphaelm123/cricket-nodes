# frozen_string_literal: true

module Cricket
  # Everything that creates, reads or changes Cricket components in a model.
  module Host
    DICT = 'cricket'
    Live = Struct.new(:evaluator, :writer, :report, :result, :graph)

    module_function

    def live = (@live ||= {})
    def model = Sketchup.active_model || raise(CricketError, 'No model is open in SketchUp')
    def state(d) = live[[d.model.object_id, d.persistent_id]] ||= Live.new(Evaluator.new, Writer.new)

    # Windows has one model open at a time, so what was kept of an earlier one can go.
    def opened(m)
      live.delete_if { |(id, _), _| id != m.object_id } if Sketchup.platform == :platform_win
    end

    # Undo changes definitions behind the writers' backs, so what they remember no longer holds.
    def forget(m) = live.each { |(id, _), s| s.writer = Writer.new if id == m.object_id }

    def ref(d) = d.persistent_id.to_s
    def cricket?(d) = d.is_a?(Sketchup::ComponentDefinition) && d.valid? && !d.get_attribute(DICT, 'recipe').nil?
    def all = model.definitions.select { |d| cricket?(d) }

    def selected_definition(m = model)
      i = m.selection.to_a.find { |e| e.is_a?(Sketchup::ComponentInstance) && cricket?(e.definition) }
      return i.definition if i

      (m.active_path || []).reverse.filter_map { |e| e.definition if e.is_a?(Sketchup::ComponentInstance) && cricket?(e.definition) }.first
    end

    def find(ref = nil)
      if ref && !ref.to_s.empty?
        return named(ref.to_s) || raise(CricketError, "There is no Cricket component '#{ref}' in this model")
      end

      here = placed
      d = selected_definition || (@current if @current && cricket?(@current) && @current.instances.any?) || (here.first if here.size == 1) || (all.first if all.size == 1)
      d || raise(CricketError, all.empty? ? 'This model has no Cricket components yet' : 'Several components match. Give a ref')
    end

    # A deleted component stays in the file until it is purged, so names look at what is placed first.
    def placed = all.select { |d| d.instances.any? }

    def named(ref)
      by_id = all.find { |d| ref(d) == ref }
      return by_id if by_id

      here = placed
      alike = here.select { |d| d.name.sub(/#\d+\z/, '') == ref }
      here.find { |d| d.name == ref } || (alike.first if alike.size == 1) || all.find { |d| d.name == ref }
    end

    # The recipe with the values now set in Entity Info.
    def graph(d)
      g = Graph.load(d.get_attribute(DICT, 'recipe'))
      apply_values(g, d.procedural? ? d.get_procedure_parameters : {})
    end

    # As plain data, even when the recipe has nodes that this version does not know.
    def plain_recipe(d)
      graph(d).to_h
    rescue CricketError
      begin
        JSON.parse(d.get_attribute(DICT, 'recipe').to_s)
      rescue JSON::ParserError
        { 'name' => d.name, 'nodes' => [] } # damaged beyond reading
      end
    end

    def apply_values(g, params)
      params.each do |k, v|
        n = g[k.to_s]
        next unless n&.publish && n.spec.setting == 'value' && n.type != 'button'

        v = Pad.read(v) || next if n.type == 'slider_2d' # typed wrongly: the old place stays
        n.inputs['value'] = v
      end
      g
    end

    # What SketchUp keeps as parameters. Curves and push buttons are not among them: they live in the recipe only.
    def values(g) = g.published.select { |n| n.spec.setting == 'value' && n.type != 'button' }.to_h { |n| [n.id, plain(n)] }

    # Parameter types must stay the same between runs, so whole sliders give Integers.
    def plain(n)
      v = n.inputs.fetch('value', n.spec.inputs[:value].default)
      return Pad.text(Pad.read(v) || [0, 0]) if n.type == 'slider_2d'
      return v unless n.type == 'slider'

      PROCEDURE.whole?(n) ? v.round : v.to_f
    end

    # ---- called by the procedure ---------------------------------------------

    def rebuild(m, d, params)
      return true if NativeSolids.busy? # SketchUp starting over because a procedure was attached: see NativeSolids

      g = apply_values(Graph.load(d.get_attribute(DICT, 'recipe')), params)
      s = state(d)
      t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = NativeSolids.within(m) { s.evaluator.run(g, Shapes.context(d, g), later: true) }
      t1 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      stats = if result.parts.any? || result.ok? || Picks.emptied?(g) || unfinished?(result)
                s.writer.write(m, d, result.parts)
              else
                s.writer.stats || {} # keep what was there while the recipe is broken
              end
      t2 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      stats = stats.merge(write_ms: ((t2 - t1) * 1000).round(1), total_ms: ((t2 - t0) * 1000).round(1))
      s.report = Report.build(g, result, stats: stats)
      s.result = result
      s.graph = g
      UI.start_timer(0, false) { QuickView.start(m) if m.valid? }
      Editor.rebuilt(d, g) if defined?(Editor)
      CurveWindow.rebuilt(d, g) if defined?(CurveWindow)
      return true if result.ok? || result.parts.any?

      id, msg = result.errors.find { |_, e| !e.start_with?('Waiting') } || result.errors.first
      [{ title: 'Cricket', description: "#{g[id.to_s]&.label || id}: #{msg}" }]
    end

    # Something was taken out of the recipe and nothing replaces it: not a mistake, so nothing is shown.
    def unfinished?(result)
      first = result.errors.values.reject { |e| e.start_with?('Waiting') }
      first.any? && first.all? { |e| e.end_with?('needs a value or a wire') }
    end

    # Works the recipe out again without touching the model: after an undo the geometry is already right.
    def reread(d)
      s = state(d)
      s.graph = graph(d)
      s.result = s.evaluator.run(s.graph, Shapes.context(d, s.graph), later: true)
      s.report = Report.build(s.graph, s.result, stats: {})
    end

    # The result with everything in it, also the workshop nodes that a rebuild leaves for later. The rest is not worked out again.
    def whole(d)
      report(d)
      s = state(d)
      if s.result&.waiting&.any?
        s.result = s.evaluator.run(s.graph, Shapes.context(d, s.graph))
        s.report = Report.build(s.graph, s.result, stats: s.report[:stats] || {})
      end
      s.result
    end

    # ---- changes -------------------------------------------------------------

    def operation(name, join: false)
      m = model
      m.start_operation(name, true, false, join)
      r = yield m
      m.commit_operation
      r
    rescue StandardError
      m.abort_operation
      forget(m)
      raise
    end

    def create(graph, position: nil, name: nil)
      g = Graph.load(graph) # the canvas finds places for nodes that have none
      g.name = name if name
      live = Live.new(Evaluator.new, Writer.new)
      d = prepare("New #{g.name}", live, g)
      operation("New #{g.name}", join: true) do |m|
        d.set_attribute(DICT, 'recipe', g.to_json)
        i = m.active_entities.add_instance(d, Geom::Transformation.new(position ? Geom::Point3d.new(*position.map { |v| v / 25.4 }) : free_spot(m)))
        if Picks.gather(d, g)
          Picks.keep(d, g)
          d.set_attribute(DICT, 'recipe', g.to_json)
        end
        d.attach_procedure(PROCEDURE, values(g))
        m.selection.clear
        m.selection.add(i)
      end
      @current = d
    end

    # The empty definitions for a new component, in a step of their own: see Writer. The recipe runs here already, and
    # the evaluator remembers it.
    def prepare(name, live, graph)
      operation(name) do |m|
        d = m.definitions.add(graph.name)
        # An empty definition may be cleared away. Marked, so that it does not count as a point somebody drew.
        d.entities.add_cpoint(ORIGIN).set_attribute(DICT, 'seed', true)
        nests = 0
        nests = NativeSolids.within(m) { Writer.nests(live.evaluator.run(graph, Context.new).parts) } if graph.problems.empty?
        live.writer.reserve = Array.new([nests, 200].min) do
          m.definitions.add('Cricket').tap { |x| x.set_attribute(DICT, 'made', true) }
        end
        self.live[[m.object_id, d.persistent_id]] = live
        d
      end
    end

    # To the right of what is already there.
    def free_spot(m)
      b = m.bounds
      m.active_entities.length.zero? || b.empty? ? ORIGIN : Geom::Point3d.new(b.max.x + 40, 0, 0)
    end

    def replace(d, graph, join: false)
      g = graph.is_a?(Graph) ? graph : Graph.load(graph)
      operation("Edit #{g.name}", join: join) do
        Picks.gather(d, g)
        d.set_attribute(DICT, 'recipe', g.to_json)
        d.name = g.name if d.name.sub(/#\d+\z/, '') != g.name
        Picks.keep(d, g)
        attach(d)
        v = values(g)
        if d.get_procedure_parameters.transform_keys(&:to_s) == v
          d.run_procedures(:force)
        else
          d.set_procedure_parameters(v)
        end
      end
      @current = d
      report(d)
    end

    # Moved nodes, notes and groups: saved without a rebuild.
    def restyle(d, graph)
      g = graph.is_a?(Graph) ? graph : Graph.load(graph)
      core = ->(x) { x.to_h['nodes'].to_h { |n| [n['id'], n.values_at('type', 'inputs', 'publish', 'label', 'off', 'draft')] }.reject { |_, v| v[0] == 'note' } }
      all = ->(x) { [core.(x), x.draft, x.to_h['blocks']] }
      return replace(d, g) unless all.(g) == all.(graph(d))

      operation('Arrange nodes') { d.set_attribute(DICT, 'recipe', g.to_json) }
      report(d)
    end

    # "pick", "picture" and "table" need SketchUp or a file, so they are done here, after the others.
    def edit(d, ops)
      saves, ops = ops.partition { |o| o['op'] == 'save_node' }
      picks, rest = ops.partition { |o| o['op'] == 'pick' }
      files, rest = rest.partition { |o| o['op'] == 'picture' }
      tables, rest = rest.partition { |o| o['op'] == 'table' }
      g = graph(d).edit(rest)
      files.each { |o| picture(g, o['id'], o['file']) }
      tables.each { |o| TableChooser.load(g.fetch(o['id']), o['file']) }
      picks.each { |o| pick(d, g, o['id'], names: o['names'], mode: o['mode'], index: o['index']) }
      Draft.switch(g, true, state(d).result) if rest.any? { |o| o['op'] == 'draft' } && Draft.on?(g)
      saves.each { |o| Library.save(g, g.fetch(o['id']).type) }
      replace(d, g)
    end

    def picture(g, id, file)
      n = g.fetch(id)
      raise CricketError, "Only a node of type picture can hold a picture. #{id} is of type #{n.type}" unless n.type == 'picture'

      n.inputs['image'] = PictureFile.read(file)
    end

    # Claude sees "(kept)" in place of the picture text, so a recipe that comes back like that keeps what was there.
    def keep_pictures(d, graph)
      old = graph(d)
      TableChooser.keep(old, graph)
      PictureFile.nodes(graph).each do |n|
        next unless n.inputs['image'].to_s.start_with?('(')

        was = old[n.id]&.inputs&.fetch('image', nil)
        was ? n.inputs['image'] = was : n.inputs.delete('image')
      end
      graph
    end

    def pick(d, g, id, names: nil, mode: nil, index: nil)
      n = g.fetch(id)
      raise CricketError, "Only a node of type #{Picks::TYPE} can pick geometry" unless n.type == Picks::TYPE

      n.inputs['link'] = Picks.change(d, n.inputs['link'], mode: mode, names: names, index: index)
    end

    def set_values(d, changes, join: false)
      g = graph(d)
      changes.each { |id, v| set_control(g, id, v) }
      replace(d, g, join: join)
    end

    def save_state(d, name)
      g = graph(d).edit([{ 'op' => 'save_state', 'name' => name }])
      restyle(d, g)
    end

    # The light version, or full detail again.
    def draft(d, on)
      g = graph(d)
      Draft.switch(g, on, state(d).result)
      replace(d, g)
    end

    # A push button, in Entity Info or in the canvas.
    def press(d, id)
      n = graph(d).fetch(id)
      set_values(d, { id => n.inputs.fetch('value', 0).to_i + 1 })
      Editor.curve_changed(d)
    end

    def load_state(d, name)
      g = graph(d)
      States.load(g, name).zero? ? report(d) : replace(d, g)
    end

    def set_control(g, id, v)
      n = g.fetch(id)
      g.set_inputs(n, v.is_a?(Hash) ? v : { n.spec.setting => v })
    end

    # Repairs a component whose procedure got disconnected.
    def attach(d)
      return if d.procedural? && (values(Graph.load(d.get_attribute(DICT, 'recipe'))).empty? || !d.get_procedure_parameters.empty?)

      d.make_non_procedural(:keep_input) if d.procedural?
      d.attach_procedure(PROCEDURE, values(Graph.load(d.get_attribute(DICT, 'recipe'))))
    end

    def variant(d, values: {}, position: nil, name: nil, state: nil)
      g = graph(d)
      States.load(g, state) if state
      values.each { |id, v| set_control(g, id, v) }
      src = d.procedural? ? d.control_entities : d.entities
      shapes = Shapes.context(d)
      n = create(g.to_h, position: position, name: name || g.name)
      copy_inputs(shapes, n) if src.length > 1
      n
    end

    def copy_inputs(shapes, n)
      operation('Copy guides', join: true) do
        ents = n.control_entities
        pt = ->(v) { Geom::Point3d.new(v.x / 25.4, v.y / 25.4, v.z / 25.4) }
        shapes.points.each { |v| ents.add_cpoint(pt.(v)) }
        shapes.curves.each { |c| ps = c.points.map(&pt); ps << ps.first if c.closed; c.smooth ? ents.add_curve(ps) : ents.add_edges(ps) }
        shapes.faces.each { |c| ents.add_face(c.points.map(&pt)) }
        n.run_procedures(:force)
      end
    end

    def remove(d)
      key = [d.model.object_id, d.persistent_id]
      operation("Remove #{d.name}") do |m|
        m.definitions.remove(d)
      end
      live.delete(key)
      true
    end

    # ---- reading ---------------------------------------------------------------

    def report(d)
      s = state(d)
      d.run_procedures(:force) unless s.report
      s.report || {}
    end

    def info(d)
      g = begin
        graph(d)
      rescue CricketError => e
        return { ref: ref(d), name: d.name, recipe: plain_recipe(d)['name'], nodes: 0, copies: d.instances.size, controls: [], states: [], error: e.message, active: d == (selected_definition || @current) }
      end
      controls = g.published.map do |n|
        c = { id: n.id, label: n.label, type: n.type, value: n.inputs.fetch(n.spec.setting, n.spec.inputs[n.spec.setting.to_sym].default) }
        c.merge!(min: n.inputs.fetch('min', 0), max: n.inputs.fetch('max', 100)) if n.type == 'slider'
        c[:options] = n.inputs.fetch('options', %w[A B]) if n.type == 'choice'
        c
      end
      { ref: ref(d), name: d.name, recipe: g.name, nodes: g.nodes.size, copies: d.instances.size, controls: controls, states: States.names(g), state: States.active(g), draft: Draft.on?(g), active: d == (selected_definition || @current) }
    end

    def current = @current && cricket?(@current) ? @current : nil

    def current=(d)
      @current = d
    end

    def examples
      Dir[File.join(ROOT, 'examples', '*.json')].sort.map do |f|
        h = JSON.parse(File.read(f, encoding: 'UTF-8'))
        { id: File.basename(f, '.json'), name: h['name'], doc: h['doc'] }
      end
    end

    def example(id)
      f = File.join(ROOT, 'examples', "#{File.basename(id.to_s)}.json")
      raise CricketError, "There is no example '#{id}'" unless File.exist?(f)

      JSON.parse(File.read(f, encoding: 'UTF-8'))
    end
  end
end
