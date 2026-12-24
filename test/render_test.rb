# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'json'
require 'open3'
require_relative '../cricket/engine'
require_relative '../tools/export'
require_relative '../tools/render_recipe'

class RenderTest < Minitest::Test
  include Cricket

  T = Export::Triangulate
  PY = Cricket::RenderRecipe.python

  def area(v, l) = l.each_with_index.sum { |i, k| (v[l[k - 1]].x * v[i].y) - (v[i].x * v[l[k - 1]].y) } / 2

  def box(w, d, h, **o)
    v = [[0, 0, 0], [w, 0, 0], [w, d, 0], [0, d, 0], [0, 0, h], [w, 0, h], [w, d, h], [0, d, h]].map { |a| V3[*a] }
    Mesh.new(v, [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]], **o)
  end

  # Random star outlines with hexagon holes, either way round, in any direction in space.
  def test_triangles_cover_exactly_the_face
    rnd = Random.new(4)
    150.times do |n|
      k = rnd.rand(4..40)
      v = Array.new(k) { |i| a = 2 * Math::PI * i / k; r = 40 + (rnd.rand * 60); V3[r * Math.cos(a), r * Math.sin(a), 0] }
      loop_ = (0...k).to_a
      holes = Array.new(rnd.rand(0..4)) do |h|
        s = v.size
        6.times { |i| a = -i * Math::PI / 3; v << V3[((h - 1.5) * 10) + (3 * Math.cos(a)), 3 * Math.sin(a), 0] }
        (s...(s + 6)).to_a
      end
      [loop_, *holes].each(&:reverse!) if n.odd?
      xf = Xform.rotate(V3::O, V3[1, rnd.rand, rnd.rand], rnd.rand * 360)
      tris = T.face(v.map { |p| xf.point(p) }, loop_, holes)
      want = area(v, loop_) + holes.sum { |h| area(v, h) }
      assert_in_delta want, tris.sum { |t| area(v, t) }, 1e-5, "case #{n}"
      assert_in_delta want.abs, tris.sum { |t| area(v, t).abs }, 1e-5, "case #{n} overlaps"
    end
  end

  def test_many_holes_are_quick
    v = [V3[0, 0, 0], V3[4000, 0, 0], V3[4000, 2000, 0], V3[0, 2000, 0]]
    holes = (0...40).to_a.product((0...20).to_a).map do |i, j|
      s = v.size
      12.times { |k| a = -k * Math::PI / 6; v << V3[50 + (i * 100) + (30 * Math.cos(a)), 50 + (j * 100) + (30 * Math.sin(a)), 0] }
      (s...(s + 12)).to_a
    end
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    tris = T.face(v, [0, 1, 2, 3], holes)
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - t, :<, 3
    assert_equal 2 + (holes.size * 14), tris.size
  end

  def test_measures
    m = Export.measure(box(1000, 2000, 500))
    assert m[:closed]
    assert_in_delta 1e9, m[:volume], 1
    inside_out = box(10, 10, 10)
    assert_operator Export.measure(Mesh.new(inside_out.verts, inside_out.faces.map(&:reverse)))[:volume], :<, 0
    refute Export.measure(Mesh.new(inside_out.verts, inside_out.faces[0..4]))[:closed]
    flipped = Mesh.new(inside_out.verts, [inside_out.faces[0].reverse, *inside_out.faces[1..]])
    assert_match(/wrong way/, Export.measure(flipped)[:reason])
  end

  def test_scene_counts_copies_nesting_and_bounds
    shape = [box(10, 10, 10)]
    nest = [Instance.new(shape), Instance.new(shape, Xform.translate(V3[100, 0, 0]))]
    copies = [0, 1000].map { |y| Instance.new(nest, Xform.translate(V3[0, y, 0])) }
    scene = Export.scene([Part.new(name: 'A', geometry: copies), Part.new(name: 'B', geometry: [V3[0, 0, 300], Curve.new([V3::O, V3[-50, 0, 0]])])])
    a, b = scene.parts
    assert_equal [24, 4, 4], [a[:faces], a[:solids], a[:pieces]]
    assert_equal [1, 1], [b[:points], b[:curves]]
    assert_equal [-50, 0, 0, 110, 1010, 300], scene.bounds
    assert_equal 48, scene.triangles
    assert_match(/copies of 2 shapes, 24 faces, all closed solids/, Export.describe(a))
  end

  def draw(parts, *args)
    Dir.mktmpdir do |d|
      bin = File.join(d, 's.bin')
      png = File.join(d, 'o.png')
      Export.scene(parts).write(bin)
      out, ok = Open3.capture2e(PY, File.join(__dir__, '../tools/render.py'), bin, png, *args)
      assert ok.success?, out
      probe = 'import sys,json;from PIL import Image;im=Image.open(sys.argv[1]).convert("RGB");w,h=im.size;' \
              'print(json.dumps([w,h,[[im.getpixel((int(x*w/20),int(y*h/20))) for x in range(20)] for y in range(20)]]))'
      out, ok = Open3.capture2e(PY, '-c', probe, png)
      assert ok.success?, out
      JSON.parse(out)
    end
  end

  # A square red plate with a square hole, seen from above: red all round, background in the middle.
  def test_hole_is_open_and_colour_is_right
    v = [[0, 0], [100, 0], [100, 100], [0, 100], [30, 30], [30, 70], [70, 70], [70, 30]].map { |x, y| V3[x, y, 0] }
    plate = Mesh.new(v, [[0, 1, 2, 3]], holes: { 0 => [[4, 5, 6, 7]] })
    w, h, px = draw([Part.new(name: 'P', geometry: [plate], material: '#cc2222')], '--view', 'top', '--size', '400x400', '--plain')
    assert_equal [400, 400], [w, h]
    red = ->((r, g, b)) { r > g * 2 && r > b * 2 }
    assert red.(px[10][3]), px[10][3].inspect
    assert red.(px[4][10]), px[4][10].inspect
    refute red.(px[10][10]), px[10][10].inspect
    refute red.(px[0][0])
  end

  def test_nearer_things_hide_further_ones
    near = Instance.new([box(100, 10, 100)], Xform.translate(V3[0, -200, 0]), color: '#2244dd')
    far = Instance.new([box(100, 10, 100)], Xform.identity, color: '#dd2222')
    [[near, far], [far, near]].each do |g|
      r, _, b = draw([Part.new(name: 'P', geometry: g)], '--view', 'front', '--size', '300x300', '--plain')[2][10][10]
      assert_operator b, :>, r
    end
  end

  def test_only_lines_or_points_and_a_sheet
    draw([Part.new(name: 'L', geometry: [Curve.new([V3::O, V3[100, 0, 0]])])], '--size', '300x200')
    draw([Part.new(name: 'D', geometry: [V3::O])], '--size', '300x200')
    assert_equal [600, 400], draw([Part.new(name: 'B', geometry: [box(1, 2, 3)])], '--size', '600x400', '--sheet')[0, 2]
  end

  def test_command_line
    Dir.mktmpdir do |d|
      f = File.join(d, 'r.json')
      File.write(f, JSON.generate(name: 'Pts', nodes: [
                                    { id: 's', type: 'slider', inputs: { value: 4, max: 9 } },
                                    { id: 'p', type: 'drawn_points', inputs: { fallback: [[0, 0, 0], [100, 0, 0], [0, 50, 20]] } },
                                    { id: 'o', type: 'output', inputs: { geometry: '@p', name: 'Dots' } }
                                  ]))
      tool = File.join(__dir__, '../tools/render_recipe.rb')
      out, st = Open3.capture2e(RbConfig.ruby, tool, f, File.join(d, 'o.png'), '--set', 's=7', '--size', '300x200', '--view', '20,40')
      assert st.success?, out
      assert_match(/Pts: ok.*Dots: 3 points, 100 x 50 x 20 mm/m, out)
      assert_path_exists File.join(d, 'o.png')
      out, st = Open3.capture2e(RbConfig.ruby, tool, f, '--set', 'q=1')
      assert_equal 2, st.exitstatus
      assert_match(/There is no node 'q'/, out)
    end
  end
end
