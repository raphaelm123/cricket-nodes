# frozen_string_literal: true

require_relative 'solid_helper'

# Just enough of SketchUp to see what the Writer places and what it leaves alone. SketchUp itself is not in this test.
module FakeSketchup
  class Thing
    def initialize = @a = {}
    def get_attribute(d, k, default = nil) = @a.fetch([d, k], default)
    def set_attribute(d, k, v) = @a[[d, k]] = v
    def delete_attribute(d, k) = @a.delete([d, k])
  end

  class Face < Thing; end
  class Edge < Thing; end
  class Group < Thing; end
  class ConstructionPoint < Thing; end

  class Place
    def identity? = true
  end

  class ComponentInstance < Thing
    attr_accessor :name, :material, :layer, :definition, :transformation

    def initialize(definition, layer)
      super()
      @definition = definition
      @name = ''
      @layer = layer
      @transformation = Place.new
    end

    def hidden? = false
  end

  class Entities
    include Enumerable
    attr_reader :list, :cleared

    def initialize(model) = (@model, @list, @cleared = model, [], 0)
    def each(&) = @list.each(&)
    def length = @list.size
    def [](k) = @list[k]
    def add_instance(d, _at) = ComponentInstance.new(d, @model.layers[0]).tap { |i| @list << i }

    def clear!
      @cleared += 1
      @list = []
    end
  end

  class Definition < Thing
    attr_accessor :name, :guid
    attr_reader :entities

    def initialize(model, name) = (super(); @model, @name, @entities, @there = model, name, Entities.new(model), true) # rubocop:disable Style/Semicolon
    def valid? = @there
    def gone! = @there = false
    def instances = @model.definitions.flat_map { |d| d.entities.grep(ComponentInstance).select { |i| i.definition == self } }
    def count_instances = instances.size
  end

  class Named < Array
    def initialize(kind) = (super(); @kind = kind) # rubocop:disable Style/Semicolon
    def [](k) = k.is_a?(String) ? find { |x| x[0] == k } : super
    def add(name) = [name].tap { |x| self << x }
  end

  class Definitions < Array
    def initialize(model) = (super(); @model = model) # rubocop:disable Style/Semicolon
    def add(name) = Definition.new(@model, name).tap { |d| self << d }
    def remove(d) = delete(d)&.gone!
  end

  class Model
    attr_reader :definitions, :materials, :layers

    def initialize
      @definitions = Definitions.new(self)
      @materials = Named.new(:material)
      @layers = Named.new(:layer).tap { |l| l.add('Untagged') }
    end
  end
end

Object.const_set(:Sketchup, FakeSketchup) unless defined?(Sketchup)
IDENTITY = FakeSketchup::Place.new unless defined?(IDENTITY)
require_relative '../cricket/su/writer'

class WriterTest < Minitest::Test
  include SolidHelper

  # Faces are all this needs to know about shapes.
  class Plain < Writer
    private

    def fill(ents, geometry) = geometry.each { |g| ents.list << FakeSketchup::Face.new.tap { |f| f.set_attribute('t', 'mesh', g) } }
    def material(name) = name && (@model.materials[name] || @model.materials.add(name))
  end

  def setup
    @model = FakeSketchup::Model.new
    @into = @model.definitions.add('Recipe')
    @w = Plain.new
    @mesh = Hash.new { |h, k| h[k] = Object.new }
  end

  def write(*list) = @w.write(@model, @into, list.map { |name, shape, material, tag| Part.new(name: name, geometry: [@mesh[shape]], material: material, tag: tag) })
  def seen = Writer.pieces(@into).map { |i| [i.name, @mesh.key(i.definition.entities[0].get_attribute('t', 'mesh')), i.material&.first, i.layer.first] }

  # What a new Writer makes in an empty component is the truth.
  def truth(*list)
    m = FakeSketchup::Model.new
    d = m.definitions.add('Recipe')
    Plain.new.write(m, d, list.map { |name, shape, material, tag| Part.new(name: name, geometry: [@mesh[shape]], material: material, tag: tag) })
    Writer.pieces(d).map { |i| [i.name, @mesh.key(i.definition.entities[0].get_attribute('t', 'mesh')), i.material&.first, i.layer.first] }
  end

  A = ['Wall', 1, 'red', nil].freeze
  B = ['Lamp', 2, nil, 'Lamps'].freeze
  C = ['Door', 3, 'blue', nil].freeze

  # Stand in for SketchUp rolling back definition attributes and geometry.
  def snapshot
    @model.definitions.map { |d| [d, d.instance_variable_get(:@a).dup, d.entities.to_a, d.guid] }
  end

  def travel(saved)
    saved.each do |d, attrs, entities, guid|
      d.instance_variable_set(:@a, attrs.dup)
      d.entities.list.replace(entities)
      d.guid = guid
    end
    @w.invalidate
  end

  def update_live(n)
    parts = [A, B, ['Door', n, 'blue', nil]].map do |name, shape, material, tag|
      Part.new(name: name, geometry: [@mesh[shape]], material: material, tag: tag)
    end
    @w.write_live(@model, @into, parts)[:drawing].tap { commit }
  end

  # SketchUp gives every definition that was changed a new GUID when the operation is committed, not before, and reports
  # the commit afterwards.
  def commit
    @told ||= {}
    @model.definitions.each do |d|
      next if @told[d] == d.entities.to_a

      @told[d] = d.entities.to_a
      d.guid = "guid #{@guids = (@guids || 0) + 1}"
    end
    @w.committed
  end

  def test_restore_after_undo_and_redo_keeps_using_only_the_matching_definitions
    update_live(3)
    start = snapshot
    stamp = Writer.stamp(@into)
    update_live(4)
    changed = snapshot
    travel(start)
    travel(changed)
    assert_equal 3, update_live(4)[:reused]
    stamps = [stamp]
    12.times do |i|
      travel(start)
      stats = update_live(5 + i)
      assert stats[:restored]
      assert_equal [1, 2], stats.values_at(:rebuilt, :reused)
      assert_equal truth(A, B, ['Door', 5 + i, 'blue', nil]), seen
      stamps << Writer.stamp(@into)
    end
    assert_equal stamps.uniq, stamps
    assert_equal 4, @w.instance_variable_get(:@history).size
  end

  def test_stale_definition_and_evicted_stamp_both_require_a_full_write
    update_live(3)
    start = snapshot
    travel(start)
    Writer.pieces(@into).first.definition.guid = 'edited'
    assert_equal 3, update_live(3)[:rebuilt]
    old = snapshot
    Writer::HISTORY.times { |i| update_live(i) }
    travel(old)
    assert_equal 3, update_live(3)[:rebuilt]
    assert_equal truth(A, B, C), seen
    @into.set_attribute('cricket', 'write_stamp', 'other-session')
    refute update_live(3)[:restored]
  end

  def test_a_write_that_was_never_committed_is_not_trusted
    parts = [A, B].map { |name, shape, material, tag| Part.new(name: name, geometry: [@mesh[shape]], material: material, tag: tag) }
    @w.write_live(@model, @into, parts)
    @w.invalidate # rolled back, or the commit was not reported
    @w.committed
    refute update_live(3)[:restored]
  end

  # The next commit is somebody else's: a changed part must not be taken for our own.
  def test_a_later_commit_does_not_approve_a_change_by_hand
    update_live(3)
    Writer.pieces(@into).first.definition.guid = 'edited'
    @w.committed
    saved = snapshot
    travel(saved)
    refute update_live(4)[:restored]
  end

  # SketchUp shows nothing at all when only the parts inside were drawn again.
  def test_everything_is_placed_again_after_every_change
    [[A, B, C], [A, ['Lamp', 5, nil, 'Lamps'], ['Door', 4, 'blue', nil]], [A, B], [C, B, A], [A, B, C, ['More', 9, nil, nil]], [A, B, ['Door', 3, 'green', nil]],
     [A, ['Lamp', 2, nil, nil], C], [A, B, ['Gate', 3, 'blue', nil]], []].each do |next_list|
      setup
      write(A, B, C)
      before = @into.entities.to_a
      write(*next_list)
      assert_empty before.select { |x| @into.entities.any? { |y| x.equal?(y) } }, next_list.inspect
      assert_equal truth(*next_list), seen
    end
  end

  def test_something_the_person_changed_is_put_right
    write(A, B, C)
    @into.entities.to_a[0].name = 'Mine'
    write(A, B, C)
    assert_equal truth(A, B, C), seen
  end

  class Nested < Plain
    private

    def fill(ents, geometry)
      geometry.each do |g|
        if g.is_a?(Cricket::Instance)
          ents.add_instance(shape_definition(g), IDENTITY)
        else
          super(ents, [g])
        end
      end
    end
  end

  def test_reusing_child_shape_after_its_parent_changes
    writer = Nested.new
    child = [@mesh[1]]
    parts = lambda do
      parent = [Instance.new(child)]
      [Part.new(name: 'Stand', geometry: [Instance.new(parent)])]
    end
    leaf = -> { @into.entities[0].definition.entities[0].definition.entities[0].definition }
    writer.write(@model, @into, parts.call)
    original = leaf.call
    stats = writer.write(@model, @into, parts.call)
    assert_same original, leaf.call
    assert_equal 2, stats[:copies]
    assert_equal 1, stats[:faces]
    original.entities.clear!
    writer.write(@model, @into, parts.call)
    refute_same original, leaf.call
    assert_equal 1, leaf.call.entities.length
  end

  TestEdge = Struct.new(:faces, :soft, :smooth)
  TestNormal = Struct.new(:degrees) do
    def angle_between(other) = (degrees - other.degrees).abs * Math::PI / 180
  end
  class TestFace
    attr_reader :reads

    def initialize(degrees)
      @normal = TestNormal.new(degrees)
      @reads = 0
    end

    def normal
      @reads += 1
      @normal
    end
  end

  def test_smoothing_reuses_normals_only_within_one_build
    a, b, c, d, x, y = [0, 25, 90, 95, 10, 20].map { |v| TestFace.new(v) }
    edges = [[a, b], [a, c], [c, d], [x, y], [a], [x, y, a]].map { |pair| TestEdge.new(pair, false, false) }
    flags = { a => 180, [d, c] => true }
    @w.send(:soften_edges, edges, flags)
    assert_equal [[true, true], [true, false], [true, true]] + [[false, false]] * 3,
                 edges.map { |e| [e.soft, e.smooth] }
    assert_equal [1, 1, 1, 1, 0, 0], [a, b, c, d, x, y].map(&:reads)
    edge = TestEdge.new([a, b], false, false)
    @w.send(:soften_edges, [edge], { b => 20 })
    refute edge.soft
    assert_equal 2, a.reads
    @w.send(:soften_edges, [edge], { b => 30 })
    assert edge.soft
    assert edge.smooth
  end

  def test_profile_distinguishes_rebuilt_and_reused_parts
    first = write(A, B, A)[:drawing]
    assert_equal [2, 1], first.values_at(:rebuilt, :reused)
    assert_equal [0, 1], first[:slowest].map(&:first).sort
    assert first[:slowest].all? { |row| row.drop(2) == [0.0, 0.0] }
    before = Writer.pieces(@into).map(&:definition)
    repeated = write(A, B, A)[:drawing]
    assert_equal [0, 3], repeated.values_at(:rebuilt, :reused)
    assert_empty repeated[:slowest]
    assert_equal before, Writer.pieces(@into).map(&:definition)
    changed = write(A, C, A)[:drawing]
    assert_equal [1, 2], changed.values_at(:rebuilt, :reused)
    assert_equal [1], changed[:slowest].map(&:first)
    %i[prepared built cleared placed cleanup].each { |phase| assert_operator changed[phase], :>=, 0 }
    assert_equal 8, write(*Array.new(20) { |i| ["Part #{i}", i, nil, nil] })[:drawing][:slowest].size
  end

  def test_many_steps_end_the_same_and_leave_nothing_behind
    r = Random.new(5)
    60.times do
      list = [A, B, C, ['Wall', 1, 'red', nil], ['Box', 6, nil, 'Lamps']].select { r.rand < 0.85 }.map { |n, s, m, t| [n, r.rand < 0.5 ? s : r.rand(10..14), m, t] }
      write(*list)
      assert_equal truth(*list), seen
      used = @into.entities.map(&:definition).flat_map { |d| [d, *d.entities.grep(FakeSketchup::ComponentInstance).map(&:definition)] }.uniq
      assert_empty @model.definitions.to_a - used - [@into]
    end
  end

  # SketchUp can give a new definition a name that is taken, once something has been undone. It would rename it at the next save.
  def test_parts_get_a_name_of_their_own
    @model.definitions.add('Wall')
    theirs = @model.definitions.add('Wall') # not made by Cricket, so not ours to rename
    @model.definitions.add('Wall#1')
    write_live_parts(['Wall', :a], ['Wall', :b], ['Seats', :c, nil, 'Tag'], ['Seats', :d, nil, 'Tag'], ['Roof#3', :e], ['Roof#3', :f])
    names = @model.definitions.map(&:name)
    assert_equal ['Wall'], names.tally.select { |_, n| n > 1 }.keys, 'only the two that were there before'
    assert_equal 'Wall', theirs.name
    assert_equal %w[Roof#1 Roof#3 Seats Seats#1 Wall#2 Wall#3], Writer.pieces(@into).map { |i| i.definition.name }.sort
    assert_equal %w[Roof#3 Roof#3 Seats Seats Wall Wall], Writer.pieces(@into).map(&:name).sort
  end

  def write_live_parts(*list)
    @w.write_live(@model, @into, list.map { |name, shape, material, tag| Part.new(name: name, geometry: [@mesh[shape]], material: material, tag: tag) })
  end
end
