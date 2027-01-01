# frozen_string_literal: true

module Cricket
  # The buttons in Entity Info that save the controls under a name and bring them back.
  module SavedSettings
    module_function

    def ask(d)
      g = Host.graph(d)
      name = UI.inputbox(['Name'], [States.active(g) || "Settings #{g.states.size + 1}"], 'Save these settings') or return
      save(d, name.first)
    rescue CricketError => e
      UI.messagebox(e.message)
    rescue StandardError => e
      Cricket.log(e)
    end

    def save(d, name)
      Host.save_state(d, name)
      shown(d)
    end

    def use(d, index)
      s = Host.graph(d).states[index] or return
      Host.load_state(d, s['name'])
      shown(d)
    rescue CricketError => e
      UI.messagebox(e.message)
    rescue StandardError => e
      Cricket.log(e)
    end

    def draft(d)
      Host.draft(d, !Draft.on?(Host.graph(d)))
      shown(d)
    rescue CricketError => e
      UI.messagebox(e.message)
    rescue StandardError => e
      Cricket.log(e)
    end

    def shown(d)
      Editor.show(d, 'states') if Editor.visible? && Host.current == d
      refresh(d)
    end

    # After a change that did not come from Entity Info. SketchUp goes on showing the old values there, and the next change in
    # Entity Info would hand all of them back and undo this one. Waits for the end of a drag.
    def refresh_soon(d)
      UI.stop_timer(@soon) if @soon
      @soon = UI.start_timer(0.5, false) do
        @soon = nil
        refresh(d) if d.valid?
      end
    end

    # SketchUp asks for the buttons only when something is selected, so select it again.
    def refresh(d)
      UI.stop_timer(@soon) if @soon
      @soon = nil
      sel = Host.model.selection
      return unless sel.size == 1 && sel[0].respond_to?(:definition) && sel[0].definition == d

      i = sel[0]
      sel.clear
      sel.add(i)
    end
  end
end
