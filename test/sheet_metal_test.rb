# frozen_string_literal: true

require_relative 'solid_helper'

class SheetMetalTest < Minitest::Test
  include SolidHelper

  def v(*p) = V3.new(*p)

  # A strip of flat pieces, each turned from the one before. => faces, lengths, angles
  def strip(lengths, turns, width)
    at = v(0, 0, 0)
    way = v(1, 0, 0)
    pts = [at]
    lengths.each_with_index { |l, i| way = way.rotate(V3::Y, -turns[i - 1]) if i.positive?; pts << (at += way * l) }
    Mesh.new(pts + pts.map { |p| p + v(0, width, 0) }, lengths.each_index.map { |i| n = pts.size; [i, i + 1, i + 1 + n, i + n] })
  end

  def tray(l = 300, w = 200, h = 40)
    Mesh.new([v(0, 0), v(l, 0), v(l, w), v(0, w), v(0, 0, h), v(l, 0, h), v(l, w, h), v(0, w, h)], [[0, 1, 2, 3], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]])
  end

  def test_the_flat_length_of_an_angle
    # Inside 100 and 50, radius 3, thickness 2, K 0.44: 97 + 47 + a quarter circle of 3.88.
    s = SheetMetal.new(strip([100, 50], [90], 200), thickness: 2, radius: 3)
    assert_in_delta 97 + 47 + (Math::PI / 2 * 3.88), s.size[1], 1e-6
    # The other way round 100 and 50 are outside sizes.
    s = SheetMetal.new(strip([100, 50], [90], 200).flip, thickness: 2, radius: 3)
    assert_in_delta 95 + 45 + (Math::PI / 2 * 3.88), s.size[1], 1e-6
  end

  def test_random_profiles
    r = Random.new(5)
    30.times do
      n = r.rand(2..6)
      lengths = Array.new(n) { r.rand(60.0..200) }
      turns = Array.new(n - 1) { r.rand(10.0..110) * [1, -1].sample(random: r) }
      t, rad = r.rand(0.5..3), r.rand(0.5..5)
      m = strip(lengths, turns, 150)
      m = m.flip if r.rand < 0.5
      m = m.transform(Xform.rotate(V3::O, V3[1, 2, 3].normalize, r.rand(0..360)))
      s = SheetMetal.new(m, thickness: t, radius: rad, k: 0.5)
      solid, plate = s.solid, s.plate
      assert solid.closed? && plate.closed?
      # With the unstretched layer in the middle no metal is made or lost. Bends are drawn in steps, so a little less.
      assert_in_delta plate.volume, solid.volume.abs, plate.volume * 0.002
      refute s.overlaps?
      assert_equal turns.map { |a| a.abs.round(3) }.sort, s.bends.map { |b| b.angle.round(3) }.sort
    end
  end

  def test_a_tray_both_ways
    [tray, tray.flip].each do |m|
      s = SheetMetal.new(m, thickness: 1.5, radius: 2)
      assert s.solid.closed? && s.plate.closed?
      assert_equal 4, s.bends.size
      assert_equal 1, s.notes.size
      refute s.overlaps?
      # The sides do not run through each other: joined into one they still fill as much.
      assert_in_delta s.solid.volume.abs, SolidCut.join([s.solid.outward, Solids.box(Frame.new, 900, 910, 0, 10, 0, 10).outward]).volume - 1000, 5
    end
    inside = SheetMetal.new(tray, thickness: 1.5, radius: 2)
    outside = SheetMetal.new(tray.flip, thickness: 1.5, radius: 2)
    assert_equal [303, 203], inside.solid.bounds.then { |a, b| [(b - a).x.round, (b - a).y.round] } if inside.bends[0].down == false
    assert_equal [300, 200], outside.solid.bounds.then { |a, b| [(b - a).x.round, (b - a).y.round] }
  end

  def test_faces_with_holes_and_split_faces
    # One plate drawn as two triangles, and a flange with a hole in it.
    m = Mesh.new([v(0, 0), v(200, 0), v(200, 100), v(0, 100), v(200, 0, 60), v(200, 100, 60), v(200, 40, 20), v(200, 60, 20), v(200, 60, 40), v(200, 40, 40)],
                 [[0, 1, 2], [0, 2, 3], [1, 2, 5, 4]], holes: { 2 => [[9, 8, 7, 6]] })
    s = SheetMetal.new(m, thickness: 2, radius: 2)
    assert_equal 1, s.bends.size
    assert_equal 2, s.outline.size
    assert s.solid.closed? && s.plate.closed?
  end

  def test_what_cannot_be_bent_is_said
    { 'More than two faces' => Mesh.new([v(0, 0), v(100, 0), v(100, 50), v(0, 50), v(0, 0, 50), v(100, 0, 50), v(0, -50), v(100, -50)], [[0, 1, 2, 3], [0, 1, 5, 4], [0, 1, 7, 6]]),
      'not all connected' => Mesh.join([tray, tray.transform(Xform.translate(v(900, 0, 0)))]),
      'too small for its bends' => strip([100, 4, 100], [90, 90], 50),
      'folded flat' => strip([100, 90], [179], 50) }.each do |text, m|
      e = assert_raises(CricketError, text) { SheetMetal.new(m, thickness: 2, radius: 5) }
      assert_includes e.message, text
    end
  end

  def test_bend_lines_reach_the_cutting_file_and_the_drawing
    out = node('sheet_metal', faces: [tray], thickness: 1.5, radius: 2)
    flat = out[:flat]
    turned = flat.transform(Xform.rotate(V3::O, V3[1, 2, 3].normalize, 70))
    made = FabricationPack::Made.new(parts: [Part.new(name: 'Tray', geometry: [flat, turned], material: 'Steel')], each: [], options: {})
    pack = FabricationPack.new([made], 'Trays')
    assert_equal [['sheet', 2]], pack.items.map { |i| [i.way, i.count] }
    files = pack.files
    dxf = files.find { |k, _| k.end_with?('.dxf') }.last
    assert_equal 8, dxf.scan(/POLYLINE\r\n  8\r\nBEND_UP/).size
    refute_includes dxf, 'BEND_DOWN'
    table = files.find { |k, _| k.start_with?('Bending/') }.last
    assert_equal 5, table.lines.size
    assert_match(/BEND_UP and BEND_DOWN/, pack.readme(files.keys))
    text = pack.drawing_set.tap { |s| s.views = [] }.pages.flat_map(&:marks).grep(Drawings::Text).map(&:text)
    assert_includes text, '1: up 90°'
    other = node('sheet_metal', faces: [tray.flip], thickness: 1.5, radius: 2, gap: 0.5)[:flat]
    assert_equal %w[BEND_DOWN], other.folds.seen.map { |f| f[2] }.uniq
  end

  def test_same_outline_other_bends_is_another_part
    a = strip([100, 100], [90], 200)
    b = strip([100, 100], [-90], 200)
    flats = [a, b.flip].map { |m| node('sheet_metal', faces: [m], thickness: 2, radius: 2, k: 0.44) }
    assert_equal 1, FabricationPack.new([Part.new(name: 'A', geometry: flats.map { |f| f[:flat] }, material: nil)], 'x').items.size
    c = node('sheet_metal', faces: [strip([100, 100.0], [60], 200)], thickness: 2, radius: 2)[:flat]
    assert_equal 2, FabricationPack.new([Part.new(name: 'A', geometry: [flats[0][:flat], c], material: nil)], 'x').items.size
  end
end
