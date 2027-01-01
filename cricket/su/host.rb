# frozen_string_literal: true

require_relative '../core/example_preview'
require_relative 'memory_notice'

module Cricket
  # Everything that creates, reads or changes Cricket components in a model.
  module Host
    DICT = 'cricket'
    Live = Struct.new(:evaluator, :writer, :report, :result, :graph, :stale, :said, :fresh, :shown, :took, :definition)

    module_function

    def live = (@live ||= {})
    def model = Sketchup.active_model || raise(CricketError, 'No model is open in SketchUp')
    def state(d)
      live[[d.model.object_id, d.persistent_id]] ||= Live.new(Evaluator.new, Writer.new).tap { |s| s.definition = d }
    end

    # A native purge bypasses Host.remove. Keep unplaced but valid components.
    def release_removed
      live.delete_if { |_, s| s.definition && !s.definition.valid? }
      @current = nil if @current && !@current.valid?
      @peek = nil if @peek && !@peek.first.valid?
    end

    # Windows has one model open at a time, so what was kept of an earlier one can go.
    def opened(m)
      live.delete_if { |(id, _), _| id != m.object_id } if Sketchup.platform == :platform_win
    end

    def closed(m)
      live.delete_if { |(id, _), _| id == m.object_id }
      @current = nil if @current && (!@current.valid? || @current.model == m)
      @peek = nil if @peek && (!@peek.first.valid? || @peek.first.model == m)
    end

    # Ruby objects may outlive their model state. Validate the Writer on the next write.
    def forget(m)
      live.each do |(id, _), s|
        next unless id == m.object_id

        s.writer.invalidate
        s.fresh = s.shown = nil
        s.stale = true
        s.evaluator.doubt = true # a Freeze in the model may show something else than the evaluator keeps
      end
    end

    # Reads a few GUIDs and changes nothing, so it can run inside an observer. Entity Info comes this way as well.
    def committed(m) = live.each { |(id, _), s| s.writer.committed if id == m.object_id }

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
      read(d.get_attribute(DICT, 'recipe'), d.procedural? ? d.get_procedure_parameters : {})
    end

    def read(text, params) = apply_values(Graph.load(text), params)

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
        SliderInfo.widen(n, v) if n.type == 'slider'
        n.inputs['value'] = v
      end
      g
    end

    # What SketchUp keeps as parameters. Curves and push buttons are not among them: they live in the recipe only.
    def values(g) = g.published.select { |n| n.spec.setting == 'value' && n.type != 'button' }.to_h { |n| [n.id, plain(n)] }

    # Parameter types must stay the same between runs, so whole sliders give Integers.
    def plain(n)
      return SliderInfo.value(n) if n.type == 'slider'

      v = n.inputs.fetch('value', n.spec.inputs[:value].default)
      n.type == 'slider_2d' ? Pad.text(Pad.read(v) || [0, 0]) : v
    end

    # ---- called by the procedure ---------------------------------------------

    def rebuild(m, d, params)
      return true if NativeSolids.busy? # SketchUp starting over because a procedure was attached: see NativeSolids

      s = state(d)
      text = d.get_attribute(DICT, 'recipe')
      g = apply_values(s.fresh && s.fresh[0] == text ? s.fresh[1] : Graph.load(text), params)
      s.fresh = nil
      Held.done(d)
      s.evaluator.doubt = false
      t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = NativeSolids.within(m) { s.evaluator.run(g, Shapes.context(d, g), later: true, hold: true) }
      t1 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      stats = if result.parts.any? || result.ok? || Picks.emptied?(g) || unfinished?(result)
                s.writer.write_live(m, d, result.parts)
              else
                (s.writer.stats || {}).except(:drawing) # no new drawing while the recipe is broken
              end
      t2 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      stats = stats.merge(write_ms: ((t2 - t1) * 1000).round(1), total_ms: ((t2 - t0) * 1000).round(1))
      s.took = stats[:total_ms]
      s.report = Report.build(g, result, stats: stats, known: s.said ||= {}.compare_by_identity)
      s.result = result
      s.graph = g
      s.stale = false
      unless temporary?(m)
        UI.start_timer(0, false) { QuickView.start(m) if m.valid? }
        Editor.rebuilt(d, g) if defined?(Editor)
        CurveWindow.rebuilt(d, g) if defined?(CurveWindow)
      end
      return true if result.ok? || result.parts.any?

      id, msg = result.errors.find { |_, e| !e.start_with?('Waiting') } || result.errors.first
      [{ title: 'Cricket', description: "#{g[id.to_s]&.label || id}: #{msg}" }]
    end

    # While somebody drags a slider of a slow recipe: works it out and shows where changed parts will be, without touching the
    # model. The work is not lost, because the evaluator remembers it for when the mouse lets go. => ms, or nil.
    # It gets LOOK seconds, for the slider stands still meanwhile.
    LOOK = 0.1
    class Slow < Exception; end # rubocop:disable Lint/InheritException -- a rescue in a node must not catch it

    def peek(d, id, input, value)
      s = state(d)
      return unless s.result && Compiled.on? # without it SketchUp's own solid tools are used, and those need the model

      t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      text = d.get_attribute(DICT, 'recipe')
      s.fresh = nil
      @peek = [d, text, graph(d)] unless @peek && @peek[0] == d && @peek[1] == text
      g = @peek[2]
      n = g.fetch(id)
      g.set_inputs(n, { input => value })
      SliderInfo.widen(n, value) if n.type == 'slider' && input == 'value' && value.is_a?(Numeric)
      r = Timeout.timeout(LOOK, Slow) { s.evaluator.run(g, Shapes.context(d, g), later: true, hold: :look) }
      Peek.show(d, r.ok? ? r.parts : [], s.result.parts)
      ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0) * 1000).round
    rescue Slow
      Peek.clear
      LOOK * 1000
    rescue CricketError
      Peek.clear
      nil
    end

    # Something was taken out of the recipe and nothing replaces it: not a mistake, so nothing is shown.
    def unfinished?(result)
      first = result.errors.values.reject { |e| e.start_with?('Waiting') }
      first.any? && first.all? { |e| e.end_with?('needs a value or a wire') }
    end

    # Works the recipe out again without touching the model: after an undo the geometry is already right.
    def reread(d)
      s = state(d)
      s.stale = false
      s.graph = graph(d)
      s.result = s.evaluator.run(s.graph, Shapes.context(d, s.graph), later: true, hold: true)
      s.report = Report.build(s.graph, s.result, stats: {}, known: s.said ||= {}.compare_by_identity)
    end

    # The result with everything in it, also the workshop nodes that a rebuild leaves for later. The rest is not worked out again.
    def whole(d) = finish(d, false) { |r| (r.waiting || []) - (r.gated || []) }

    # What files are made of: always full detail and up to date, also while the model shows a draft, a Data gate is off or a
    # Freeze holds an older result. The model itself does not change.
    def for_files(d)
      report(d)
      s = state(d)
      unless s.graph && Draft.on?(s.graph)
        r = s.result
        r = whole(d) if r.nil? || r.up_to_date?
        return r if r.nil? || r.up_to_date?
      end

      g = Draft.full(s.graph)
      s.evaluator.run(g, Shapes.context(d, g)) # what was worked out before is remembered
    end

    # The same without the parts list and what comes after it: those wait until a person asks for them.
    def ready(d) = finish(d, :click) { |r| (r.waiting || []) - (r.clicks || []) - (r.gated || []) }

    # The result with this node in it. The parts list is only worked out when the node needs it.
    def result_for(d, id)
      ready(d)
      whole(d) if state(d).result&.clicks&.any? { |c| c == id || c.start_with?("#{id}/") }
      state(d).result
    end

    # The values of one node. Looking at any other node does not work out the parts list.
    def values_of(d, id)
      r = result_for(d, id) or return
      s = state(d)
      s.evaluator.values_of(id, r, s.graph) { Shapes.context(d, s.graph) }
    end

    def finish(d, later)
      report(d)
      s = state(d)
      if s.result && yield(s.result)&.any?
        s.result = s.evaluator.run(s.graph, Shapes.context(d, s.graph), later: later, hold: true)
        s.report = Report.build(s.graph, s.result, stats: s.report[:stats] || {}, known: s.said ||= {}.compare_by_identity)
      end
      s.result
    end

    # ---- changes -------------------------------------------------------------

    def temporary?(m) = @temporary == m

    # Render one synchronous frame inside a single, non-transparent operation.
    # No timers, user prompts or calls to replace/set_values inside this block.
    def frame(d, g)
      m = model
      if @temporary || !d.valid? || d.model != m || !d.procedural? || Held.pending? || SliderHistory.busy?
        raise CricketError, 'Finish the current edit before saving pictures'
      end

      before = SliderHistory.signature(d)
      key = [m.object_id, d.persistent_id]
      original = state(d)
      scratch = Live.new(original.evaluator.dup, original.writer.dup)
      scratch.definition = d
      SliderHistory.event(m, :film)
      @temporary = m
      begin
        started = m.start_operation('Cricket picture', true, false, false)
        raise CricketError, 'Could not start the temporary picture' unless started

        live[key] = scratch
        apply_graph(d, g, checked: :drawn) # a node may give an error for some values, as in the model
        yield
      ensure
        begin
          restored = m.abort_operation if started && m.valid?
        ensure
          live[key] = original
          @temporary = nil
          if started && !(restored && SliderHistory.current?(m, d, before))
            forget(m)
            raise CricketError, 'Could not confirm the original geometry after export. Check the model before saving.'
          end
        end
      end
    end

    def operation(name, join: false)
      raise CricketError, 'A temporary picture is being drawn' if @temporary

      m = model
      started = m.start_operation(name, true, false, join)
      raise CricketError, 'Could not start the model edit' unless started

      r = yield m
      committed = m.commit_operation
      raise CricketError, 'Could not finish the model edit' unless committed

      MemoryNotice.check
      r
    rescue StandardError
      if started && !committed
        # SketchUp would roll back the preceding user action as well if a
        # transparent operation were aborted.
        join ? m.commit_operation : m.abort_operation
        forget(m)
      end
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
        nests = NativeSolids.within(m) { Writer.nests(live.evaluator.run(graph, Context.new, later: true, hold: :look).parts) } if graph.problems.empty?
        live.writer.reserve = Array.new([nests, 200].min) do
          m.definitions.add('Cricket').tap { |x| x.set_attribute(DICT, 'made', true) }
        end
        live.definition = d
        self.live[[m.object_id, d.persistent_id]] = live
        d
      end
    end

    # To the right of what is already there.
    def free_spot(m)
      b = m.bounds
      m.active_entities.length.zero? || b.empty? ? ORIGIN : Geom::Point3d.new(b.max.x + 40, 0, 0)
    end

    def replace(d, graph, join: false, checked: nil)
      raise CricketError, 'Return to the model that owns this component' unless d.valid? && d.model == model

      g = graph.is_a?(Graph) ? graph : Graph.load(graph)
      had = shown(d)
      operation("Edit #{g.name}", join: join) do
        apply_graph(d, g, checked: checked)
      end
      @current = d
      shown(d) == had ? SavedSettings.refresh_soon(d) : SavedSettings.refresh(d)
      report(d)
    end

    # Caller owns the transaction. An unsuccessful SketchUp procedure can
    # return an error to SketchUp without raising an exception in Ruby.
    # checked: :drawn raises if the rebuild broke off, :sound also if a node gives an error.
    def apply_graph(d, g, checked: nil)
      s = state(d)
      old = s.result
      Picks.gather(d, g)
      d.set_attribute(DICT, 'recipe', g.to_json)
      d.name = g.name if d.name.sub(/#\d+\z/, '') != g.name
      Picks.keep(d, g) unless temporary?(d.model)
      attach(d)
      v = values(g)
      s.fresh = [d.get_attribute(DICT, 'recipe'), g] # reading a large recipe takes long, and this is it
      if d.get_procedure_parameters.transform_keys(&:to_s) == v
        d.run_procedures(:force)
      else
        d.set_procedure_parameters(v)
      end
      if checked && (s.result.equal?(old) || (checked == :sound && !s.result.ok?))
        raise CricketError, 'The geometry could not be rebuilt. Check the recipe and try again.'
      end
    ensure
      s.fresh = nil if s
    end

    # Moved nodes, notes and groups: saved without a rebuild.
    def restyle(d, graph)
      g = graph.is_a?(Graph) ? graph : Graph.load(graph)
      core = ->(x) { x.to_h['nodes'].to_h { |n| [n['id'], n.values_at('type', 'inputs', 'publish', 'label', 'off', 'draft')] }.reject { |_, v| v[0] == 'note' } }
      all = ->(x) { [core.(x), x.draft, x.to_h['blocks']] }
      return replace(d, g) unless all.(g) == all.(graph(d))

      had = shown(d)
      operation('Arrange nodes') { d.set_attribute(DICT, 'recipe', g.to_json) }
      SavedSettings.refresh(d) unless shown(d) == had
      report(d)
    end

    def conditions?(d) = d.get_attribute(DICT, 'recipe').to_s.include?('"show_when"')

    def handles?(d) = d.get_attribute(DICT, 'recipe').to_s.include?('"handle"')

    # Which controls Entity Info shows only sometimes, which of them are hidden now, and which sliders are a box to type in.
    # SketchUp looks at the first two by itself after a change in Entity Info, but at nothing after a change made here.
    def shown(d)
      return unless conditions?(d) || handles?(d) || d.get_attribute(DICT, 'recipe').to_s.include?('"number_box"')

      # Asked before and after every change, so the last answer is kept.
      now = [d.get_attribute(DICT, 'recipe'), d.procedural? ? d.get_procedure_parameters : {}]
      s = state(d)
      return s.shown[1] if s.shown && s.shown[0] == now

      g = graph(d)
      s.shown = [now, shown_in(g)]
      s.shown[1]
    rescue CricketError
      nil
    end

    def shown_in(g)
      [Conditions.ruled(g).to_h { |n| [n.id, Conditions.hidden?(g, n)] }, g.published.select { |n| SliderInfo.box?(n) }.map { |n| SliderInfo.widget(n) }, Handles.sliders(g).any?]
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

    def keep_pictures(d, graph) = Kept.restore(graph(d), graph)

    def pick(d, g, id, names: nil, mode: nil, index: nil)
      n = g.fetch(id)
      raise CricketError, "Only a node of type #{Picks::TYPE} can pick geometry" unless n.type == Picks::TYPE

      n.inputs['link'] = Picks.change(d, n.inputs['link'], mode: mode, names: names, index: index)
    end

    def canvas_value(d, id, input, value, join:)
      g = graph(d)
      set_control(g, id, { input => value })
      if input == 'value' && SliderHistory::CONTROLS.include?(g.fetch(id).type) && SliderHistory.eligible?(d)
        SliderHistory.change(d, g)
      else
        replace(d, g, join: join)
      end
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
      return if d.procedural? && (!d.get_procedure_parameters.empty? || values(Graph.load(d.get_attribute(DICT, 'recipe'))).empty?)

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

    def ask_purge
      target = model
      question = "Purge unused component definitions from the entire model?\n\n" \
                 "This includes unused components from outside Cricket and unplaced Cricket recipes. " \
                 "Keep any you want to place later by choosing No."
      return unless UI.messagebox(question, MB_YESNO) == IDYES
      return unless target.valid? && target == model

      removed = operation('Purge unused components') do |m|
        definitions = m.definitions
        before = definitions.length
        definitions.purge_unused
        before - definitions.length
      end
      release_removed
      UI.messagebox(removed == 1 ? 'Removed 1 unused definition.' : "Removed #{removed} unused definitions.")
    rescue StandardError => e
      Cricket.log(e)
      UI.messagebox('Could not confirm the purge. Check the model before saving.')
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
      if !s.report then d.run_procedures(:force)
      elsif s.stale then reread(d)
      end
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
        c.merge!(shown_when: Conditions.text(g, n), hidden: Conditions.hidden?(g, n)) if Conditions.text(g, n)
        c
      end
      { ref: ref(d), name: d.name, recipe: g.name, nodes: g.nodes.size, copies: d.instances.size, controls: controls, states: States.names(g), state: States.active(g), draft: Draft.on?(g), active: d == (selected_definition || @current) }
    end

    def current = @current && cricket?(@current) ? @current : nil

    def current=(d)
      @current = d
    end

    def examples(previews: false)
      Dir[File.join(ROOT, 'examples', '*.json')].sort.map do |f|
        h = JSON.parse(File.read(f, encoding: 'UTF-8'))
        entry = { id: File.basename(f, '.json'), name: h['name'], doc: h['doc'] }
        entry[:preview] = ExamplePreview.rows(h) if previews
        entry
      end
    end

    def example(id)
      f = File.join(ROOT, 'examples', "#{File.basename(id.to_s)}.json")
      raise CricketError, "There is no example '#{id}'" unless File.exist?(f)

      JSON.parse(File.read(f, encoding: 'UTF-8'))
    end
  end
end
