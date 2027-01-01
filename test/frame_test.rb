# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../cricket/engine'
require_relative '../cricket/su/host'
require_relative '../cricket/su/slider_history'
require_relative '../cricket/su/writer'
require_relative '../cricket/su/film'

class FrameTest < Minitest::Test
  include Cricket
  Definition = Struct.new(:model, :recipe, :parameters, :stamp) do
    def valid? = true
    def procedural? = true
    def persistent_id = 42
    def get_attribute(_, key) = { 'recipe' => recipe, 'write_stamp' => stamp }[key]
    def get_procedure_parameters = parameters
    def name = 'Test'

    def set_attribute(_, key, value)
      self.recipe = value if key == 'recipe'
    end

    def set_procedure_parameters(values)
      self.parameters = values
      run_procedures(:force)
    end

    def run_procedures(*)
      self.stamp = Cricket::Writer.next_stamp
      s = Cricket::Host.state(self)
      s.evaluator.kept.clear
      s.evaluator.cache.clear
      return if model.fail == :drawing # the procedure reports it to SketchUp and does not raise

      s.result = Struct.new(:ok?).new(!(model.fail == :procedure && parameters['x'].zero?)) # only 0 gives an error in a node
      s.writer.instance_variable_set(:@stats, { faces: 10_000 })
      s.report = { stats: s.writer.stats }
      s.stale = false
    end
  end

  class Model
    attr_accessor :definition, :fail, :bad_abort
    attr_reader :events, :pictures, :selection
    def initialize
      @events = []
      @pictures = []
      @selection = []
      @undo = []
      @redo = []

    end

    def valid? = true
    def active_path = nil
    def active_view = self
    def refresh = nil
    def vpwidth = 800
    def vpheight = 600

    def start_operation(_, disable_ui, transparent_next, transparent)
      raise 'Unexpected operation' if @saved || !disable_ui || transparent_next || transparent

      @events << :start
      @saved = definition.to_a
    end

    def commit_operation
      @events << :commit
      @undo << @saved
      @saved = nil
      @redo.clear
      Cricket::Host.committed(self)
      Cricket::SliderHistory.event(self, :commit)
      true
    end

    def travel(event)
      @events << event
      source, dest = event == :undo ? [@undo, @redo] : [@redo, @undo]
      dest.push(definition.to_a)
      source.pop.each_with_index { |value, index| definition[index] = value }
      Cricket::SliderHistory.event(self, event)
      Cricket::Host.forget(self)
    end

    def abort_operation
      @events << :abort
      @saved.each_with_index { |value, index| definition[index] = value }
      @saved = nil
      @redo.clear
      Cricket::SliderHistory.event(self, :undo) # as SketchUp 27.0.300 does
      Cricket::Host.forget(self) unless Cricket::Host.temporary?(self)
      !bad_abort
    end

    def write_image(options)
      @pictures << definition.parameters['x']
      raise 'Disk full' if fail == :raise
      return false if fail

      File.binwrite(options.fetch(:filename), 'stub')
      true
    end
  end

  def setup
    @model = Model.new
    model = @model
    @stubs = %i[Sketchup Held Picks SavedSettings].to_h do |name|
      [name, (Cricket.const_get(name, false) if Cricket.const_defined?(name, false))]
    end
    @stubs.each_key do |name|
      Cricket.send(:remove_const, name) if @stubs[name]
      Cricket.const_set(name, Module.new)
    end
    Cricket::Sketchup.define_singleton_method(:active_model) { model }
    Cricket::Sketchup.define_singleton_method(:status_text=) { |_| }
    Cricket::Sketchup.define_singleton_method(:undo) { model.travel(:undo) }
    Cricket::Sketchup.define_singleton_method(:redo) { model.travel(:redo) }
    Cricket::SavedSettings.define_singleton_method(:refresh_soon) { |_| }
    Cricket::Picks.define_singleton_method(:keep) { |*| }
    Cricket::Picks.define_singleton_method(:gather) { |*| }
    Cricket::Held.define_singleton_method(:pending?) { false }
    recipe = { name: 'Test', nodes: [{ id: 'x', type: 'slider', publish: true, inputs: { min: 0, max: 2, step: 1, value: 1 } }] }
    @d = @model.definition = Definition.new(@model, JSON.generate(recipe), { 'x' => 1 }, 'original')
    @initial = SliderHistory.signature(@d)
    @state = Host.state(@d)
    @state.evaluator.kept[:test] = [1]
    @state.evaluator.cache[:test] = [2]
  end

  def teardown
    SliderHistory.reset
    Host.live.clear
    @stubs.each do |name, old|
      Cricket.send(:remove_const, name)
      Cricket.const_set(name, old) if old
    end
  end

  # Exercise the actual editor entry point, Host.replace, Host.forget and
  # transaction wrappers together. Only the SketchUp procedure is simulated.
  def test_canvas_undo_failure_and_entity_info_boundary
    edit = ->(v) { Host.canvas_value(@d, 'x', 'value', v, join: false) }
    edit.call(2)
    edit.call(0)
    assert_equal [:start, :commit] * 2, @model.events
    SliderHistory.instance_variable_set(:@enabled, @model)
    edit.call(1)
    edit.call(2)
    assert_equal [:undo, :start, :commit], @model.events.last(3)
    assert_equal 2, @d.parameters['x']
    @model.fail = :procedure
    edit.call(0) # an error in a node: accepted, as in ordinary editing
    assert_equal %i[undo start abort start commit start commit], @model.events.last(7)
    assert_equal 0, @d.parameters['x']
    @model.fail = nil
    @model.travel(:undo)
    assert_equal 2, @d.parameters['x']
    @model.travel(:undo)
    assert_equal 0, @d.parameters['x']
    @model.travel(:redo)
    assert_equal 2, @d.parameters['x']
    edit.call(1)
    Host.set_values(@d, { 'x' => 2 })
    edit.call(0)
    assert_equal [:start, :commit] * 3, @model.events.last(6)
    assert_equal 0, @d.parameters['x']
  end

  # Lists and switches on the canvas join the series of the sliders. Another input of a control does not.
  def test_canvas_lists_and_switches
    recipe = { name: 'Test', nodes: [
      { id: 'x', type: 'slider', publish: true, inputs: { min: 0, max: 2, step: 1, value: 1 } },
      { id: 'on', type: 'toggle', publish: true, inputs: { value: true } },
      { id: 'kind', type: 'choice', publish: true, inputs: { options: %w[a b c], value: 'a' } }
    ] }
    @d.recipe = JSON.generate(recipe)
    @d.parameters = { 'x' => 1, 'on' => true, 'kind' => 'a' }
    Host.live.clear
    SliderHistory.instance_variable_set(:@enabled, @model)
    [['x', 2], ['on', false], ['kind', 'b'], ['kind', 'c']].each { |id, v| Host.canvas_value(@d, id, 'value', v, join: false) }
    assert_equal({ 'x' => 2, 'on' => false, 'kind' => 'c' }, @d.parameters)
    assert_equal [:start, :commit] + [:undo, :start, :commit] * 3, @model.events
    @model.events.clear
    Host.canvas_value(@d, 'x', 'max', 5, join: false)
    assert_equal %i[start commit], @model.events
  end

  def verify_original
    assert_equal @initial, SliderHistory.signature(@d)
    assert_same @state, Host.state(@d)
    assert_equal [1], @state.evaluator.kept[:test]
    assert_equal [2], @state.evaluator.cache[:test]
    refute Host.temporary?(@model)
  end

  def test_export_never_commits_or_overwrites
    Dir.mktmpdir do |dir|
      assert_equal 3, Film.save(@d, 'x', 6, dir)
      assert_equal [0, 1, 2], @model.pictures
      assert_raises(CricketError) { Film.save(@d, 'x', 6, dir) }
      assert_equal [:start, :abort] * 3, @model.events
      verify_original
    end
  end

  # A value that gives an error in a node is part of the film.
  def test_a_node_error_does_not_stop_the_film
    Dir.mktmpdir do |dir|
      @model.fail = :procedure
      @model.define_singleton_method(:write_image) { |o| File.binwrite(o.fetch(:filename), 'stub') && true }
      assert_equal 3, Film.save(@d, 'x', 6, dir)
      verify_original
    end
  end

  def test_a_drawing_that_fails_stops_the_film
    Dir.mktmpdir do |dir|
      @model.fail = :drawing
      assert_raises(CricketError) { Film.save(@d, 'x', 6, dir) }
      assert_empty Dir.children(dir)
      verify_original
    end
  end

  def test_failure_always_rolls_back
    Dir.mktmpdir do |dir|
      @model.fail = true
      assert_raises(CricketError) { Film.save(@d, 'x', 2, dir) }
      verify_original
      @model.fail = :raise
      assert_raises(RuntimeError) { Film.save(@d, 'x', 2, dir) }
      verify_original
      assert_equal [:start, :abort] * 2, @model.events
    end
  end

  def test_stop_if_rollback_cannot_be_confirmed
    @model.bad_abort = true
    Dir.mktmpdir do |dir|
      error = assert_raises(CricketError) { Film.save(@d, 'x', 2, dir) }
      assert_match(/original geometry/, error.message)
      assert_equal [:start, :abort], @model.events
      assert @state.stale
      refute Host.temporary?(@model)
    end
  end
end
