# frozen_string_literal: true

require_relative 'solid_helper'

class FabricationPackTest < Minitest::Test
  include SolidHelper
  Pack = Cricket::FabricationPack

  def rect(w, h) = Curve.new([[0, 0], [w, 0], [w, h], [0, h]].map { |x, y| V3[x, y, 0] }, closed: true)
  def ring(x, y, r) = Curve.new((0...48).map { |k| a = Math::PI * k / 24; V3[x + (r * Math.cos(a)), y + (r * Math.sin(a)), 0] }, closed: true)
  def board = @board ||= node('slab', curve: rect(400, 200), thickness: 12, holes: [ring(50, 50, 10)])
  def turned(m, k) = m.transform(Xform.translate(V3[k * 500, 90, 7]) * Xform.rotate(V3::O, V3[1, k + 1, 2].normalize, 40 * k))
  def out(name, *geo, material: nil) = Part.new(name: name, geometry: geo, material: material)

  def parts
    [out('Board', turned(board, 0), turned(board, 1), turned(board, 2), material: 'material:Birch ply|#ddbb88|0|0.6'), out('Leg', node('beam', to: [700, 0, 0], width: 40, height: 40), material: '#333333'),
     out('Tube', node('cylinder', radius: 10, height: 900, sides: 24)), out('Knob', node('geodesic_sphere', radius: 20)), out('Line', rect(9, 9))]
  end

  def pack(**o) = Pack.new(parts, 'Table', o)

  def test_every_part_gets_the_right_way
    k = pack
    assert_equal({ 'Board' => 'sheet', 'Leg' => 'saw', 'Tube' => 'saw', 'Knob' => 'print' }, k.items.to_h { |i| [i.name, i.way] })
    assert_equal 3, k.items.find { |i| i.name == 'Board' }.count
    assert_empty k.problems
    assert_equal 'none', Pack.new([out('Ball', node('geodesic_sphere', radius: 900))], 'x').items[0].way, 'too large to print without asking'
  end

  def test_files
    f = pack.files
    assert_equal ['3D print/4 Knob.stl', '3D print/All parts.3mf', 'Cutting/12 mm Birch ply.dxf', 'Parts list.csv', 'Saw list/40 x 40 mm.csv', 'Saw list/Round 20 mm.csv'].sort, f.keys.sort.map { |n| n.sub(/\d+ Knob/, '4 Knob') }
    dxf = f['Cutting/12 mm Birch ply.dxf']
    assert_equal 3, dxf.scan(/^CIRCLE\r?$/).size, 'true circles, one in each board'
    assert_match(/ENGRAVE/, dxf)
    assert_match(/;400;200;12;Birch ply;Cut from sheet/, f['Parts list.csv'])
  end

  def test_a_choice_of_the_user_is_kept_when_it_is_possible
    n = pack.items.find { |i| i.name == 'Leg' }.number
    assert_equal 'print', pack(ways: { n => 'print' }).items.find { |i| i.number == n }.way
    assert_equal 'saw', pack(ways: { n => 'sheet' }).items.find { |i| i.number == n }.way
  end

  def test_a_part_too_large_for_the_sheet_does_not_stop_the_rest
    small = out('Small', node('slab', curve: rect(100, 50), thickness: 12))
    k = Pack.new([out('Large', node('slab', curve: rect(3000, 900), thickness: 12)), small], 'x')
    assert_match(/does not fit/, k.problems.join)
    f = k.files
    assert f.key?('Cutting/12 mm.dxf')
    assert_match(/Large: too large/, k.told.join)
    assert_match(/Large/, k.readme(f.keys))
  end

  def test_stl_and_3mf
    m = board
    stl = Pack.stl(m)
    count = stl[80, 4].unpack1('V')
    assert_equal stl.bytesize, 84 + (50 * count)
    volume = count.times.sum { |k| a, b, c = stl[84 + (50 * k) + 12, 36].unpack('e9').each_slice(3).map { |p| V3[*p] }; a.dot(b.cross(c)) / 6 }
    assert_in_delta m.volume.abs, volume, m.volume.abs * 1e-4
    zip = Pack.three_mf(pack.items)
    assert_equal 'PK', zip[0, 2]
    assert_equal 3, zip.scan("PK\x01\x02".b).size
  end

  def test_clear_messages
    assert_match(/no solid parts/, assert_raises(CricketError) { Pack.new([out('L', rect(5, 5))], 'x') }.message)
    assert_match(/not a number/, assert_raises(CricketError) { pack(width: 'abc') }.message)
    assert_equal 50, pack(width: -4).options['width']
  end

  def test_names_that_a_folder_cannot_have
    assert_equal 'a-b-c', pack.safe('a/b:c')
    k = Pack.new([out('../../x', node('slab', curve: rect(100, 50), thickness: 5), material: 'material:..\\y|#111111|0|0')], 'x')
    k.files.each_key { |n| refute_match(%r{\.\.[/\\]}, n) }
  end

  def test_everything_for_the_window_is_plain
    h = JSON.parse(JSON.generate(pack.to_h))
    assert_equal 6, h['pieces']
    assert(h['items'].all? { |i| i['picture'].start_with?('M') })
  end
end
