# frozen_string_literal: true

require 'csv'
require_relative 'solid_helper'

# Parts list, cut list, bolts and nuts.
class MakingTest < Minitest::Test
  include SolidHelper

  def rng = @rng ||= Random.new(5)

  # Somewhere else and turned any way round, perhaps mirrored.
  def anywhere(mirror: false)
    axis = V3.new(rng.rand - 0.5, rng.rand - 0.5, rng.rand - 0.5)
    move = Xform.translate(V3.new(rng.rand * 5000, rng.rand * 5000, rng.rand * 900)) * Xform.rotate(V3::O, axis, rng.rand * 360)
    mirror ? move * Xform.scale(V3::O, -1, 1, 1) : move
  end

  def board = Solids.box(Frame.new, 0, 300, 0, 200, 0, 18)
  def bracket = Solids.prism([[0, 0], [200, 0], [200, 50], [60, 50], [60, 300], [0, 300]].map { |x, y| V3.new(x, y, 0) }, [], V3.new(0, 0, 20))
  # Not the same as its own mirror image.
  def wedge = Solids.hull([[0, 0, 0], [300, 0, 0], [0, 200, 0], [0, 0, 90], [120, 40, 60]].map { |a| V3.new(*a) })

  def test_equal_parts_are_found_however_they_lie
    shapes = [board, bracket, wedge]
    parts = shapes + Array.new(24) do |k|
      m = shapes[k % 3]
      x = anywhere(mirror: k.odd?)
      k % 4 < 2 ? m.transform(x) : Instance.new([m], x)
    end
    o = node('parts_list', parts: parts)
    assert_equal [9, 9, 9], o[:counts]
    assert_equal(Array.new(27) { |k| (k % 3 + 1).to_s }, o[:numbers])
    [[300, 200, 18], [300, 200, 20], [300, 200, 90]].each_with_index { |size, k| size.zip(o[:sizes][k].to_a).each { |a, b| assert_in_delta a, b, 1e-6 } }
    rows = o[:table]
    mirrored = rows[0].index('Mirrored')
    assert_equal %w[0 0 4 4], rows[1..].map { |r| r[mirrored] }

    own = node('parts_list', parts: parts, mirrored: 'own number')
    assert_equal [9, 9, 5, 4], own[:counts]
    refute_includes own[:table][0], 'Mirrored'
  end

  def test_nearly_equal_parts_are_not_mixed_up
    slot = ->(x) { Solids.plate(rect(300, 200).points, [rect(20, 20).transform(Xform.translate(V3.new(x, 50, 0))).points], 18)[0] }
    o = node('parts_list', parts: [slot.(50), slot.(51), slot.(230), slot.(50.02), Solids.box(Frame.new, 0, 300, 0, 200, 0, 18.5), board])
    assert_equal %w[1 2 1 1 3 4], o[:numbers], 'the third is the first, turned over'
    assert_equal 5, node('parts_list', parts: [slot.(50), slot.(51), slot.(230), board, bracket], tolerance: 0.001)[:numbers].uniq.size + 1
    assert_equal 1, node('parts_list', parts: [slot.(50), slot.(51)], tolerance: 2)[:counts].size
  end

  def test_copies_in_copies_and_stretched_copies
    pair = [board, Instance.new([wedge], anywhere)]
    row = Array.new(3) { Instance.new(pair, anywhere) }
    o = node('parts_list', parts: [Instance.new(row, anywhere(mirror: true)), Instance.new([board], Xform.scale(V3::O, 2, 1, 1)), Solids.box(Frame.new, 0, 18, 0, 600, 0, 200)])
    assert_equal [3, 3, 2], o[:counts]
    assert_equal V3.new(600, 200, 18), o[:sizes][2]
    assert_in_delta (3 * board.volume) + (3 * wedge.volume) + (2 * 600 * 200 * 18), node('parts_list', parts: row + [node('box', width: 600, depth: 200, height: 18)] * 2, density: 1e9)[:weight], 1
  end

  def test_labels_lie_on_the_parts
    parts = Array.new(12) { |k| [board, wedge][k % 2].transform(anywhere(mirror: k % 3 == 1)) }
    o = node('parts_list', parts: parts)
    parts.zip(o[:label_planes]).each_with_index do |(m, f), k|
      assert_operator f.z.z, :>, -1e-6
      heights = m.verts.map { |p| (p - f.origin).dot(f.z) }
      assert_in_delta 0, heights.max, 1e-3, "part #{k}"
      assert_in_delta [18, 90][k % 2], heights.max - heights.min, 1e-3
      along = m.verts.map { |p| (p - f.origin).dot(f.x) }.minmax
      assert_in_delta 300, along[1] - along[0], 1e-3
      assert_in_delta 0, along.sum, 1e-3
    end
  end

  def test_amounts
    o = node('parts_list', parts: [board, board, bracket], names: ['Board', 'Board', 'Angle "L", left'], materials: ['Oak'], density: [700], price: [10, 10, 4], price_per: 'm2',
                           separator: ';', title: '')
    assert_in_delta ((2 * 300 * 200 * 18) + (((200 * 50) + (60 * 250)) * 20)) * 700e-9, o[:weight], 1e-9
    assert_in_delta 2 * 0.06 * 10 + (0.06 * 4), o[:cost], 1e-9
    rows = CSV.parse(o[:csv], col_sep: ';')
    assert_equal ['No', 'Name', 'Material', 'Count', 'Length mm', 'Width mm', 'Thickness mm', 'Area m2', 'Volume m3', 'Weight kg', 'Cost'], rows[0]
    assert_equal ['2', 'Angle "L", left', 'Oak', '1', '300.0', '200.0', '20.0'], rows[2].first(7)
    assert_equal rows, o[:table][0..-2]
    assert_equal ['Total', '', '', '3'], o[:table][-1].first(4)
    assert_equal rows, CSV.parse(node('parts_list', parts: [board, board, bracket], names: ['Board', 'Board', 'Angle "L", left'], materials: ['Oak'], density: [700], price: [10, 10, 4],
                                                    price_per: 'm2')[:csv])
    lines = o[:text].split("\n")
    assert_equal 1, [lines[0], *lines[2..3], lines[5]].map(&:size).uniq.size, 'columns under each other'
    by_part = node('parts_list', parts: [board, board, bracket, board], names: ['Board', 'Angle'], density: [700, 500])
    assert_equal [%w[Board 3], %w[Angle 1]], by_part[:table][1..2].map { |r| r.values_at(1, 2) }
    e = assert_raises(CricketError) { node('parts_list', parts: [board, board, bracket], names: %w[a b c d]) }
    assert_match(/4 values.*3 shapes.*2 different parts/, e.message)
  end

  def test_bars
    square = rect(40, 40)
    hollow = rect(30, 30).transform(Xform.translate(V3.new(5, 5, 0)))
    bars = [line([0, 0, 0], [0, 0, 900]), line([10, 0, 0], [910, 0, 0]), line([0, 0, 0], [300, 400, 0])]
    o = node('parts_list', parts: bars, profile: [hollow, square], density: [1000], price: [2], price_per: 'm')
    assert_equal [2, 1], o[:counts]
    assert_equal [V3.new(900, 40, 40), V3.new(500, 40, 40)], o[:sizes]
    assert_in_delta 2300 * ((40 * 40) - (30 * 30)) * 1e-6, o[:weight], 1e-9
    assert_in_delta 4.6, o[:cost], 1e-9
    node('parts_list', parts: bars)
    assert_match(/profile/, @warnings.join)
  end

  def test_round_things
    o = node('parts_list', parts: [node('cylinder', radius: 50, height: 400), node('sphere', radius: 80), node('torus', radius: 100)].map { |m| m.transform(anywhere) })
    [[400, 100, 100], [160, 160, 160]].each_with_index { |size, k| size.zip(o[:sizes][k].to_a).each { |a, b| assert_in_delta a, b, 0.01 } }
  end

  def test_drawn_table
    o = node('parts_list', parts: [board, bracket], plane: Frame.new(V3.new(1000, 500, 7)), text_height: 30)
    a, b = Mesh.bounds_of(o[:rules].flat_map(&:points))
    assert_equal V3.new(1000, 500, 7), V3.new(a.x, b.y, a.z)
    c, d = Mesh.bounds_of(o[:lines].flat_map(&:points))
    assert a.x < c.x && a.y < c.y && b.x > d.x && b.y > d.y, 'the letters stay inside the frame'
  end

  def test_many_copies_are_quick
    shapes = Array.new(20) { |k| Solids.hull(Array.new(20) { V3.new(rng.rand - 0.5, rng.rand - 0.5, rng.rand - 0.5).normalize * (100 + k) }) }
    lists = shapes.map { |m| [m] }
    copies = Array.new(2000) { |i| Instance.new(lists[i % 20], anywhere(mirror: (i % 7).zero?)) }
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    parts = PartsList.group(PartsList.pieces(copies), Array.new(2000))
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - start, :<, 3
    assert_equal [100] * 20, parts.map(&:count)
  end

  def test_parts_list_refuses_politely
    [[], [nil], [V3.new(1, 2, 3)]].each { |v| assert_raises(CricketError) { node('parts_list', parts: v) } }
    assert_raises(CricketError) { node('parts_list', parts: [board], density: [-1]) }
    node('parts_list', parts: [Mesh.new([V3::O, V3::X, V3::Y], [[0, 1, 2]])])
    assert_match(/not closed/, @warnings.join)
  end

  # The least number of bars, by trying every subset.
  def least_bars(sizes, room)
    best = [[1, room]]
    (1...(1 << sizes.size)).each do |set|
      best[set] = sizes.each_index.reject { |i| set[i].zero? }.map do |i|
        bars, free = best[set ^ (1 << i)]
        free >= sizes[i] ? [bars, free - sizes[i]] : [bars + 1, room - sizes[i]]
      end.min_by { |bars, free| [bars, -free] }
    end
    best[-1][0]
  end

  def test_cut_list_is_the_best
    60.times do
      lengths = Array.new(3 + rng.rand(8)) { rng.rand(120..700) }
      plan = CutList.run(lengths, 1000, 3)
      assert_equal least_bars(lengths.map { |l| l + 3 }, 1003), plan.bars.size, lengths.inspect
      assert_equal lengths.each_index.to_a, plan.bars.flat_map(&:items).sort
      plan.bars.each do |b|
        used = b.items.sum { |i| lengths[i] } + (3 * (b.items.size - 1))
        assert_operator used, :<=, 1000
        assert_in_delta [1000 - used - 3, 0].max, b.rest, 1e-6
      end
    end
  end

  def test_cut_list
    o = node('cut_list', lengths: [2000, 1000], counts: [3, 1], names: %w[A B], stock: 6000, saw: 0)
    assert_equal 2, o[:bars_needed]
    assert_equal 6, node('cut_list', lengths: [2000], counts: [12], saw: 3)[:bars_needed], 'the saw leaves room for two'
    assert_in_delta 100 * (1 - (7000 / 12_000.0)), o[:waste], 1e-9
    assert_equal [[2000, 2000, 2000], [1000]], o[:patterns]
    assert_equal ['1 x  3 x A: 2000   (0 left)', '1 x  1 x B: 1000   (5000 left)'], o[:text].split("\n").last(2)
    assert_equal [%w[Bars Pieces\ mm Names Left\ mm], ['1', '2000 + 2000 + 2000', 'A + A + A', '0'], %w[1 1000 B 5000]], CSV.parse(o[:csv])
    assert_equal [4, 1], [o[:pieces].size, o[:offcuts].size]
    assert_in_delta 7000 * 150, o[:pieces].sum { |c| c.area.abs }, 1e-3
    assert_raises(CricketError) { node('cut_list', lengths: [7000]) }
    assert_raises(CricketError) { node('cut_list', lengths: [10], counts: [0]) }
    assert_raises(CricketError) { node('cut_list', lengths: [0]) }
  end

  # ---- bolts and nuts ----

  def across(mesh) = mesh.bounds.then { |a, b| [b.x - a.x, b.y - a.y, b.z - a.z] }

  def test_every_bolt_is_a_solid
    Fasteners::SIZES.each do |name, size|
      Fasteners::HEADS.each_key do |head|
        next if (head == 'countersunk' && size.sunk.nil?) || (head == 'button' && size.button.nil?)

        [false, *(true if %w[M3 M8 M36].include?(name))].each do |thread|
          o = node('fastener', size: name, head: head, grip: 2 * size.d, real_thread: thread)
          o[:all].each { |c| assert_solid c.shape[0], "#{c.name} #{thread}" }
          assert_empty @warnings
          bolt = o[:bolts][0].shape[0]
          assert_in_delta(-o[:bolt_length], bolt.bounds[0].z, 1e-9)
          assert_in_delta size.nut, across(o[:nuts][0].shape[0])[2], 1e-9
        end
      end
    end
  end

  def test_coarse_and_fine_shafts
    [6, 7, 12, 60].each do |n|
      Fasteners::HEADS.each_key { |h| [false, true].each { |t| node('fastener', size: 'M6', head: h, detail: n, real_thread: t)[:all].each { |c| assert_solid c.shape[0], "#{h} #{n}" } } }
    end
  end

  def test_sizes_of_an_m8
    o = node('fastener', size: 'M8', grip: 20)
    # Washer 1.6, plates 20, washer 1.6, nut 6.8 and a turn of thread: 31.25, so 35.
    assert_equal [35, 'Hex bolt M8 x 35'], [o[:bolt_length], o[:name]]
    assert_equal [1.6, -20 - 1.6], [o[:bolts][0].xform.o.z, o[:nuts][0].xform.o.z]
    assert_equal [0, -21.6], o[:washers].map { |w| w.xform.o.z }
    wide, flat, = across(o[:nuts][0].shape[0])
    assert_in_delta 13, flat, 1e-6
    assert_in_delta 13 / Math.cos(Math::PI / 6), wide, 1e-6
    washer = o[:washers][0].shape[0]
    assert_in_delta (24 / 2) * Math.sin(2 * Math::PI / 24) * (64 - (4.2**2)) * 1.6, washer.volume, 1e-6
    [['socket', 13, 8], ['button', 14, 4.4]].each do |head, wide, high|
      a, b = node('fastener', head: head)[:bolts][0].shape[0].bounds
      assert_in_delta wide, b.x - a.x, 1e-6
      assert_in_delta high, b.z, 1e-6
    end
    assert_equal 0, node('fastener', head: 'countersunk')[:bolts][0].shape[0].bounds[1].z
  end

  # Bolt and nut with real threads: at every angle and height there is a little air between them.
  def test_threads_fit_together
    [20, 23.7].each do |grip|
      o = node('fastener', real_thread: true, grip: grip, head: 'none')
      side = lambda do |copy, k|
        copy.shape[0].transform(copy.xform).verts.select { |v| Math.hypot(v.x, v.y) < 4.3 && ((Math.atan2(v.y, v.x) * 12 / Math::PI) - k).round(6).zero? }
            .map { |v| [v.z, Math.hypot(v.x, v.y)] }.sort
      end
      radius = lambda do |line, z|
        i = line.index { |h, _| h > z }
        (a, r), (b, s) = line[i - 1], line[i]
        r + ((s - r) * (z - a) / (b - a))
      end
      o[:nuts].product((-11..12).step(4).to_a).each do |nut, k|
        rod = side.(o[:bolts][0], k)
        inside = side.(nut, k)
        low, high = inside.map(&:first).minmax
        play = Array.new(100) { |i| z = low + ((high - low) * (i + 0.5) / 100); radius.(inside, z) - radius.(rod, z) }
        assert_in_delta 0.04 * 1.25, play.min, 1e-6
      end
    end
  end

  def test_thread_climbs_one_pitch_each_turn
    bolt = node('fastener', real_thread: true, head: 'none', nut: false, length: 60)[:bolts][0].shape[0]
    crests = bolt.verts.select { |v| v.y.abs < 1e-9 && v.x > 3.9999 }.map(&:z).sort.each_slice(2).map { |a, b| (a + b) / 2 }
    assert_operator crests.size, :>, 40
    crests.each_cons(2) { |a, b| assert_in_delta 1.25, b - a, 1e-9 }
    cylinder = Math::PI * 16 * 60
    assert_operator bolt.volume, :<, cylinder
    assert_operator bolt.volume, :>, cylinder * 0.7
  end

  def test_light_copies_on_planes
    spots = Array.new(200) { |k| Frame.new(V3.new(k * 50, 0, 0), V3::Y, V3::Z) }
    o = node('fastener', planes: spots)
    assert_equal [200, 200, 400, 800], %i[bolts nuts washers all].map { |k| o[k].size }
    %i[bolts nuts washers].each { |k| assert_equal 1, o[k].map { |c| c.shape.object_id }.uniq.size }
    assert_in_delta 150 - 21.6, o[:nuts][3].xform.o.x, 1e-9
    list = node('parts_list', parts: o[:all])
    assert_equal [['Hex bolt M8 x 35', 'Nut M8', 'Washer M8'], [200, 200, 400]], [list[:part_names], list[:counts]]
  end

  def test_holes_go_into_plates_and_cutting_files
    spots = [[100, 100, 5], [300, 100, 5]]
    %w[fine medium coarse].zip([10.5, 11, 12]).each do |fit, wide|
      holes = node('fastener', planes: spots, size: 'M10', fit: fit)[:holes]
      plate = node('perforate', boundary: rect(400, 200, 5), holes: holes, thickness: 10)
      assert_equal 2, plate[:kept]
      assert_solid plate[:mesh]
      assert_in_delta (400 * 200 * 10) - (2 * 10 * 24 * Math.sin(Math::PI / 24) * (wide**2) / 4), plate[:mesh].volume, 1e-3
      [[plate[:mesh]], holes].each do |cut|
        sheet = node('cut_file', cut: cut)
        assert_equal 2, sheet[:circles]
        found = sheet[:file].layers['CUT'].grep(Cutting::Circle)
        found.each { |c| assert_in_delta wide / 2.0, c.r, 1e-6 }
      end
    end
  end

  def test_fastener_refuses_politely
    assert_raises(CricketError) { node('fastener', size: 'M24', head: 'countersunk') }
    assert_raises(CricketError) { node('fastener', size: 'M9') }
    assert_raises(CricketError) { node('fastener', size: 'M3', head: 'none', length: 2000, real_thread: true) }
    node('fastener', length: 20)
    assert_match(/10 mm too short/, @warnings.join)
  end
end
