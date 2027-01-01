# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'
require_relative '../cricket/su/slider_history'

# A small undo stack with transparent changes and optional missed callbacks.
# No calls to SketchUp or any installed extension.
class SliderHistoryTest < Minitest::Test
  include Cricket
  Model = Struct.new(:selection, :active_path, :owner) do
    def valid? = true
    def start_operation(_name, _quiet, more, joined) = owner.start(more, joined)
    def commit_operation = owner.commit
  end
  Component = Struct.new(:model, :value, :stamp, :recipe, :held, :owner) do
    def valid? = true
    def procedural? = true
    def get_attribute(_dict, key)
      { 'recipe' => recipe.to_s, 'held' => held }[key]
    end

    def set_attribute(_dict, _key, mark) = self.held = mark
    def delete_attribute(_dict, _key) = self.held = nil
    def run_procedures(_how) = owner.draw(self)

    def get_procedure_parameters = { 'x' => value }
  end

  def setup
    @history = SliderHistory
    @history.reset
    @m = Model.new([], nil, self)
    @a, @b = [1, 2].map { |id| Component.new(@m, 0, id, 0, nil, self) }
    @timers = {}
    @told = []
    @draws = @refreshed = 0
    @more = @button = false
    @took = 900
    @extra = @undos = @redos = 0
    @stack, @future = [], []
    @next = 2
    @scope = {}
    api = constant(:Sketchup)
    ui = constant(:UI)
    writer = constant(:Writer)
    held = constant(:Held)
    host = constant(:Host)
    constant(:MB_YESNO, 4)
    constant(:IDYES, 6)
    host.const_set(:DICT, 'cricket')
    @current = @m
    @faces = 5000
    @accept = true
    owner = self
    api.define_singleton_method(:active_model) { owner.current }
    api.define_singleton_method(:undo) { owner.undo }
    api.define_singleton_method(:redo) { owner.redo_edit }
    ui.define_singleton_method(:messagebox) { |text, *| owner.told << text; owner.accept ? 6 : 7 }
    writer.define_singleton_method(:stamp) { |d| d.stamp }
    settings = constant(:SavedSettings)
    settings.define_singleton_method(:refresh) { |_| owner.refreshed }
    load File.expand_path('../cricket/su/held.rb', __dir__) # the real one, in the module made above
    held.define_singleton_method(:button?) { owner.button }
    api.define_singleton_method(:status_text=) { |_| }
    ui.define_singleton_method(:start_timer) { |_, again = false, &b| owner.timer(again, b) }
    ui.define_singleton_method(:stop_timer) { |id| owner.timers.delete(id) }
    host.define_singleton_method(:graph) { |d| d.value }
    host.define_singleton_method(:model) { owner.current }
    host.define_singleton_method(:state) { |d| owner.state(d) }
    host.define_singleton_method(:replace) { |d, value, checked: nil| owner.write(d, value, checked) }
    Cricket.define_singleton_method(:log) { |_| } unless Cricket.respond_to?(:log)
    host.define_singleton_method(:read) { |text, _params| Integer(text) }
  end

  def constant(name, value = Module.new)
    @scope[name] = Cricket.const_get(name, false) if Cricket.const_defined?(name, false)
    Cricket.send(:remove_const, name) if @scope.key?(name)
    @scope[name] ||= nil
    Cricket.const_set(name, value)
  end

  def teardown
    @history.reset
    @scope.each do |name, old|
      Cricket.send(:remove_const, name)
      Cricket.const_set(name, old) if old
    end
  end

  attr_reader :current, :accept, :button, :timers, :told
  State = Struct.new(:stale, :result, :writer, :took)
  Result = Struct.new(:ok?)
  TestWriter = Struct.new(:stats, :discarded) do
    def discard(stamp) = discarded << stamp
  end
  def state(_d) = State.new(false, Result.new(true), TestWriter.new(@unknown ? nil : { faces: @faces }, @discarded ||= []), @took)

  def setup_again
    teardown
    @fail = @unknown = nil
    setup
  end
  def now = [@a, @b].map { |d| [d.value, d.stamp, d.recipe, d.held] } << @extra

  def back(all)
    [@a, @b].zip(all) { |d, x| d.value, d.stamp, d.recipe, d.held = x }
    @extra = all.last
  end

  def timer(again, block)
    @timers[id = (@ids = (@ids || 0) + 1)] = [again, block]
    id
  end

  def tick
    @timers.to_a.each do |id, (again, block)|
      next unless @timers.key?(id)

      @timers.delete(id) unless again
      block.call
    end
  end

  def refreshed = @refreshed += 1

  # One undo step for operations that are joined to the one before.
  def start(more, joined)
    @stack << now unless @more || (joined && !(@apart && @stack.last && @future.empty? && (@a.held || @b.held) && @values == 1))
    @future.clear
    @more = more
  end

  def commit = @history.event(@m, :commit) || true

  def draw(d)
    @draws += 1
    @unknown = false
    d.stamp = (@next += 1)
    d.held = nil
  end

  # What SketchUp does when a control changes in Entity Info: an operation of its own, with the procedure inside.
  def info(d, value)
    @values = d.held ? @values + 1 : 1
    start(false, false)
    d.value = value
    draw(d) unless @history.hold?(@m, d) || Cricket::Held.wait?(@m, d, @took)
    commit
  end

  def type(d, value)
    info(d, value)
    tick
  end

  def drag(d, *values)
    @button = true
    values.each { |v| info(d, v); tick }
    @button = false
    tick
  end

  def undo
    @undos += 1
    @future.push(now)
    back(@stack.pop)
    @history.event(@m, :undo)
  end

  def redo_edit
    @redos += 1
    @stack.push(now)
    back(@future.pop)
    @history.event(@m, :redo)
  end

  def write(d, value, checked)
    if checked && @fail
      # SketchUp reports the rollback of our own operation as an undo, and starting it has already cleared Redo.
      @future.clear
      @history.event(@m, @fail)
      @fail = nil unless @broken # one value that cannot be drawn, or nothing can be drawn any more
      raise CricketError, 'Failed procedure'
    end
    @stack << now
    @future.clear
    @unknown = false
    d.value = d.recipe = value
    d.stamp = (@next += 1)
    d.held = nil
    @draws += 1
    @history.event(@m, :commit)
    @history.event(@m, :commit) if @double
    :ok
  end

  def test_explicit_and_limited
    refute @history.enabled?
    @accept = false
    @history.toggle
    refute @history.eligible?(@a)
    @accept = true
    @history.toggle
    assert @history.eligible?(@a)
    @faces = 4999
    refute @history.eligible?(@a)
    @faces = 5000
    @m.active_path = [:editing]
    refute @history.eligible?(@a)
    @current = Model.new([1])
    refute @history.enabled?
  end

  def test_consecutive_then_other_component_and_transparent_edits
    @history.toggle
    10.times { |i| assert_equal :ok, @history.change(@a, i + 1) }
    assert_equal 1, @stack.size
    assert_equal 9, @undos
    assert_equal 9, @history.replacements
    assert_equal 9, @discarded.uniq.size
    @history.change(@b, 11)
    @extra += 1
    @history.event(@m, :commit)
    @history.change(@b, 12)
    @history.change(@b, 13)
    assert_equal [10, 13, 1], [@a.value, @b.value, @extra]
    undo
    assert_equal [10, 11, 1], [@a.value, @b.value, @extra]
    undo
    assert_equal [10, 0, 0], [@a.value, @b.value, @extra]
    undo
    assert_equal 0, @a.value
    redo_edit
    assert_equal 10, @a.value
  end

  def test_unobserved_unrelated_top_is_redone_before_normal_edit
    @history.toggle
    @history.change(@a, 1)
    @stack << now
    @extra = 11
    @history.change(@a, 2)
    assert_equal [1, 1, 11, 2], [@undos, @redos, @extra, @a.value]
    undo
    assert_equal [1, 11], [@a.value, @extra]
  end

  # The series goes back first, and then the change is an ordinary one: Ctrl+Z gives the last good setting.
  def test_failed_edit_falls_back_to_ordinary_editing
    %i[undo abort].each do |reported|
      setup_again
      @history.toggle
      3.times { |i| @history.change(@a, i + 1) }
      @fail = reported
      assert_equal :ok, @history.change(@a, 9)
      assert_equal 9, @a.value
      refute @history.busy?
      assert @history.enabled?
      undo
      assert_equal 3, @a.value
      undo
      assert_equal 0, @a.value
      assert_empty @stack
    end
  end

  def test_stop_when_the_rollback_is_not_what_was_expected
    @history.toggle
    2.times { |i| @history.change(@a, i + 1) }
    @fail = :commit
    assert_raises(CricketError) { @history.change(@a, 9) }
    refute @history.enabled?
    refute @history.busy?
  end

  def test_stop_when_nothing_can_be_drawn_any_more
    @history.toggle
    2.times { |i| @history.change(@a, i + 1) }
    @fail = :undo
    @broken = true
    error = assert_raises(CricketError) { @history.change(@a, 9) }
    assert_match(/start of the slider series/, error.message)
    assert_equal 0, @a.value
    assert_empty @stack
    refute @history.enabled?
  end

  def test_stop_when_the_last_good_setting_does_not_come_back
    @history.toggle
    2.times { |i| @history.change(@a, i + 1) }
    @fail = :undo
    Cricket::Host.define_singleton_method(:read) { |*| 77 }
    assert_raises(CricketError) { @history.change(@a, 9) }
    refute @history.enabled?
  end

  # The size is not known after an undo. One ordinary change measures it, and the next can already replace that one.
  def test_only_one_ordinary_change_after_an_undo
    @history.toggle
    2.times { |i| @history.change(@a, i + 1) }
    undo
    @unknown = true
    assert @history.eligible?(@a)
    before = @history.replacements
    @history.change(@a, 5)
    @history.change(@a, 6)
    assert_equal before + 1, @history.replacements
    undo
    assert_equal 0, @a.value
  end

  def test_a_light_recipe_never_starts_a_series
    @history.toggle
    @faces = 10
    @unknown = true
    3.times { |i| @history.change(@a, i + 1) }
    assert_equal [0, 3], [@undos, @stack.size]
  end

  def test_extra_callbacks_or_changed_stamp_prevent_undo
    @history.toggle
    @double = true
    @history.change(@a, 1)
    @double = false
    @history.change(@a, 2)
    @a.stamp = 23
    @history.change(@a, 3)
    %i[path abort undo redo].each do |event|
      @history.event(@m, event)
      @history.change(@a, @a.value + 1)
    end
    assert_equal 0, @undos
  end

  # SketchUp saves by itself every few minutes, and each save makes an empty step.
  def test_a_save_does_not_end_the_series
    watcher = File.read(File.expand_path('../cricket/main.rb', __dir__), encoding: 'utf-8')[/class UndoWatcher.*?^    end$/m]
    assert_includes watcher, 'onTransactionCommit'
    refute_match(/on(PreSave|Save|PostSave|Autosave)Model|onTransactionEmpty/, watcher)
  end

  def test_another_open_model_does_not_end_the_series
    @history.toggle
    other = Model.new([1])
    @history.change(@a, 1)
    %i[commit abort undo path].each_with_index do |kind, i|
      refute @history.event(other, kind)
      @history.change(@a, i + 2)
      assert_equal i + 1, @history.replacements, kind
    end
    info(@a, 9)
    @history.event(other, :commit)
    tick
    assert_equal [9, 1, 5], [@a.value, @stack.size, @history.replacements]
    undo
    assert_equal 0, @a.value
  end

  def test_interleaved_edits_preserve_unrelated_state
    @history.toggle
    random = Random.new(47)
    a = b = extra = 0
    1000.times do |i|
      case random.rand(8)
      when 0, 1
        @stack << now if random.rand(2).zero?
        @extra = (extra += 1)
        @history.event(@m, :commit)
      when 2, 3
        @history.change(@b, b = i)
      else
        @history.change(@a, a = i)
      end
      assert_equal [a, b, extra], [@a.value, @b.value, @extra]
    end
    assert_operator @undos, :>, 150
  end

  # ---- Entity Info ---------------------------------------------------------

  def test_entity_info_is_one_series_with_the_canvas
    @history.toggle
    [1, 2, 3].each { |v| type(@a, v) }
    drag(@a, 4, 5, 6)
    @history.change(@a, 7)
    type(@a, 8)
    assert_equal [8, nil], [@a.value, @a.held]
    assert_equal 6, @draws, 'one for each change, also for a whole drag'
    assert_equal 1, @stack.size
    assert_equal 5, @history.replacements
    assert_equal 5, @refreshed
    undo
    assert_equal 0, @a.value
    redo_edit
    assert_equal [8, nil], [@a.value, @a.held]
    assert_empty @timers
    refute @history.holding?(@a)
  end

  # SketchUp 27.0.300 does not join the first value of a drag to the others.
  def test_a_drag_in_two_undo_steps
    @history.toggle
    @apart = true
    type(@a, 1)
    drag(@a, 2, 3, 4)
    assert_equal [4, nil, 1], [@a.value, @a.held, @stack.size]
    assert_operator @undos, :>, 2
    drag(@a, 5, 6)
    assert_equal [6, 1], [@a.value, @stack.size]
    undo
    assert_equal 0, @a.value
  end

  def test_entity_info_is_as_before_when_off_or_light
    2.times do |i|
      setup_again
      @history.toggle if i == 1
      @faces = 10
      type(@a, 1)
      drag(@a, 2, 3)
      type(@a, 4)
      assert_equal [4, nil, 3, 3, 0, 0], [@a.value, @a.held, @stack.size, @draws, @undos, @refreshed]
    end
  end

  def test_a_quick_recipe_still_follows_the_slider
    @history.toggle
    @took = 20
    drag(@a, 1, 2, 3)
    assert_equal [3, 3, 0], [@a.value, @draws, @undos]
  end

  def test_an_edit_at_the_same_moment_is_never_taken_back
    # another extension: a step of its own, one joined to ours, and one that is not reported
    [[false, true], [true, true], [false, false]].each do |joined, reported|
      setup_again
      @history.toggle
      type(@a, 1)
      info(@a, 2)
      start(false, joined)
      @extra = 5
      commit if reported
      tick
      assert_equal [2, nil, 5], [@a.value, @a.held, @extra]
      assert_equal 0, @history.replacements
      type(@a, 3)
      assert_equal [3, 5], [@a.value, @extra]
      undo
      assert_equal 5, @extra
    end
  end

  def test_a_second_value_before_the_first_is_drawn
    @history.toggle
    info(@a, 1)
    info(@a, 2)
    tick
    assert_equal [2, nil, 1], [@a.value, @a.held, @draws]
    refute @history.holding?(@a)
    type(@a, 3)
    assert_equal 3, @a.value
  end

  def test_the_same_value_again
    @history.toggle
    type(@a, 1)
    type(@a, 1)
    drag(@a, 5, 6, 1)
    assert_equal [1, nil, 1, 1], [@a.value, @a.held, @draws, @stack.size]
    type(@a, 2)
    assert_equal 1, @history.replacements, 'the series goes on'
  end

  def test_switched_off_before_it_is_drawn
    @history.toggle
    info(@a, 1)
    @history.reset
    tick
    assert_equal [1, nil, 1, 0], [@a.value, @a.held, @draws, @undos]
  end

  def test_a_value_in_entity_info_that_gives_an_error
    @history.toggle
    2.times { |i| type(@a, i + 1) }
    @fail = :undo
    type(@a, 9)
    assert_equal [9, nil], [@a.value, @a.held]
    assert @history.enabled?
    undo
    assert_equal 2, @a.value
  end

  def test_entity_info_says_so_when_it_has_to_stop
    @history.toggle
    2.times { |i| type(@a, i + 1) }
    @told.clear
    @fail = :undo
    @broken = true
    type(@a, 9)
    assert_match(/start of the slider series/, @told.first)
    refute @history.enabled?
    refute @history.busy?
  end

  def test_entity_info_mixed_with_everything_else
    @history.toggle
    random = Random.new(11)
    a = b = extra = 0
    1000.times do |i|
      case random.rand(9)
      when 0
        start(false, random.rand(2).zero?)
        @extra = (extra += 1)
        commit
      when 1, 2 then type(@b, b = i)
      when 3 then drag(@b, i + 5000, b = i)
      when 4 then @history.change(@a, a = i)
      when 5
        drag(@a, i + 5000, i + 6000, a = i)
      when 6
        info(@a, a = i)
        start(false, random.rand(2).zero?)
        @extra = (extra += 1)
        commit
        tick
      else type(@a, a = i)
      end
      assert_equal [a, b, extra, nil, nil], [@a.value, @b.value, @extra, @a.held, @b.held], "step #{i}"
    end
    assert_operator @history.replacements, :>, 150
  end
end
