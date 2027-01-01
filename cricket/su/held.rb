# frozen_string_literal: true

require 'fiddle'

module Cricket
  # A slider in Entity Info gives a new value at every step of a drag, and SketchUp runs the procedure for each of them before the
  # slider may move on. A recipe that takes a while therefore waits until the mouse button is let go. The whole drag is one undo step.
  module Held
    QUICK = 100 # ms: a recipe this quick follows the slider

    module_function

    # Windows only. Elsewhere, and if Windows cannot be asked, every step is worked out as before.
    def pending? = !!@late

    def button?
      return false unless Sketchup.platform == :platform_win

      @key ||= Fiddle::Function.new(Fiddle.dlopen('user32')['GetAsyncKeyState'], [Fiddle::TYPE_INT], Fiddle::TYPE_SHORT)
      [1, 2].any? { |k| (@key.call(k) & 0x8000) != 0 } # 2: for whoever swapped the buttons
    rescue StandardError => e
      Cricket.log(e) unless @told
      @told = true
      false
    end

    # => true when this step is left for later. `took`: ms of the last rebuild, nil when not known yet.
    def wait?(m, d, took)
      if (took && took < QUICK) || !button?
        @late = nil if @late == d # this run does it
        return false
      end

      @late = d
      mark(d) # belongs to this step, so undo sees that the shape is an older one
      UI.start_timer(0, false) { join(m, true) { mark(d) } if @late == d && d.valid? }
      @timer ||= UI.start_timer(0.05, true) { let_go(m, d) unless button? }
      Sketchup.status_text = 'Let go to see the result'
      true
    end

    def let_go(m, d)
      UI.stop_timer(@timer) if @timer
      @timer = nil
      late = @late
      @late = nil
      Sketchup.status_text = ''
      return SliderHistory.drop unless m.valid? && d.valid?

      if late == d && SliderHistory.holding?(d)
        join(m, false) { mark(d) } # the mark stays until the whole drag is taken back
        return SliderHistory.finish(m, d)
      end

      SliderHistory.drop
      join(m, false) do
        mark(d)
        done(d)
        d.run_procedures(:force) if late == d
      end
    rescue StandardError => e
      Cricket.log(e)
    end

    def mark(d) = d.set_attribute(Host::DICT, 'held', (@count = (@count || 0) + 1))
    def done(d) = (d.delete_attribute(Host::DICT, 'held') if d.get_attribute(Host::DICT, 'held'))

    # Two steps that came at once are not joined. Undo and redo do not stop there: the controls would not go with the shape.
    def pass(m, redo_it)
      return if @late || !@count # nothing was dragged since SketchUp started

      UI.start_timer(0, false) do
        next unless m.valid? && Host.all.any? { |d| d.get_attribute(Host::DICT, 'held') }

        redo_it ? Sketchup.send_action('editRedo:') : Sketchup.undo
      end
    end

    # Adds to the undo step before, and with `more` the next step as well: SketchUp makes one of every value.
    def join(m, more)
      SliderHistory.ours
      m.start_operation('Change', true, more, true)
      yield
    ensure
      m.commit_operation
    end
  end
end
