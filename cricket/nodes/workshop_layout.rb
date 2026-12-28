# frozen_string_literal: true

module Cricket
  module Modules
    module_function

    # Unbounded integer packing. Divide by the common step before building the table.
    def fit(length, sizes, gap)
      raise CricketError, 'Give positive module widths' if sizes.empty? || sizes.any? { |s| s <= 0 }
      steps = sizes.map { |s| s + gap }
      unit = steps.reduce { |a, b| a.gcd(b) }
      limit = (length + gap) / unit
      raise CricketError, 'Too many combinations. Use a larger common step' if limit > 100_000 || (limit + 1) * sizes.size > 4_000_000
      steps.map! { |s| s / unit }
      cost = Array.new(limit + 1, limit + 1)
      last = Array.new(limit + 1)
      cost[0] = 0
      steps.each_with_index do |step, j|
        step.upto(limit) do |k|
          next if cost[k - step] + 1 >= cost[k]
          cost[k] = cost[k - step] + 1
          last[k] = j
        end
      end
      k = last.rindex { |x| !x.nil? } || 0
      ids = []
      while k.positive?
        ids << last[k]
        k -= steps[last[k]]
      end
      ids.sort_by { |j| [-sizes[j], j] }
    end
  end

  node 'module_solver', 'Module solver', category: 'Making', keywords: %w[wall stock fit modules],
       doc: 'Fill a length with standard widths in whole mm. Minimises the unused length first, then the number of modules. Planes mark left ends for Place a choice of shapes.' do
    input :length, :int, default: 5750, min: 1
    input :sizes, :int, access: :list, default: [1000, 750, 500, 250]
    input :gap, :int, default: 0, min: 0
    input :plane, :plane, default: GROUND
    output :widths, :int, access: :list
    output :indices, :int, access: :list
    output :planes, :plane, access: :list
    output :counts, :int, access: :list
    output :remaining, :int
    compute do |i, ctx|
      ids = Modules.fit(i[:length], i[:sizes], i[:gap])
      counts = Array.new(i[:sizes].size, 0)
      x = 0
      planes = ids.map do |j|
        counts[j] += 1
        f = i[:plane].at(i[:plane].point(x, 0))
        x += i[:sizes][j] + i[:gap]
        f
      end
      rest = i[:length] - x + (ids.empty? ? 0 : i[:gap])
      ctx.warn("#{rest} mm unfilled") if rest.positive?
      { widths: ids.map { |j| i[:sizes][j] }, indices: ids, planes: planes, counts: counts, remaining: rest }
    end
  end

  node 'stock_panels', 'Panel by sheet size', category: 'Making', keywords: %w[wall divide sheet seams],
       doc: 'Tile a rectangle with stock sheets. The last row and column are cut to size. Gaps are clear space between panels.' do
    input :plane, :plane, default: GROUND
    input :width, :number, default: 5750, min: 0.01
    input :height, :number, default: 2500, min: 0.01
    input :sheet_width, :number, default: 1220, min: 0.01
    input :sheet_height, :number, default: 2440, min: 0.01
    input :gap, :number, default: 0, min: 0
    output :panels, :curve, access: :list
    output :widths, :number, access: :list
    output :heights, :number, access: :list
    output :count, :int
    compute do |i|
      gap = i[:gap]
      f = i[:plane]
      axes = %i[width height].map do |k|
        size = i[:"sheet_#{k}"]
        n = ((i[k] + gap).to_f / (size + gap)).ceil
        raise CricketError, 'Too many panels' if n > 50_000
        # Share the excess if a full panel would put the end inside a joint.
        size = (i[k] - (n - 1) * gap).to_f / n if (size + gap) * (n - 1) >= i[k] - EPS
        raise CricketError, 'Reduce the gap' if size <= EPS
        Array.new(n) { |j| [j * (size + gap), [size, i[k] - j * (size + gap)].min] }
      end
      xs, ys = axes
      raise CricketError, 'Too many panels' if xs.size * ys.size > 50_000
      widths = []
      heights = []
      panels = ys.product(xs).map do |(y, h), (x, w)|
        widths << w
        heights << h
        Curve.new([f.point(x, y), f.point(x + w, y), f.point(x + w, y + h), f.point(x, y + h)], closed: true)
      end
      { panels: panels, widths: widths, heights: heights, count: panels.size }
    end
  end

  node 'edge_banding', 'Edge banding', category: 'Making', keywords: %w[tape trim edging],
       doc: 'Measure selected edges in outline order. An empty index list takes every edge. Allowance is extra length per strip.' do
    input :outline, :curve
    input :indices, :int, access: :list, default: []
    input :extra, :number, default: 0, min: 0
    output :edges, :curve, access: :list
    output :lengths, :number, access: :list
    output :total, :number
    compute do |i|
      c = i[:outline]
      pairs = (c.points + (c.closed ? [c.points.first] : [])).each_cons(2).to_a
      ids = i[:indices].empty? ? pairs.each_index.to_a : i[:indices].uniq
      raise CricketError, 'Check edge indices starting at zero' unless ids.all? { |j| j.between?(0, pairs.size - 1) }
      edges = ids.map { |j| Curve.new(pairs[j]) }
      lengths = edges.map { |e| e.length + i[:extra] }
      { edges: edges, lengths: lengths, total: lengths.sum }
    end
  end

  node 'keep_out', 'Keep-out zone', category: 'Analysis', keywords: %w[clash collision obstacles],
       doc: 'Separate objects touching or entering a forbidden volume. Clearance adds a minimum separation in mm.' do
    input :objects, :geometry, access: :list
    input :zones, :geometry, access: :list
    input :clearance, :number, min: 0, default: 0
    output :allowed, :geometry, access: :list
    output :blocked, :geometry, access: :list
    output :indices, :int, access: :list
    compute do |i, ctx|
      raise CricketError, 'Specify a keep-out zone' if i[:zones].empty?
      hits = ShapeTools::Clash.new(i[:objects], i[:zones], touching: true, gap: i[:clearance].to_f).run
      bad = hits.map(&:a).uniq.sort
      ctx.warn("#{bad.size} objects inside the clearance") unless bad.empty?
      good = i[:objects].each_index.to_a - bad
      { allowed: good.map { |j| i[:objects][j] }, blocked: bad.map { |j| i[:objects][j] }, indices: bad }
    end
  end

  node 'assembly_centre', 'Assembly centre of gravity', category: 'Analysis', keywords: %w[weight mass balance],
       doc: 'Mass-weighted centre for closed solids. One uniform density or one per solid in kg per cubic metre. Overlapping volumes count separately.' do
    input :parts, :mesh, access: :list
    input :density, :number, access: :list, default: [700]
    output :centre, :point
    output :weight, :number
    output :weights, :number, access: :list
    compute do |i|
      a = i[:parts]
      ds = i[:density]
      raise CricketError, 'Give one positive density or one per solid' unless [1, a.size].include?(ds.size) && ds.all?(&:positive?)
      weights = a.each_with_index.map do |m, j|
        raise CricketError, 'Use closed solids' unless m.closed?
        m.volume.abs * (ds.size == 1 ? ds.first : ds[j]) / 1e9
      end
      total = weights.sum
      raise CricketError, 'The assembly has no mass' unless total.positive?
      { centre: a.each_index.sum(V3::O) { |j| a[j].centroid * weights[j] } / total, weight: total, weights: weights }
    end
  end
end
