# frozen_string_literal: true

require_relative 'solid_helper'
require 'rexml/document'

class WorkshopTest < Minitest::Test
  include SolidHelper

  FILE = File.expand_path('../cricket/examples/39_shelf_with_drawings.json', __dir__)
  def recipe(**values) = Graph.load(JSON.parse(File.read(FILE, encoding: 'UTF-8'))).tap { |g| values.each { |k, v| g[k.to_s].inputs['value'] = v } }
  def solve(graph) = Evaluator.new.run(graph).tap { |r| assert_empty r.errors }
  def out(result, id, port = nil) = [result.values[id]].flatten.first.then { |h| port ? h[port] : h.values.first }
  def size(result, id) = [out(result, id, :length)].flatten[0]

  def rect(w, h) = Curve.new([[0, 0], [w, 0], [w, h], [0, h]].map { |x, y| V3[x, y, 0] }, closed: true)
  def ring(x, y, r) = Curve.new((0...32).map { |k| a = Math::PI * k / 16; V3[x + (r * Math.cos(a)), y + (r * Math.sin(a)), 0] }, closed: true)
  def plate(w, h, *holes) = node('slab', curve: rect(w, h), thickness: 10, holes: holes)

  def test_the_workshop_nodes_wait_while_the_model_changes
    g = Graph.load(JSON.parse(File.read(File.expand_path('../cricket/examples/39_shelf_with_drawings.json', __dir__), encoding: 'UTF-8')))
    ev = Evaluator.new
    quick = ev.run(g, later: true)
    assert quick.ok?, quick.errors.inspect
    assert_empty %w[sides boards bars draw set save] - quick.waiting
    assert_nil quick.values['save']
    assert_equal 3, quick.parts.size
    assert Report.build(g, quick)[:nodes]['save'][:later]
    whole = ev.run(g)
    assert_empty whole.waiting
    assert whole.values['save'][:file]
    assert_equal quick.waiting.size, whole.computed, 'only what was left is worked out'
    # An Output that needs one of them does not wait.
    g.add('id' => 'flat', 'type' => 'output', 'inputs' => { 'geometry' => '@draw.flat' })
    refute_includes Evaluator.new.run(g, later: true).waiting, 'draw'
  end

  # The parts list and what comes after it wait for a person: neither a rebuild nor the pause after it works them out.
  def test_the_parts_list_waits_until_somebody_asks
    g = Graph.load('nodes' => [{ 'id' => 'b', 'type' => 'box' }, { 'id' => 'o', 'type' => 'output', 'inputs' => { 'geometry' => '@b' } },
                               { 'id' => 'm', 'type' => 'how_made', 'inputs' => { 'parts' => '@b' } },
                               { 'id' => 'l', 'type' => 'parts_list', 'inputs' => { 'parts' => '@b' } },
                               { 'id' => 'p', 'type' => 'panel', 'inputs' => { 'value' => '@l.text' } }])
    ev = Evaluator.new
    first = ev.run(g, later: true)
    assert_equal %w[l m p], first.waiting.sort
    assert_equal %w[l p], first.clicks.sort
    pause = ev.run(g, later: :click)
    assert_equal %w[l p], pause.waiting.sort
    assert pause.values['m']
    said = Report.build(g, pause)[:nodes]
    assert_equal ['click', 'click', nil], %w[l p m].map { |id| said[id][:later] }
    whole = ev.run(g)
    assert_empty whole.waiting
    assert whole.values['l'][:text]
    assert_equal 2, whole.computed, 'only the list and its panel are left to do'
    g['b'].inputs['width'] = 900
    assert_nil ev.run(g, later: :click).values['l'], 'after a change there is no old list to read'
    g.add('id' => 'table', 'type' => 'output', 'inputs' => { 'geometry' => '@l.lines' })
    assert_empty Evaluator.new.run(g, later: :click).clicks, 'a list that is drawn in the model does not wait'
  end

  def test_files_of_a_draft_have_full_detail
    g = Graph.load('nodes' => [{ 'id' => 'c', 'type' => 'cylinder', 'inputs' => { 'sides' => 64 } }, { 'id' => 'b', 'type' => 'box' },
                               { 'id' => 'o', 'type' => 'output', 'inputs' => { 'geometry' => '@c', 'name' => 'Round' } },
                               { 'id' => 'p', 'type' => 'output', 'inputs' => { 'geometry' => '@b', 'name' => 'Box' } }])
    ev = Evaluator.new
    sum = ->(r) { r.parts.map { |q| [q.name, q.geometry.sum { |m| m.faces.size }] } }
    all = sum.(ev.run(g))
    g.draft = { 'on' => true, 'skip' => ['p'] }
    light = sum.(ev.run(g))
    assert_equal ['Round'], light.map(&:first)
    assert_operator light[0][1], :<, all[0][1]
    assert_equal all, sum.(ev.run(Draft.full(g)))
    assert Draft.on?(g), 'the model stays a draft'
    assert_equal light, sum.(ev.run(g))
  end

  def test_corners_middles_and_centres
    f = Snapping.find(plate(400, 200, ring(50, 60, 8), ring(300, 60, 8)))
    assert_equal({ 'corner' => 8, 'middle' => 12, 'centre' => 4 }, f.group_by(&:kind).transform_values(&:size))
    assert(f.any? { |q| q.kind == 'centre' && (q.at - V3[50, 60, q.at.z]).length < 1e-6 })
  end

  def test_a_picked_point_is_found_again
    pick = lambda do |mesh, kind, at|
      k = Snapping.features([mesh, nil]).select { |f| f.kind == kind }.min_by { |f| (f.at - at).length }
      Snapping.describe([[mesh, nil]], 0, k)
    end
    small = plate(400, 200, ring(50, 60, 8), ring(350, 60, 8))
    large = plate(900, 500, ring(50, 60, 8), ring(850, 60, 8))
    left = pick.(small, 'centre', V3[50, 60, 0])
    right = pick.(small, 'centre', V3[350, 60, 0])
    assert_equal [50, 60], Snapping.locate(left, [[large, nil]])[0].to_a.first(2).map(&:round)
    assert_equal [850, 60], Snapping.locate(right, [[large, nil]])[0].to_a.first(2).map(&:round), 'it keeps its distance to the right side'
    corner = pick.(small, 'corner', V3[400, 200, 0])
    assert_equal [900, 500], Snapping.locate(corner, [[large, nil]])[0].to_a.first(2).map(&:round)
    assert_equal false, Snapping.locate(left, [[plate(400, 200), nil]])[1], 'the hole is gone'
    assert_equal false, Snapping.locate(left, [])[1]
  end

  def test_sizes_follow_the_sliders
    r = solve(recipe)
    assert_in_delta 1050, size(r, 'd_bar')
    r = solve(recipe(high: 1800, wide: 1200, thick: 12))
    assert_in_delta 1750, size(r, 'd_bar')
    assert_in_delta 1176, size(r, 'd_in')
    refute(r.warnings.key?('d_bar'))
  end

  def test_picking_connects_the_node
    g = recipe
    r = solve(g)
    s = SnapSource.new(g, r, 'd_in')
    find = ->(kind, *at) { s.points.select { |q| q.kind == kind }.min_by { |q| (q.at - V3[*at]).length } }
    s.fill(g, 'd_in', find.('corner', 0, 0, 0), find.('middle', 450, 0, 60))
    r = solve(g)
    assert_in_delta 450, size(r, 'd_in')
    assert_equal %w[left right shelves], g['d_in'].inputs['of']['from'].map { |w| w.split('.')[0] }.sort
  end

  def test_the_sizes_are_in_the_right_views
    r = solve(recipe)
    paper = Paper.new(out(r, 'set', :drawing), r.parts, recipe)
    assert_equal ['Overview', 'Views', 'Parts 1', 'Parts list', 'Tall', 'Sideboard'], paper.names
    marks = paper.pages[1].blocks.to_h { |b| [b.key, b.marks.grep(Drawings::Dim).map { |d| d.text || Drawings.number(Math.hypot(d.a[0] - d.b[0], d.a[1] - d.b[1]) / d.scale) }] }
    assert_equal %w[1100 313.3 900], marks['Views/Front'].sort
    assert_equal %w[1050 300], marks['Views/Left side'].sort
    assert_includes marks['Views/Plan'] + marks['Views/Front'], '864 clear' if marks['Views/Front'].size > 3
    paper.names.each_index { |k| REXML::Document.new(paper.svg(k)) }
    parts = paper.pages[2].blocks[0].marks.grep(Drawings::Dim).map { |d| (Math.hypot(d.a[0] - d.b[0], d.a[1] - d.b[1]) / d.scale).round }
    assert_includes parts, 1050, 'the size on one part is also in the drawing of that part'
  end

  def test_a_dragged_view_moves_and_nothing_else
    set = out(solve(recipe), 'set', :drawing)
    r = solve(recipe)
    was = Paper.new(set, r.parts, recipe).pages[1]
    set.moves = { 'Views/Plan' => [30, -5] }
    now = Paper.new(set, r.parts, recipe).pages[1]
    at = ->(p, k) { p.blocks.find { |b| b.key == k }.marks.grep(Drawings::View)[0].then { |v| [v.x, v.y] } }
    assert_equal at.(was, 'Views/Plan').zip([30, -5]).map(&:sum), at.(now, 'Views/Plan')
    assert_equal at.(was, 'Views/Front'), at.(now, 'Views/Front')
  end

  def test_sizes_do_not_write_over_each_other
    d = ->(a, b) { Dimension.new(a: V3[a, 0, 0], b: V3[b, 0, 0], along: V3::X, away: 0, text: '', view: 'automatic') }
    rows, = Drawings.arrange([d.(0, 100), d.(0, 40), d.(40, 100), d.(20, 60)], :front, V3[50, 0, 50], 100, 100, 1)
    assert_equal 3, rows[:below].size, 'two halves in one row, one across them, one over all'
    assert(rows[:below].all? { |r| r.each_cons(2).all? { |p, q| p[1] <= q[0] + 1e-6 || q[1] <= p[0] + 1e-6 } })
  end

  def test_the_methods
    made = ->(**o) { node('how_made', parts: [plate(400, 200), node('beam', to: [700, 0, 0], width: 40, height: 40)], **o) }
    assert_equal ['cut from sheet', 'saw to length'], made.()[:ways]
    assert_equal ['3D print', '3D print'], made.(way: '3D print')[:ways]
    assert_equal ['cut from sheet', 'made another way'], made.(each: ['cut from sheet', 'made another way'])[:ways]
    assert_match(/2 different parts/, assert_raises(CricketError) { made.(each: ['3D print']) }.message)
    made.(way: 'cut from sheet', width: 300, height: 100)
    assert_match(/does not fit/, @warnings.join)
    made.(way: 'saw to length')
    assert_match(/not a straight bar/, @warnings.join)
  end

  def test_export_says_what_it_saves
    m = [node('how_made', parts: [plate(400, 200)], name: 'Board', material: 'Oak')[:made], node('how_made', parts: [plate(300, 200)], name: 'Lid', width: 1000, height: 500)[:made]]
    pack = node('export', made: m)[:file]
    assert_equal ['Cutting/10 mm.dxf', 'Cutting/10 mm Oak.dxf', 'Parts list.csv'].sort, pack.files.keys.sort
    assert_equal %w[Board Lid], pack.items.map(&:name)
    assert_equal ['Cutting/10 mm Oak.svg', 'Cutting/10 mm.svg'], node('export', made: m, dxf: false, svg: true, csv: false)[:file].files.keys.sort
    assert_match(/Switch on/, assert_raises(CricketError) { node('export', made: m, pdf: false, layout: false, dxf: false, stl: false, mf: false, csv: false, btlx: false) }.message)
    assert_match(/Made takes/, assert_raises(CricketError) { node('export', made: [5]) }.message)
  end

  def test_loose_shapes_can_be_exported_too
    pack = node('export', made: [plate(400, 200)])[:file]
    assert_equal 'sheet', pack.items[0].way
  end

  def test_every_view_that_cannot_show_a_size_is_told
    d = node('dimension', from: [[0, 0, 0]], to: [[0, 0, 50]])
    set = node('drawing_set', dimensions: d[:dimension], front: false, side: false, section: false)
    refute_nil set
    assert_match(/another view/, @warnings.join)
  end

  # A router cuts flat boards; the model shows them with their edges rounded. Both must be the same board.
  def test_the_step_stool_is_cut_flat_and_rounded_afterwards
    file = File.expand_path('../cricket/examples/21_rounded_step_stool.json', __dir__)
    edge = lambda do |mesh, *axes|
      h = Fabrication.hull_2d(mesh.verts.map { |v| axes.map { |a| v.public_send(a).round(3) } }.uniq)
      h.each_with_index.sum { |(x, y), k| u, v = h[(k + 1) % h.size]; (x * v) - (u * y) }.abs / 2
    end
    [{}, { soft: 30, board: 20 }, { soft: 0 }, { width: 300, depth: 450, height: 450, board: 60 }, { width: 1200, depth: 1000, height: 900, steps: 1 }].each do |values|
      g = Graph.load(JSON.parse(File.read(file, encoding: 'UTF-8')))
      values.each { |k, v| g[k.to_s].inputs['value'] = v }
      r = solve(g)
      pack = out(r, 'save', :file)
      assert_empty pack.problems, values
      assert_equal [['router', 2], ['router', 3], ['router', 2]], pack.items.map { |i| [i.way, i.count] }, values
      [%w[side_d flat_side x z], %w[tread_d flat_tread x y]].each do |round, flat, *axes|
        round, flat = [round, flat].map { |id| [out(r, id, :mesh)].flatten.first }
        assert round.closed? && flat.closed?, values
        assert_in_delta edge.(round, *axes), edge.(flat, *axes), edge.(flat, *axes) * 0.007, "the same outline #{values}"
        assert_operator round.volume, :<=, flat.volume * 1.0001, 'rounding only takes away'
      end
      next unless values.empty?

      dxf = pack.files.find { |n, _| n.start_with?('CNC router/') }.last
      assert_equal 20, dxf.scan('CIRCLE').size, 'four screws in every tread and side'
      assert_match(/DRILL_5MM/, dxf)
      assert_match(/edges 10 mm/, pack.files['Parts list.csv'])
    end
  end

  # The window's shortcut: the same choices, as nodes.
  def test_the_window_places_connected_nodes
    %w[32 35 03].each do |nr|
      file = Dir[File.expand_path("../cricket/examples/#{nr}_*.json", __dir__)][0]
      g = Graph.load(JSON.parse(File.read(file, encoding: 'UTF-8')))
      r = Evaluator.new.run(g)
      pack = FabricationPack.new(r.parts, g.name)
      pack.update('width' => 3000, 'files' => %w[cutting saw list pdf])
      before = g.nodes.keys
      id, made = Workshop.place(g, r, pack)
      assert made
      after = solve(Graph.load(g.to_h))
      saved = out(after, id, :file)
      assert_equal pack.items.map { |i| [i.way, i.count, i.size.map { |v| v.round(1) }] }.sort_by(&:to_s), saved.items.map { |i| [i.way, i.count, i.size.map { |v| v.round(1) }] }.sort_by(&:to_s), nr
      assert_equal pack.files.keys.grep(/csv/).size, saved.files.keys.grep(/csv/).size
      refute_nil saved.set
      assert_equal g.nodes.keys - before, g.groups.last['nodes'], 'all in one group'
      assert_equal [id, false], Workshop.place(g, r, pack), 'never twice'
    end
  end
end
