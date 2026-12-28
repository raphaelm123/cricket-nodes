# frozen_string_literal: true

require 'minitest/autorun'

# Isolate SketchUp stubs from the other tests and never touch a real model.
class PurgePreviewTest < Minitest::Test
  Definition = Struct.new(:valid?)
  Model = Struct.new(:definitions, :events) do
    def valid? = true
    def start_operation(*) = events << :start
    def commit_operation = events << :commit
    def abort_operation = events << :abort
  end

  def setup
    @scope = Module.new
    @scope.const_set(:MB_YESNO, 4)
    @scope.const_set(:IDYES, 6)
    api = @scope.const_set(:Sketchup, Module.new)
    api.const_set(:Overlay, Class.new)
    @defs = %i[used unused]
    def @defs.purge_unused = delete(:unused)
    @model = Model.new(@defs, [])
    model = @model
    api.define_singleton_method(:active_model) { model }
    @ui = @scope.const_set(:UI, Module.new)
    %w[memory_notice host preview].each do |name|
      file = File.expand_path("../cricket/su/#{name}.rb", __dir__)
      @scope.module_eval(File.read(file), file)
    end
    @host = @scope::Cricket::Host
  end

  def test_memory_notice_is_advisory_and_only_shown_once
    notice = @scope::Cricket::MemoryNotice
    guard = @scope::Cricket.const_set(:Guard, Module.new)
    readings = [0, 99, 100, 101]
    guard.define_singleton_method(:used) { readings.shift }
    messages = []
    @scope::Sketchup.define_singleton_method(:status_text=) { |text| messages << text }
    notice.instance_variable_set(:@limit, 100)
    2.times { notice.check }
    assert_empty messages
    2.times { notice.check }
    assert_equal [notice::MESSAGE], messages
    assert_equal [101], readings
  end

  def test_confirmation_and_report
    @ui.define_singleton_method(:messagebox) { |*| 7 }
    @host.ask_purge
    assert_empty @model.events
    assert_equal %i[used unused], @defs
    messages = []
    @ui.define_singleton_method(:messagebox) { |text, *| messages << text; 6 }
    @host.ask_purge
    assert_equal %i[start commit], @model.events
    assert_equal [:used], @defs
    assert_match(/entire model/, messages.first)
    assert_equal 'Removed 1 unused definition.', messages.last
  end

  def test_only_invalid_definitions_lose_cached_results
    [true, false].each do |valid|
      state = @host::Live.new
      state.definition = Definition.new(valid)
      @host.live[valid] = state
    end
    @host.release_removed
    assert_equal [true], @host.live.keys
  end

  def test_preview_box_edges
    lines = @scope::Cricket::Peek::BOX_LINES
    assert_equal 24, lines.size
    assert_equal 12, lines.each_slice(2).to_a.uniq.size
    lines.each_slice(2) { |a, b| assert_includes [1, 2, 4], a ^ b }
    8.times { |k| assert_equal 3, lines.count(k) }
  end
end
