# frozen_string_literal: true

require_relative 'solid_helper'

class RouterTest < Minitest::Test
  include SolidHelper
  Pack = Cricket::FabricationPack

  def box(x0, x1, y0, y1, z0, z1) = Solids.box(Frame.new, x0, x1, y0, y1, z0, z1).outward
  def peg(x, y, r, z) = Solids.prism(Array.new(24) { |i| a = i * Math::PI / 12; V3.new(x + (r * Math.cos(a)), y + (r * Math.sin(a)), z) }, [], V3.new(0, 0, 60)).outward
  def area(s) = s.is_a?(Cutting::Circle) ? s.area : Cutting::Kerf.area(s).abs

  def test_layers_and_depths_give_back_the_part
    r = Random.new(3)
    8.times do
      cut = []
      want = Hash.new(0)
      4.times do |i|
        3.times do |j|
          x, y = (i * 100) + 50, (j * 100) + 50
          depth = r.rand(1..17)
          through = r.rand < 0.4
          if r.rand < 0.5
            rad = r.rand(2..20)
            cut << peg(x, y, rad, through ? -5 : 18 - depth)
            want[rad <= 6 ? "DRILL_#{rad * 2}MM#{"_DEEP_#{depth}MM" unless through}" : through ? 'INSIDE' : "POCKET_#{depth}MM"] += 1
          else
            cut << box(x - r.rand(10..40), x + r.rand(10..40), y - r.rand(10..40), y + r.rand(10..40), through ? -5 : 18 - depth, 30)
            want[through ? 'INSIDE' : "POCKET_#{depth}MM"] += 1
          end
        end
      end
      m = SolidCut.cut(box(0, 400, 0, 300, 0, 18), cut)
      assert_nil Router.trouble(m)
      p = Router.plan(m, bones: false)
      assert_equal want.merge('OUTSIDE' => 1), p.layers.transform_values(&:size)
      # A drilled circle is a true one, the model has 24 sides.
      left = p.layers.sum do |k, l|
        a = l.sum { |s| s.is_a?(Cutting::Circle) ? 12 * s.r * s.r * Math.sin(Math::PI / 12) : area(s) }
        k == 'OUTSIDE' ? a * 18 : -a * (p.deep[k] || 18)
      end
      assert_in_delta m.volume, left, m.volume * 1e-5
    end
  end

  def test_dogbones_reach_the_corner
    square = Cutting.trace([[0, 0], [40, 0], [40, 30], [0, 30]], true)
    s, narrow = Router.dogbones(square, :inside, 3.0)
    assert_equal [4, 0], [s.arcs, narrow]
    s.edges.select { |a, _| a[2] != 0 }.each do |a, b|
      c, rad, = Cutting.arc(a, b)
      assert_in_delta 3, rad, 1e-6
      assert_in_delta 3, [[0, 0], [40, 0], [40, 30], [0, 30]].map { |x, y| Math.hypot(c[0] - x, c[1] - y) }.min, 1e-6
    end
    assert_in_delta 1200, area(square), 1e-6
    assert_operator area(s), :>, 1200
    assert_equal 0, Router.dogbones(square, :outside, 3.0)[0].arcs, 'the outside of a square has no inside corners'
    l = Cutting.trace([[0, 0], [60, 0], [60, 20], [20, 20], [20, 60], [0, 60]].reverse, true)
    assert_equal 1, Router.dogbones(l, :outside, 3.0)[0].arcs
    assert_equal 4, Router.dogbones(Cutting.trace([[0, 0], [5, 0], [5, 5], [0, 5]], true), :inside, 3.0)[1]
  end

  def test_a_step_along_the_edge_runs_past_it
    m = SolidCut.cut(box(0, 300, 0, 200, 0, 18), [box(-9, 20, -9, 209, 12, 30)])
    s = Router.plan(m, bit: 6.0).layers['POCKET_6MM'][0]
    assert_equal [-6, -6, 20, 206], s.box.map { |v| v.round(3) }
    assert_equal 0, s.arcs
  end

  def test_islands_stay_standing
    m = SolidCut.join([SolidCut.cut(box(0, 300, 0, 200, 0, 18), [box(50, 250, 50, 150, 8, 30)]), box(130, 170, 90, 110, 7, 18)])
    assert_equal 2, Router.plan(m).layers['POCKET_10MM'].size
  end

  def test_what_a_router_cannot_make
    assert_match(/sloping/, Router.trouble(node('cone', radius: 50, height: 20)))
    assert_match(/hollow under/, Router.trouble(SolidCut.cut(box(0, 100, 0, 100, 0, 30), [box(-5, 50, -5, 105, 10, 20)])))
  end

  def pack(*meshes, **o) = Pack.new(meshes.map { |m| Part.new(name: 'Door', geometry: [m], material: nil) }, 'Doors', o.transform_keys(&:to_s))

  def test_the_pack_mills_both_sides
    m = SolidCut.cut(box(0, 300, 0, 200, 0, 18), [box(50, 100, 50, 150, 9, 30), peg(200, 100, 17.5, 5), box(200, 260, 20, 60, -9, 4)])
    turned = m.transform(Xform.rotate(V3::O, V3[1, 2, 3].normalize, 50))
    k = pack(turned, m)
    assert_equal ['router', 2], [k.items[0].way, k.items[0].count]
    assert_empty k.problems
    files = k.files
    a, b = ['CNC router/18 mm sheet 1 side A.dxf', 'CNC router/18 mm sheet 1 side B.dxf'].map { |n| files.find { |f, _| f.sub(' sheet 1', '') == n.sub(' sheet 1', '') }&.last }
    assert a && b, files.keys.inspect
    assert_includes a, 'POCKET_9MM'
    assert_includes a, 'POCKET_13MM'
    assert_includes b, 'POCKET_4MM'
    refute_includes b, 'OUTSIDE'
    assert_match(/turn the sheet over/, k.readme(files.keys))
  end

  def test_the_back_lines_up_with_the_front
    # A peg hole right through and a hollow from below around it have the same middle on both sides of the sheet.
    m = SolidCut.cut(box(0, 300, 0, 200, 0, 18), [peg(70, 40, 4, -5), box(200, 260, 100, 160, 9, 30), box(60, 80, 30, 50, -40, 5)])
    k = pack(m, numbers: false)
    front, back = k.sheets[0][1].sort_by(&:first).map(&:last)
    hole = front.layers['DRILL_8MM'][0]
    b = back.layers['POCKET_5MM'][0].box
    assert_in_delta hole.x, (b[0] + b[2]) / 2, 1e-6
    assert_in_delta 1220 - hole.y, (b[1] + b[3]) / 2, 1e-6
  end
end
