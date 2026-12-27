# frozen_string_literal: true

require_relative 'solid_helper'

# The compiled steps give exactly what the Ruby code gives, and Cricket works without them.
class CompiledTest < Minitest::Test
  include SolidHelper

  SEED = (ENV['SEED_SHAPES'] || 7).to_i
  MANY = (ENV['SHAPES'] || 40).to_i

  def teardown = Compiled.use(true)
  def bits(m) = m && [m.verts.flat_map(&:to_a).pack('d*'), m.faces, m.holes]

  def both
    [true, false].map do |yes|
      Compiled.use(yes)
      begin
        yield
      rescue CricketError => e
        e.message
      end
    end
  ensure
    Compiled.use(true)
  end

  def shape(r)
    f = Frame.new(V3[r.rand(-500.0..500), r.rand(-500.0..500), r.rand(-90.0..90)], *(r.rand < 0.4 ? [V3::X, V3::Y] : [V3[r.rand, r.rand - 0.5, r.rand - 0.5], V3[r.rand - 0.5, r.rand, r.rand]]))
    ring = lambda do |n, a, b, z|
      Array.new(n) { |i| t = 2 * Math::PI * i / n; f.point(a * Math.cos(t), b * Math.sin(t), z) }
    end
    case r.rand(4)
    when 0 then [Solids.prism([[0, 0], [300, 0], [300, 200], [0, 200]].map { |x, y| f.point(x - 150, y - 100) }, [], f.z * r.rand(2.0..60)), f]
    when 1 then [Solids.prism([[0, 0], [300, 0], [300, 20], [20, 20], [20, 200], [0, 200]].map { |x, y| f.point(x - 100, y - 50) }, [], f.z * 80), f]
    when 2 then [Solids.prism(ring.(r.rand(5..40), 150, 110, 0), [ring.(12, 30, 30, 0).reverse], f.z * 25), f]
    else [Solids.skin([ring.(24, 150, 150, 0), ring.(24, 120, 90, 60), ring.(24, 140, 60, 110)]), f]
    end.then { |m, g| [m.outward, g] }
  end

  def test_the_same_to_the_last_bit
    skip Compiled.reason unless Compiled.on?

    r = Random.new(SEED)
    done = 0
    MANY.times do |k|
      m, f = shape(r)
      planes = Array.new(r.rand(1..5)) do
        o = f.point(r.rand(-150.0..150), r.rand(-100.0..100), r.rand < 0.5 ? r.rand(0.0..80) : [0, 20, 25, 60, 80, 110].sample(random: r))
        n = r.rand < 0.6 ? f.z : V3[r.rand - 0.5, r.rand - 0.5, r.rand - 0.5]
        Frame.from_normal(o, n)
      end
      o = { diameter: r.rand(3.0..60), depth: r.rand < 0.4 ? r.rand(1.0..60) : 0.0, both: r.rand < 0.5, sink: r.rand < 0.4 ? 70.0 : 0.0, shape: %w[cone flat].sample(random: r), sink_depth: 5.0, sides: [6, 14, 32].sample(random: r) }
      fast, slow = both { SolidNodes.drill(m, planes, o) }
      if slow.is_a?(Mesh) && fast.is_a?(Mesh)
        assert_equal bits(slow), bits(fast), "shape #{k} of seed #{SEED}"
        done += 1
      else
        assert_equal slow, fast, "shape #{k} of seed #{SEED}"
      end
    end
    assert_operator done, :>, MANY / 2
  end

  def test_joining_is_the_same_to_the_last_bit
    skip Compiled.reason unless Compiled.on?

    r = Random.new(SEED)
    solid = 0
    MANY.times do |k|
      a = shape(r)[0]
      b = shape(r)[0]
      b = b.transform(Xform.translate(a.center - b.center + V3[r.rand(-90.0..90), r.rand(-90.0..90), [0, 25, 40].sample(random: r)]))
      way = %i[cut join overlap].sample(random: r)
      fast, slow = both { SolidCut.combine(a, b, way) }
      solid += 1 if slow.is_a?(Mesh)
      assert [slow, fast].map { |m| m.is_a?(Mesh) ? bits(m) : m }.uniq.size == 1, "#{way} #{k} of seed #{SEED}"
    end
    assert_operator solid, :>, MANY / 2
  end

  # When the compiled result has a gap, something else may still do better.
  def test_joining_asks_another_when_there_is_a_gap
    a = Solids.prism([V3[0, 0, 0], V3[100, 0, 0], V3[100, 50, 0], V3[0, 50, 0]], [], V3[0, 0, 10]).outward
    b = a.transform(Xform.translate(V3[50, 20, 5]))
    open = Mesh.new(a.verts, a.faces.drop(1))
    SolidCut.native = Object.new.tap { |o| o.define_singleton_method(:combine) { |*_| :other } }
    assert_kind_of Mesh, SolidCut.one(a, b, :join) if Compiled.on?
    SolidCut.singleton_class.send(:alias_method, :real_combine, :combine)
    SolidCut.define_singleton_method(:combine) { |*_| open }
    assert_equal :other, SolidCut.one(a, b, :join)
  ensure
    SolidCut.native = nil
    SolidCut.singleton_class.send(:alias_method, :combine, :real_combine)
  end

  def test_comparing_parts_is_the_same
    skip Compiled.reason unless Compiled.on?

    r = Random.new(SEED)
    same = 0
    MANY.times do |k|
      a = shape(r)[0]
      f = Frame.new(V3[r.rand * 90, 3, 4], V3[r.rand - 0.5, r.rand, r.rand], V3[r.rand, r.rand - 0.5, r.rand])
      x = f.to_xform
      x *= Xform.scale(V3::O, 1, 1, -1) if r.rand < 0.4
      x *= Xform.scale(V3::O, 1.02) if r.rand < 0.2
      b = a.transform(x)
      fast, slow = both do
        p, q = [a, b].map { |m| PartsList::Kind.new(m, nil, nil, 0.1) }
        [p.onto(q)&.then { |m| [m.x, m.y, m.z, m.o].map(&:to_a) }, p.chiral?, p.round?, *[p, q].flat_map { |i| [i.size, i.frame.origin.to_a, i.frame.x.to_a, i.frame.z.to_a] }]
      end
      assert_equal slow, fast, "part #{k} of seed #{SEED}"
      same += 1 if slow[0]
    end
    assert_operator same, :>, MANY / 2
  end

  # The list, the drawings and How it's made ask the same of the same shapes, and nobody may find what another left behind.
  def test_what_is_remembered_about_a_part_is_not_changed
    m = Solids.prism([V3[0, 0, 0], V3[100, 0, 0], V3[100, 50, 0], V3[0, 50, 0]], [], V3[0, 0, 10]).outward
    list = -> { PartsList.group(PartsList.pieces([m]), [PartsList::Label.new('A')])[0] }
    one, two = list.(), list.()
    assert_same one.kind, two.kind
    size = Dimensions::Size.new(a: V3[0, 0, 10], b: V3[100, 0, 10]) if defined?(Dimensions::Size)
    first = Drawings.part_of(one, 1)
    first.sides[:front].sizes << (size || :mine)
    assert_empty Drawings.part_of(two, 2).sides[:front].sizes
  end

  def test_nonsense_is_refused
    skip Compiled.reason unless Compiled.on?

    r = Random.new(3)
    assert_nil Compiled.call(:carve, [], [])
    Compiled::STEPS.each { |step| assert_nil Compiled.call(step, [], []) }
    (300 * Compiled::STEPS.size).times do |k|
      d = Array.new(r.rand(0..60)) { [r.rand(-9.0..9), Float::NAN, Float::INFINITY, 1e300].sample(random: r) }
      i = Array.new(r.rand(0..80)) { r.rand < 0.8 ? r.rand(0..4) : r.rand(-(2**31)...(2**31)) }
      got = Compiled.call(Compiled::STEPS[k % Compiled::STEPS.size], d, i)
      assert(got.nil? || got.size == 2)
    end
  end

  def test_without_the_file_ruby_does_it
    c = Compiled.singleton_class
    was = %i[@lib @tried @reason].to_h { |v| [v, Compiled.instance_variable_get(v)] }
    c.send(:alias_method, :real_file, :file)
    [->(*) { File.join(__dir__, 'no_such.dll') }, ->(*) { __FILE__ }, ->(*) {}].each do |f|
      %i[@lib @tried @reason].each { |v| Compiled.instance_variable_set(v, nil) }
      c.send(:define_method, :file, &f)
      refute Compiled.on?
      assert Compiled.reason
      m = SolidNodes.drill(Solids.prism([V3[0, 0, 0], V3[100, 0, 0], V3[100, 50, 0], V3[0, 50, 0]], [], V3[0, 0, 10]).outward, [Frame.from_normal(V3[30, 20, 10], V3::Z)],
                           { diameter: 8.0, depth: 0.0, both: false, sink: 0.0, shape: 'cone', sink_depth: 5.0, sides: 32 })
      assert m.closed?
      assert_in_delta 50_000 - (16 * 16 * Math.sin(Math::PI / 16) * 10), m.volume, 1
    end
  ensure
    c.send(:alias_method, :file, :real_file)
    c.send(:remove_method, :real_file)
    was.each { |k, v| Compiled.instance_variable_set(k, v) }
  end
end
