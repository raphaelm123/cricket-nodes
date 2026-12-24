# frozen_string_literal: true

require 'rexml/document'
require_relative 'solid_helper'

# Builds every timber again from nothing but the file, the way the manual of BTLx draws it, and compares it with the real one.
class BtlxTest < Minitest::Test
  include SolidHelper

  def v(*p) = V3.new(*p)
  def line(a, b) = Curve.new([v(*a), v(*b)])
  def rad(d) = d * Math::PI / 180

  # x, y and the way out of the four sides, in the coordinates of the blank.
  def side(k, h, w)
    { 1 => [v(0, 0, 0), v(0, 0, 1)], 2 => [v(0, h, 0), v(0, -1, 0)], 3 => [v(0, h, w), v(0, 0, -1)], 4 => [v(0, 0, w), v(0, 1, 0)] }[k].then { |o, y| Frame.new(o, V3::X, y) }
  end

  # An endless box: from corner o along three ways.
  def block(o, a, b, c)
    p = [o, o + a, o + a + b, o + b]
    Mesh.new(p + p.map { |q| q + c }, [[3, 2, 1, 0], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]).outward
  end

  def rebuild(part)
    l, h, w = %w[Length Height Width].map { |k| part.attributes[k].to_f }
    body = Solids.box(Frame.new, 0, l, 0, h, 0, w).outward
    part.get_elements('Processings/*').each do |s|
      q = ->(k) { s.get_text(k)&.value }
      f = ->(k) { q.(k).to_f }
      r = side(s.attributes['ReferencePlaneID'].to_i, h, w)
      down = r.z * -1
      deep = %w[1 3].include?(s.attributes['ReferencePlaneID']) ? h : w
      p = r.origin + (r.x * f.('StartX')) + (r.y * f.('StartY'))
      sign = q.('Orientation') == 'end' ? -1 : 1
      case s.name
      when 'JackRafterCut', 'Tenon'
        p += down * f.('StartDepth')
        a, i = rad(f.('Angle')), rad(f.('Inclination'))
        # The angle opens from the edge, on the side where the timber stays, to the line of the cut; the inclination from the surface down.
        cut = (r.x * (sign * Math.cos(a))) + (r.y * Math.sin(a))
        stay = (r.x * (sign * Math.sin(a))) - (r.y * Math.cos(a))
        fall = (stay * Math.cos(i)) + (down * Math.sin(i))
        keep = cut.cross(fall).normalize
        keep *= -1 if keep.dot(r.x) * sign < 0
        rest = Fabrication.cut(body, Frame.from_normal(p, keep))[0]
        if s.name == 'Tenon'
          assert_equal 90, f.('Rotation')
          t = block(p - (cut * (f.('Width') / 2)) + (keep * 1), cut * f.('Width'), fall * f.('Length'), keep * (-1 - f.('Height')))
          body = SolidCut.join([rest, SolidCut.overlap(body, [t])])
        else
          body = rest
        end
      when 'Mortise'
        a = rad(f.('Angle'))
        go = (r.x * Math.cos(a)) + (r.y * Math.sin(a))
        wide = r.z.cross(go)
        body = SolidCut.cut(body, [block(p - (wide * (f.('Width') / 2)) + r.z, go * f.('Length'), wide * f.('Width'), down * (f.('Depth') + 1))])
      when 'Drilling'
        a, i = rad(f.('Angle')), rad(f.('Inclination'))
        way = (((r.x * -Math.cos(a)) + (r.y * Math.sin(a))) * Math.cos(i)) + (down * Math.sin(i))
        body = SolidCut.cut(body, [Timber.rod(p - (way * 40), way * ((deep / Math.sin(i)) + 80), f.('Diameter') / 2)])
      when 'Lap'
        a = rad(f.('Angle'))
        edge = (r.x * -Math.cos(a)) + (r.y * Math.sin(a))
        over = (r.x * Math.sin(a)) + (r.y * Math.cos(a))
        o = p - (edge * 900) + (r.z * 1)
        body = SolidCut.cut(body, [block(o, edge * 1800, over * f.('Length'), down * (f.('Depth') + 1))])
      else flunk s.name
      end
    end
    body
  end

  # The real timber in the coordinates of the blank.
  def lying(solid, member)
    lo = solid.verts.map { |p| (p - member.a).dot(member.d) }.min
    f = Frame.new(member.at(lo) - (member.z * (member.h / 2)) + (member.y * (member.w / 2)), member.d, member.z)
    solid.transform(Xform.between(f, Frame.new))
  end

  # Volume, outer sizes and 1500 points: near every corner, where the joints are, and anywhere.
  def same(real, made, what)
    assert_in_delta real.volume, made.volume, real.volume * 1e-5, what
    real.bounds.zip(made.bounds).each { |a, b| assert_operator a.distance(b), :<, 0.01, what }
    one, two = [real, made].map { |m| SolidCut::Skin.new(SolidCut.ready(m, 'It')) }
    r = Random.new(1)
    lo, hi = real.bounds
    wrong = Array.new(1500) do |k|
      p = k.even? ? real.verts.sample(random: r) + v(r.rand(-9.0..9), r.rand(-9.0..9), r.rand(-9.0..9)) : v(r.rand(lo.x..hi.x), r.rand(lo.y..hi.y), r.rand(lo.z..hi.z))
      p if one.inside?(p) != two.inside?(p)
    end.compact
    # A point may lie in the sliver between the flat strips of two round holes.
    assert_operator wrong.size, :<=, 4, "#{what} #{wrong.first(3)}"
  end

  def check(lines, sizes: [[100, 120]], up: V3::Z, **more)
    out = node('timber_joints', lines: lines, width: sizes.map(&:first), height: sizes.map(&:last), up: [up], square: 'square to the shoulder', **more)
    n = lines.size
    members = lines.each_with_index.map { |c, i| Timber::Member.new(i + 1, *c.points, *sizes[i % sizes.size], up) } if sizes.size == 1 || sizes.size == n
    file = Btlx.file('Test <1>', out[:timbers].each_with_index.map { |t, i| [i + 1, "T#{i}", 'Oak & ash', 1, t.making] })
    parts = REXML::Document.new(file).get_elements('//Part')
    assert_equal n, parts.size
    out[:timbers].each_with_index do |t, i|
      assert_empty t.making.odd
      real, made = lying(t, members[i]), rebuild(parts[i])
      same(real, made, "timber #{i + 1}: #{t.making.steps.map(&:first)}")
    end
    out
  end

  def test_a_braced_frame
    out = check([line([0, 0, 0], [0, 0, 2000]), line([-500, 0, 2000], [1500, 0, 2000]), line([0, 0, 1200], [700, 0, 2000]), line([0, 0, 900], [0, 800, 1500])], pegs: 2, peg_size: 10)
    assert_equal ['tenon'], out[:kinds].uniq
  end

  def test_turned_and_reversed_lines
    r = Random.new(4)
    4.times do
      t = Xform.rotate(V3::O, v(r.rand, r.rand, r.rand + 0.2).normalize, r.rand(5..170))
      ls = [[[0, 0, 0], [0, 0, 1500]], [[0, 0, r.rand(500..800)], [r.rand(500..900), 0, 1500 + r.rand(0..200)]]].map { |l| r.rand < 0.5 ? l.reverse : l }.map { |a, b| line(*[a, b].map { |p| t.point(v(*p)).to_a }) }
      check(ls, up: t.vector(V3::Y))
    end
  end

  def test_half_laps_at_an_angle
    [[90, 1], [60, 1], [130, -1]].each do |deg, way|
      x, y = 700 * Math.cos(rad(deg)), 700 * Math.sin(rad(deg))
      out = check([line([-700, 0, 0], [700, 0, 0]), line([-x * way, -y * way, 0], [x * way, y * way, 0])])
      assert_equal ['half lap'], out[:kinds]
    end
  end

  def test_splices_and_plain_ends
    out = check([line([0, 0, 0], [1000, 0, 0]), line([1000, 0, 0], [2200, 0, 0])])
    assert_equal ['splice'], out[:kinds]
    check([line([0, 0, 0], [0, 0, 1500]), line([0, 0, 700], [900, 0, 1300])], depth: 0)
  end

  def test_what_the_format_cannot_say_is_told
    out = node('timber_joints', lines: [line([0, 0, 0], [0, 0, 1500]), line([0, 0, 700], [900, 0, 1300])], width: [80], height: [80])
    assert(out[:timbers].all? { |t| t.making.odd.any? })
    parts = [Part.new(name: 'Beam', geometry: out[:timbers], material: nil)]
    k = FabricationPack.new(parts, 'Frame')
    files = k.files
    refute(files.keys.any? { |f| f.end_with?('.btlx') })
    assert_match(/square to the shoulder/, k.readme(files.keys))
  end

  def test_the_pack_has_the_file
    out = node('timber_joints', lines: [line([0, 0, 0], [0, 0, 1500]), line([0, 0, 700], [900, 0, 1300]), line([3000, 0, 0], [3000, 0, 1500]), line([3000, 0, 700], [3900, 0, 1300])], width: [80], height: [80], square: 'square to the shoulder')
    k = FabricationPack.new([Part.new(name: 'Beam', geometry: out[:timbers], material: nil)], 'Frame', { 'files' => %w[timber step] })
    files = k.files
    assert_equal ['STEP/1 Beam A (2x).step', 'STEP/2 Beam B (2x).step', 'Timber/Frame.btlx'], files.keys.sort
    assert_equal %w[2 2], REXML::Document.new(files['Timber/Frame.btlx']).get_elements('//Part').map { |q| q.attributes['Count'] }
  end
end
