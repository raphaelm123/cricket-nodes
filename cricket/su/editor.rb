# frozen_string_literal: true

require_relative '../core/thumbnail'

module Cricket
  # The canvas window.
  module Editor
    module_function

    def visible? = !@dialog.nil? && @dialog.visible?

    # look: ids of the nodes to show first.
    def open(definition = nil, look: nil)
      @look = look
      @target = definition || Host.selected_definition || Host.current
      if visible?
        @dialog.bring_to_front
        show(@target) if @target
        return
      end
      @ready = false
      @dialog = UI::HtmlDialog.new(dialog_title: 'Cricket', preferences_key: 'cricket.canvas', scrollable: false, resizable: true,
                                   width: 1240, height: 780, min_width: 700, min_height: 450, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.add_action_callback('cricket') { |_, json| receive(json) }
      @dialog.set_on_closed { Preview.show(nil) }
      @dialog.set_file(File.join(ROOT, 'ui', 'editor.html'))
      @dialog.show
    end

    def send(msg)
      @dialog.execute_script("window.CricketUI&&window.CricketUI.receive(#{JSON.generate(msg)})") if visible? && @ready
    end

    def show(d, origin = 'open')
      @target = d
      Host.current = d
      send(t: 'graph', graph: Host.plain_recipe(d), ref: Host.ref(d), rev: @rev, origin: origin, look: @look)
      @look = nil
      send({ t: 'result', rev: @rev }.merge(Host.report(d)))
      components
    end

    def components = send(t: 'components', items: Host.all.map { |d| { ref: Host.ref(d), name: d.name, recipe: Host.plain_recipe(d)['name'], active: d == @target } })

    # After the MCP created or changed something.
    def follow(origin = 'open')
      show(Host.current, origin) if visible? && Host.current
    end

    # Called at the end of every rebuild. If the canvas did not cause it, tell it the new values.
    def rebuilt(d, graph)
      Preview.refresh(d)
      finish(d)
      return if @sending || !visible? || d != @target

      UI.start_timer(0, false) do
        next unless Host.cricket?(d) && d == @target

        send(t: 'values', values: Host.values(graph), origin: 'controls')
        send({ t: 'result', rev: @rev }.merge(Host.report(d)))
      end
    end

    # The workshop nodes wait until nothing has changed for a moment, and only while the canvas is open to show them.
    def finish(d)
      UI.stop_timer(@finish) if @finish
      @finish = nil
      return unless visible? && d == @target

      @finish = UI.start_timer(0.6, false) do
        @finish = nil
        next unless visible? && d == @target && Host.cricket?(d) && Host.state(d).result&.then { |r| (r.waiting.to_a - r.gated.to_a).any? }

        Host.ready(d)
        send({ t: 'result', rev: @rev }.merge(Host.report(d)))
      rescue StandardError => e
        Cricket.log(e)
      end
    end

    def selection_changed(model)
      return unless visible?

      d = Host.selected_definition(model)
      show(d) if d && d != @target
    end

    # Points were picked in the model.
    def picked(d, graph, id, text)
      Host.replace(d, graph)
      return unless visible? && d == @target

      send(t: 'exposed', graph: graph.to_h, ids: [id], text: text)
    end

    # A setting was changed in the model that does not change the shape.
    def settings_changed(d, graph, id, text)
      send(t: 'exposed', graph: graph.to_h, ids: [id], text: text) if visible? && d == @target
    end

    # A handle was dragged: the canvas has to know the ends of the slider too, and sliders that are not in Entity Info.
    def dragged(d, node)
      send(t: 'dragged', node: node.id, inputs: node.inputs.slice('value', 'min', 'max')) if visible? && d == @target
    end

    # The curve window changed the recipe, so the canvas needs the new points.
    def curve_changed(d) = (show(d, 'curve') if visible? && d == @target)

    def undone
      CurveWindow.refresh
      return unless visible?

      UI.start_timer(0, false) do
        if @target && Host.cricket?(@target)
          Host.reread(@target)
          show(@target, 'undo')
        else
          gone
        end
      end
    end

    def gone
      CurveWindow.refresh
      return unless @target && !Host.cricket?(@target)

      @target = nil
      Preview.show(nil)
      send(t: 'closed')
      components if visible?
    end

    def receive(json)
      @began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      m = JSON.parse(json)
      @sending = true
      handle(m)
    rescue CricketError => e
      send(t: 'toast', level: 'error', text: e.message)
    rescue StandardError => e
      Cricket.log(e)
      send(t: 'toast', level: 'error', text: "#{e.class.name.split('::').last}: #{e.message}")
    ensure
      @sending = false
    end

    def handle(m)
      @rev = m['rev'] if m['rev']
      case m['t']
      when 'ready'
        @ready = true
        send(t: 'init', compiled: Compiled.on? || Compiled.reason, nodes: Registry.specs, categories: Registry::CATEGORIES, examples: Host.examples(previews: true), library: Library.all, scripts: Script.shelf, version: VERSION, host: 'sketchup')
        @target && Host.cricket?(@target) ? show(@target) : components
      when 'graph'
        aim(m['ref'])
        if @target && Host.cricket?(@target)
          had = buttons(@target)
          answer(m['cosmetic'] ? Host.restyle(@target, m['graph']) : Host.replace(@target, m['graph']))
          SavedSettings.refresh(@target) unless buttons(@target) == had
        else
          show(Host.create(m['graph']))
        end
      when 'peek'
        aim(m['ref'])
        send(t: 'peeked', ms: @target && Host.cricket?(@target) ? Host.peek(@target, m['node'], m['input'], m['value']) : nil)
      when 'set'
        aim(m['ref'])
        return unless @target && Host.cricket?(@target)

        drag = [@target, m['node'], m['input']]
        r = Host.canvas_value(@target, m['node'], m['input'], m['value'], join: @dragging == drag && @drag_serial == SliderHistory.serial)
        @dragging = m['final'] == false ? drag : nil
        @drag_serial = SliderHistory.serial
        answer(r)
      when 'pick'
        aim(m['ref'])
        raise CricketError, 'Open or create a component first' unless @target && Host.cricket?(@target)

        g = Graph.load(m['graph'])
        l = Host.pick(@target, g, m['node'], mode: m['mode'], index: m['index'])
        send(t: 'exposed', graph: g.to_h, ids: [m['node']], text: l['ids'].empty? ? 'Nothing is picked any more' : "Using #{l['text']}")
      when 'picked' # selects the picked things in SketchUp
        aim(m['ref'])
        n = @target && Host.graph(@target)[m['node']]
        list = n && n.inputs['link'].is_a?(Hash) ? Picks.find(@target.model, n.inputs['link']) : []
        raise CricketError, 'The picked things are not in this model' if list.empty?

        list = [list[m['index']]].compact if m['index'] && list.size == n.inputs['link']['ids'].size
        Host.model.selection.clear
        Host.model.selection.add(list)
      when 'create_copy' then show(Host.create(m.fetch('graph')))
      when 'new' then show(Host.create({ 'name' => 'New recipe', 'nodes' => [] }))
      when 'open' then select(Host.find(m['ref']))
      when 'example'
        show(Host.create(Host.example(m['id'])))
        Host.model.active_view.zoom(Host.current.instances)
      when 'preview' then Preview.show(m['nodes'], @target, numbers: m['numbers'])
      when 'thumbnail'
        return unless @target && Host.cricket?(@target) && m['ref'] == Host.ref(@target)

        live = Host.state(@target)
        outputs = live.result&.values&.dig(m['node']) unless live.stale
        send(t: 'thumbnail', ticket: m['ticket'], node: m['node'], lines: Thumbnail.of(outputs))
      when 'inspect' then inspect_values(m)
      when 'zoom' then @target && Host.model.active_view.zoom(@target.instances)
      when 'bake'
        aim(m['ref'])
        raise CricketError, 'Open or create a component first' unless @target && Host.cricket?(@target)

        m['replace'] ? Bake.replace(@target) : Bake.copy(@target)
        send(t: 'toast', level: 'info', text: m['replace'] ? 'Baked: it is ordinary SketchUp geometry now. Undo in SketchUp brings the recipe back' : 'Baked a plain copy beside it')
      when 'cut'
        aim(m['ref'])
        raise CricketError, 'Open or create a component first' unless @target && Host.cricket?(@target)

        f = CutFiles.save(@target, m['node'])
        send(t: 'toast', level: 'info', text: "Saved #{File.basename(f)}") if f
      when 'tags' then send(t: 'tags', node: m['node'], items: Host.model.layers.map(&:name).sort_by(&:downcase))
      when 'film', 'press'
        aim(m['ref'])
        raise CricketError, 'Open or create a component first' unless @target && Host.cricket?(@target)

        if m['t'] == 'press' then Host.press(@target, m['node'])
        elsif (n = Film.ask(@target, m['node'], m['frames'])) then send(t: 'toast', level: 'info', text: "Saved #{n} pictures")
        end
      when 'sheets', 'save_pack', 'dimension', 'place_handle', 'handles'
        aim(m['ref'])
        raise CricketError, 'Open or create a component first' unless @target && Host.cricket?(@target)

        case m['t']
        when 'sheets' then LayoutSheets.ask(@target, m['node'])
        when 'save_pack' then PackWindow.save_node(@target, m['node'])
        when 'handles'
          HandleTool.start(@target)
          send(t: 'toast', level: 'info', text: 'Now drag a handle in the model. Escape puts them away')
        when 'place_handle'
          HandleSpotTool.start(@target, m['node'])
          send(t: 'toast', level: 'info', text: 'Now click one of the blue points in the model. Escape stops')
        else
          DimensionTool.start(@target, m['node'])
          send(t: 'toast', level: 'info', text: @target && Host.graph(@target)[m['node']]&.type == 'dimension_angle' ? 'Now click the corner, then a point on each side. Escape stops' : 'Now click two points in the model. Escape stops')
        end
      when 'work_out'
        aim(m['ref'])
        raise CricketError, 'Open or create a component first' unless @target && Host.cricket?(@target)

        Host.whole(@target)
        answer(Host.report(@target))
      when 'export' then export(m['graph'])
      when 'import' then import
      when 'help' then Cricket.help(m['page'])
      else
        aim(m['ref'])
        live = @target if @target && Host.cricket?(@target)
        CanvasCommands.call(m, live && (m['t'] == 'page' ? Host.result_for(live, m['node']) : Host.state(live).result), live && Host.state(live).graph) { |g| live ? Shapes.context(live, g) : Context.new }&.each { |x| send(x) }
      end
    end

    # What the buttons in Entity Info depend on besides the published nodes.
    def buttons(d)
      g = Host.graph(d)
      [States.names(g), Draft.on?(g)]
    rescue CricketError
      nil
    end

    # An edit belongs to the component it was made on, even if another was selected meanwhile.
    def aim(ref)
      d = ref && ref != Host.ref(@target) && Host.all.find { |x| Host.ref(x) == ref }
      @target = d if d
    end

    # took: everything from the change on the canvas to this answer.
    def answer(report)
      Peek.clear
      send({ t: 'result', rev: @rev, took: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - @began) * 1000).round(1) }.merge(report))
    end

    def select(d)
      sel = Host.model.selection
      i = d.instances.find { |x| x.parent == Host.model.active_entities.parent }
      if i
        sel.clear
        sel.add(i)
      end
      show(d)
    end

    def inspect_values(m)
      v = @target && Host.values_of(@target, m['node'])&.dig(m['port'].to_sym)
      s = Report.output(v, (m['limit'] || 100).clamp(1, 1000))
      send(t: 'values_of', node: m['node'], port: m['port'], items: s[:sample], total: s[:count])
    end

    def export(graph)
      f = UI.savepanel('Save recipe', nil, "#{graph['name'].to_s.gsub(/[^\w -]/, '')}.cricket.json") or return
      File.write(f, JSON.pretty_generate(graph), encoding: 'UTF-8')
      send(t: 'toast', level: 'info', text: "Saved #{File.basename(f)}")
    end

    def import
      f = UI.openpanel('Open recipe', nil, 'Cricket recipes|*.json||') or return
      show(Host.create(JSON.parse(File.read(f, encoding: 'UTF-8'))))
    rescue JSON::ParserError
      raise CricketError, 'That file is not a Cricket recipe'
    end
  end
end
