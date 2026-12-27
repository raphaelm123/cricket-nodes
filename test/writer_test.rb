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
    attr_accessor :name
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
end
