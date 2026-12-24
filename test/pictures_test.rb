# frozen_string_literal: true

require_relative 'solid_helper'

class PicturesTest < Minitest::Test
  include SolidHelper

  FILES = JSON.parse(File.read(File.join(__dir__, 'fixtures', 'pictures.json')))

  # w x h pixels, each from a block that gets x, y and gives a grey level or [r, g, b]
  def draw(w, h) = Cricket::Picture.new(w, h, Array.new(w * h) { |i| c = yield(i % w, i / w); c.is_a?(Array) ? c : [c] * 3 }.flatten.pack('C*'))

  def test_reads_every_kind_of_png
    FILES.each do |kind, f|
      p = Cricket::Picture.load(f['png'])
      assert_equal [40, 30], [p.width, p.height], kind
      f['pixels'].each { |x, y, *c| p.rgb.byteslice(((y * 40) + x) * 3, 3).bytes.zip(c).each { |a, b| assert_in_delta b, a, 1, "#{kind} at #{x}, #{y}" } }
    end
    p = Cricket::Picture.sample
    q = Cricket::Picture.parse(Cricket::Picture.encode(p.width, p.height, p.rgb))
    assert_equal p.rgb, q.rgb
  end

  def test_bad_files_are_refused_with_a_reason
    good = FILES['RGB']['png']
    ['', 'x', 'data:image/jpeg;base64,abcd', 'data:image/png;base64,abcd', good[0, 200], good.sub(/.{60}\z/, ''), "#{good[0, 300]}AAAA#{good[304..]}"].each do |t|
      Cricket::Picture.parse(t)
    rescue Cricket::CricketError => e
      refute_empty e.message
    end
    assert_raises(Cricket::CricketError) { Cricket::Picture.parse('x') }
  end

  def test_light_and_colour_at_points
    p = draw(100, 50) { |x, _| (x * 255 / 99.0).round }
    pts = (0..10).map { |k| Cricket::V3.new(k * 100, 0, (k % 2) * 500) }
    r = node('picture_at', picture: p, points: pts, colours: 0)
    r[:brightness].each_with_index { |b, k| assert_in_delta k / 10.0, b, 0.02 }
    r[:brightness].zip(r[:darkness]).each { |a, b| assert_in_delta 1, a + b, 1e-9 }
    assert_match(/\A#[0-9a-f]{6}\z/, r[:colour][4])
    # Rows stay rows, and the picture lies the right way up.
    q = draw(20, 20) { |_, y| y < 10 ? 255 : 0 }
    grid = Array.new(4) { |j| Array.new(3) { |i| Cricket::V3.new(i * 10, j * 10, 7) } }
    b = node('picture_at', picture: q, points: grid)[:brightness]
    assert_equal [4, 3], [b.size, b[0].size]
    assert_operator b[3][1], :>, 0.99
    assert_operator b[0][1], :<, 0.01
    u = node('picture_at', picture: q, u: [0.5, 0.5], v: [0.1, 0.9])[:brightness]
    assert_equal [0.0, 1.0], u.map { |x| x.round(3) }
    # The whole picture on a wide row leaves the ends empty; filling does not.
    wide = [[0, 0], [400, 0], [200, 50], [200, 0], [0, 100], [400, 100]].map { |x, y| Cricket::V3.new(x, y, 0) }
    assert_equal [false, false, true, true, false, false], node('picture_at', picture: q, points: wide, fit: 'whole')[:inside]
    assert node('picture_at', picture: q, points: wide)[:inside].all?
    assert_equal %w[#000000 #ffffff], node('picture_at', picture: q, points: grid, colours: 2)[:colour].flatten.uniq.sort
    [{ points: [] }, { points: [Cricket::V3::O, Cricket::V3::O] }, { u: [1, 2], v: [1] }].each { |a| assert_raises(Cricket::CricketError) { node('picture_at', picture: q, **a) } }
    assert_raises(Cricket::CricketError) { node('picture_at', picture: 'x', points: pts) }
  end

  def test_few_colours
    p = Cricket::Picture.sample
    pts = Array.new(600) { |k| Cricket::V3.new(k % 30, k / 30, 0) }
    assert_operator node('picture_at', picture: p, points: pts, colours: 9)[:colour].uniq.size, :<=, 9
    assert_operator node('picture_at', picture: p, points: pts, colours: 0)[:colour].uniq.size, :>, 100
  end

  def test_softer_inverted_and_full
    p = draw(60, 40) { |x, _| x < 30 ? 100 : 160 }
    assert_equal [0, 255], p.adjust(full: true).rgb.bytes.minmax
    assert_equal [95, 155], p.adjust(invert: true).rgb.bytes.minmax
    s = p.soften(0.1)
    assert_in_delta 130, s.rgb.getbyte(((20 * 60) + 30) * 3), 4
    assert_in_delta p.grey.sum, s.grey.sum, 20
    assert_equal 80, draw(4, 4) { 80 }.adjust(full: true).rgb.getbyte(0), 'an even picture stays as it is'
  end

  def test_relief_is_solid
    p = draw(60, 30) { |x, y| ((Math.sin(x / 7.0) * Math.cos(y / 5.0) * 120) + 128).round }
    r = node('picture_relief', picture: p, width: 200, height: 12, base: 3, detail: 50)
    assert_solid r[:mesh]
    b = r[:mesh].verts
    assert_equal [0, 200, 0, 100], [b.map(&:x).min, b.map(&:x).max, b.map(&:y).min, b.map(&:y).max].map(&:round)
    assert_operator r[:mesh].volume, :>, 200 * 100 * 3
    flat = node('picture_relief', picture: draw(4, 4) { 255 }, width: 100, height: 10, base: 5, detail: 5)[:mesh]
    assert_in_delta 100 * 100 * 15, flat.volume, 1
    assert_in_delta 100 * 100 * 5, node('picture_relief', picture: draw(4, 4) { 255 }, width: 100, height: 10, base: 5, high: 'dark', detail: 5)[:mesh].volume, 1
  end

  def test_trace_follows_a_ring_with_a_dot_in_it
    # A soft-edged ring with a dot in the middle, so sizes are known exactly.
    p = draw(120, 120) { |x, y| d = Math.hypot(x - 59.5, y - 59.5); s = [48 - d, d - 30].min; s = [s, 12 - d].max; (127.5 - (s * 127.5)).clamp(0, 255).round }
    r = node('trace_picture', picture: p, width: 120, accuracy: 0.05, thickness: 2)
    assert_equal [2, 1, 2], [r[:outlines].size, r[:holes].size, r[:plates].size]
    areas = r[:outlines].map { |c| Cricket::Poly.area_vector(c.points).z }.sort
    assert_in_delta Math::PI * 144, areas[0], 3
    assert_in_delta Math::PI * 2304, areas[1], 12
    assert_in_delta(-Math::PI * 900, Cricket::Poly.area_vector(r[:holes][0].points).z, 8)
    r[:plates].each { |m| assert_solid m }
    assert_in_delta Math::PI * (2304 - 900 + 144) * 2, r[:plates].sum(&:volume), 30
    # Light parts are the other way round, and shapes that touch the border are closed.
    l = node('trace_picture', picture: p, width: 120, parts: 'light', thickness: 2)
    assert_in_delta (120 * 120) - (Math::PI * (2304 - 900 + 144)), l[:plates].sum(&:volume) / 2, 40
    assert_raises(Cricket::CricketError) { node('trace_picture', picture: draw(9, 9) { 255 }) }
    assert_equal 1, node('trace_picture', picture: draw(9, 9) { 0 })[:outlines].size
  end

  def test_noisy_pictures_trace_cleanly
    rng = Random.new(4)
    4.times do
      p = draw(50, 40) { rng.rand(256) }.soften(0.03).adjust(full: true)
      r = node('trace_picture', picture: p, width: 500, smallest: 0.1)
      (r[:outlines] + r[:holes]).each { |c| assert_operator c.points.size, :>=, 3 }
      r[:plates].each { |m| assert_solid m }
    end
  end
end
