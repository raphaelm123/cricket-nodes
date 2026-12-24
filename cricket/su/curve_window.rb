# frozen_string_literal: true

module Cricket
  # A small window with one curve and its points, opened from a button in Entity Info.
  # SketchUp's Controls panel has no curve of its own to offer.
  module CurveWindow
    PREFIX = 'cricket_curve_'

    module_function

    def visible? = !@dialog.nil? && @dialog.visible?

    def open(definition, id)
      @target = definition
      @id = id
      if visible?
        @dialog.bring_to_front
        return show
      end
      @ready = false
      @dialog = UI::HtmlDialog.new(dialog_title: 'Cricket curve', preferences_key: 'cricket.curve', scrollable: false, resizable: true,
                                   width: 460, height: 380, min_width: 280, min_height: 240, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.add_action_callback('cricket') { |_, json| receive(json) }
      @dialog.set_file(File.expand_path('../ui/curve.html', __dir__))
      @dialog.show
    end

    def close = visible? && @dialog.close

    def send(msg)
      @dialog.execute_script("window.CricketCurve&&window.CricketCurve.receive(#{JSON.generate(msg)})") if visible? && @ready
    end

    def show(graph = nil)
      return close unless @target && Host.cricket?(@target)

      g = graph || Host.graph(@target)
      n = g[@id]
      return close unless n && POINT_EDITORS.include?(n.type)

      # How long the last rebuild took tells the window whether it can follow a drag live.
      send({ t: 'curve', recipe: g.name, ms: Host.state(@target).result&.ms }.merge(state(n)))
    end

    def state(node)
      now = ->(k) { node.inputs.fetch(k, node.spec.inputs[k.to_sym].default) }
      { label: node.title, note: node.note, points: now.('points'), smooth: now.('smooth') }
    end

    # After a rebuild that this window did not cause, such as a change on the canvas.
    def rebuilt(definition, graph)
      return if @sending || !visible? || definition != @target

      UI.start_timer(0, false) { show(graph) }
    end

    # After an undo, or when a component was deleted.
    def refresh = visible? && UI.start_timer(0, false) { show }

    def receive(json)
      m = JSON.parse(json)
      @sending = true
      case m['t']
      when 'ready'
        @ready = true
        show
      when 'set' then set(m)
      end
    rescue CricketError => e
      send(t: 'done', error: e.message)
    rescue StandardError => e
      Cricket.log(e)
      send(t: 'done', error: "#{e.class.name.split('::').last}: #{e.message}")
    ensure
      @sending = false
    end

    # One drag is one undo step, however many changes it sends.
    def set(msg)
      raise CricketError, 'This component is no longer in the model' unless @target && Host.cricket?(@target)
      raise CricketError, 'Go back to the model with this component first' unless @target.model == Sketchup.active_model

      t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      r = Host.set_values(@target, { @id => { 'points' => msg['points'], 'smooth' => msg['smooth'] } }, join: @dragging ? true : false)
      @dragging = msg['final'] == false
      wrong = (r[:nodes] || {}).find { |_, n| n[:error] }
      send(t: 'done', ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - t) * 1000).round, error: wrong && "#{wrong[0]}: #{wrong[1][:error]}")
      Editor.curve_changed(@target) unless @dragging
    end
  end
end
