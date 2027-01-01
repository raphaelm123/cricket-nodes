# frozen_string_literal: true

module Cricket
  # Experimental, for controls on the canvas and in Entity Info. An uninterrupted series of heavy
  # edits replaces the last Cricket operation. No synthetic undo entries.
  module SliderHistory
    MIN_FACES = 5_000
    CONTROLS = %w[slider toggle choice].freeze # on the canvas; in Entity Info it is every control
    Ticket = Struct.new(:model, :definition, :before, :after)
    Step = Struct.new(:definition, :ticket, :stamp, :recipe, :serial, :commits)
    module_function

    def enabled? = !!(@enabled && @enabled == Sketchup.active_model)
    def busy? = !!@busy
    def replacements = @replacements || 0

    def reset
      @enabled = @ticket = nil
    end

    def toggle
      return reset if enabled?

      model = Host.model
      question = "Use one undo step for consecutive heavy changes in this model?\n\n" \
                 "Experimental. Test on a saved copy. Ctrl+Z will return to the start of the series. " \
                 "Intermediate values cannot be undone separately. Selection or generated entity IDs may change. " \
                 "This applies to controls in Entity Info, and to sliders, lists and switches on the Cricket canvas. " \
                 "It turns off when you switch or close models."
      return unless UI.messagebox(question, MB_YESNO) == IDYES && model.valid? && model == Sketchup.active_model

      @ticket = nil
      @replacements = 0
      @enabled = model
    end

    # Record even transparent commits by other extensions. Arm only if exactly
    # one commit was observed synchronously during our own replacement.
    # Another open model has undo steps of its own.
    def event(model, kind)
      return false if @enabled && model != @enabled

      @ticket = nil
      @serial = serial + 1
      @event = [model.object_id, kind]
      @travel == @event
    end

    def serial = @serial || 0
    def just?(n, m, kind) = serial == n + 1 && @event == [m.object_id, kind]

    def signature(d)
      [Writer.stamp(d), d.get_attribute(Host::DICT, 'recipe'), d.get_procedure_parameters]
    end

    def eligible?(d)
      return false unless enabled? && d.valid? && d.model == @enabled && !@enabled.active_path && d.procedural?
      return false if d.get_attribute(Host::DICT, 'held') || Held.pending?

      # After an undo the size is not known until the next rebuild. That one is ordinary, and a series can start with it.
      Writer.stamp(d) && (Host.state(d).writer.stats.nil? || heavy?(d))
    end

    def heavy?(d)
      state = Host.state(d)
      !state.stale && state.result&.ok? && state.writer.stats&.fetch(:faces, 0).to_i >= MIN_FACES
    end

    # Prepare the complete desired graph before calling this method. Undo also
    # changes the stored recipe, and must never erase the preceding slider values.
    def change(d, graph)
      raise CricketError, 'Another slider edit is in progress' if busy?

      return Host.replace(d, graph) unless eligible?(d)

      @busy = true
      begin
        replace(d, graph)
      ensure
        @travel = @busy = nil
      end
    end

    def replace(d, graph)
      m = d.model
      last, @ticket = @ticket, nil
      saved = signature(d)
      selection = m.selection.to_a
      base = saved
      if last && last.model == m && last.definition == d && last.after == saved
        travel(m, :undo)
        if current?(m, d, last.before)
          base = last.before
        else
          recover(m, d, saved)
          return Host.replace(d, graph) # unrelated top entry, now restored
        end
      end

      start = serial
      replaced = base != saved
      begin
        answer = Host.replace(d, graph, checked: (:sound if replaced))
      rescue StandardError
        raise unless replaced

        # An error in a node, or a drawing that failed. Do what ordinary editing does: keep the setting before as an undo
        # step, and accept this one with its error.
        put_back(m, d, base, saved, start)
        replaced = false
        base = signature(d)
        start = serial
        answer = Host.replace(d, graph)
      end

      if replaced && just?(start, m, :commit)
        Host.state(d).writer.discard(saved.first)
        @replacements = replacements + 1
      end
      if just?(start, m, :commit) && eligible?(d) && heavy?(d)
        after = signature(d)
        @ticket = Ticket.new(m, d, base, after) if after.first && after.first != base.first
      end
      answer
    ensure
      if selection && !selection.empty? && m.valid? && m == Sketchup.active_model && m.selection.empty?
        valid = selection.select(&:valid?)
        m.selection.add(valid) unless valid.empty?
      end
    end

    # Our own undo was followed by a rebuild that failed and was rolled back. Starting that rebuild cleared Redo, so the
    # setting before is built again. SketchUp reports the rollback as an undo.
    def put_back(m, d, base, saved, start)
      rolled_back = serial == start || just?(start, m, :undo) || just?(start, m, :abort)
      stop unless rolled_back && current?(m, d, base)
      begin
        Host.replace(d, Host.read(*saved.drop(1)), checked: :sound)
      rescue StandardError => e
        Cricket.log(e)
        stop('Cricket could not draw this, and went back to the start of the slider series. Save a copy and restart SketchUp if it happens again.')
      end
      stop unless signature(d).last == saved.last
    end

    private_class_method :replace, :put_back

    def current?(model, d, expected)
      model.valid? && model == Sketchup.active_model && d.valid? && d.model == model && d.procedural? && signature(d) == expected
    end

    def travel(model, kind)
      start = serial
      @travel = [model.object_id, kind]
      kind == :undo ? Sketchup.undo : Sketchup.redo
      return if just?(start, model, kind) && model.valid? && model == Sketchup.active_model

      stop
    ensure
      @travel = nil
    end

    # ---- Entity Info -----------------------------------------------------------
    # There SketchUp makes the undo step itself, and nothing may be undone inside it. So that step gets the new value only, with
    # the mark of Held. Right after it the step is taken back, and the change is made like one on the canvas.

    # => true when the shape is left for `finish`
    def hold?(m, d)
      if @step
        ours if Held.pending? # the next value of the same drag
        return false
      end
      return false if busy? || !eligible?(d)

      step = Step.new(d, @ticket, Writer.stamp(d), d.get_attribute(Host::DICT, 'recipe'), serial, 1)
      if Held.button?
        return false unless Held.wait?(m, d, Host.state(d).took) # quick enough to follow the slider

        @step = step # Held calls finish when the button is let go
      else
        @step = step
        Held.mark(d)
        UI.start_timer(0, false) { finish(m, d) }
      end
      true
    end

    def holding?(d) = !!@step && @step.definition == d

    # One more operation of our own belongs to the step.
    def ours = (@step.commits += 1 if @step)

    def drop = @step = nil

    def finish(m, d)
      step, @step = @step, nil
      return unless step && m.valid? && d.valid? && d.get_attribute(Host::DICT, 'held') # a rebuild in between has done it

      if enabled? && m == @enabled && !busy? && serial == step.serial + step.commits
        graph = Host.graph(d)
        values = d.get_procedure_parameters
        if take_back(m, d, step)
          @ticket = step.ticket # `replace` checks that it still fits
          change(d, graph) unless d.get_procedure_parameters == values # the same as before: the shape is right already
          return SavedSettings.refresh(d) # or Entity Info could hand back the values from before
        end
      end
      Held.join(m, false) do
        Held.done(d)
        d.run_procedures(:force)
      end
    rescue StandardError => e
      Cricket.log(e)
      UI.messagebox(e.message)
    end

    # The mark tells when our step is gone. SketchUp may keep the first value of a drag apart from the others, so it can take
    # more than one undo, but never more than there were operations of our own.
    def take_back(m, d, step)
      back = 0
      while back < step.commits
        travel(m, :undo)
        back += 1
        break unless d.valid? && Writer.stamp(d) == step.stamp && d.get_attribute(Host::DICT, 'recipe') == step.recipe
        return true unless d.get_attribute(Host::DICT, 'held')
      end
      back.times { travel(m, :redo) }
      false
    end

    private_class_method :take_back

    def recover(m, d, saved)
      travel(m, :redo)
      stop unless current?(m, d, saved)
    end

    def stop(why = 'Cricket stopped the experimental edit. Check the last undo and the model before saving.')
      reset
      Editor.undone if defined?(Editor)
      raise CricketError, why
    end
  end
end
