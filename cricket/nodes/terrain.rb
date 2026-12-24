# frozen_string_literal: true

require_relative '../geom/terrain'
require_relative '../geom/town'

# Terrain: ground, what is built into it, and a town to put on it.
module Cricket
  CUBIC_M = 1e9 # cubic mm
  SQUARE_M = 1e6

  node 'terrain_from_points', 'Terrain from points or contours', category: 'Terrain',
       keywords: ['tin', 'survey', 'topography', 'dtm', 'dem', 'contour lines', 'height lines', 'delaunay', 'site', 'landscape', 'bison', 'mesh from points', 'sandbox'],
       doc: 'Ground through survey points, along contour lines, or both, each at its own height. The ground goes exactly through what you give. ' \
            'Smooth rounds the hilltops and valleys in between; straight only joins the points with flat triangles.' do
    input :points, :point, access: :list, default: [], doc: 'Points at their real heights'
    input :contours, :curve, access: :list, default: [], doc: 'Lines at their real heights, open or closed'
    input :outline, :curve, required: false, doc: 'Closed curve that the ground is cut to, seen from above. Left out: the area within the points'
    input :method, :text, default: 'smooth', options: %w[smooth straight]
    input :step, :number, default: 0, min: 0, doc: 'Size of the triangles in between, in mm. 0 = a 60th of the length. A 100th is the finest'
    output :mesh, :mesh, doc: 'Open mesh. Wire it into Terrain block for a solid'
    compute do |i|
      outline = i[:outline] && Terrain.flat_outline(i[:outline])
      Terrain.through(i[:points], i[:contours], outline, i[:step].to_f, i[:method] == 'smooth').mesh(soften: 75)
    end
  end

  node 'hills', 'Hills', category: 'Terrain',
       keywords: ['terrain', 'landscape', 'mountain', 'noise', 'perlin', 'erosion', 'valley', 'ground', 'random terrain', 'relief', 'topography'],
       doc: 'Makes up a landscape. The lowest spot lies at height 0 and the highest at Height. Valleys lets rain run off to the edges and carve streams on its way.' do
    input :width, :number, default: 100_000, min: 1, doc: 'Size along x, in mm. Not used with an outline'
    input :depth, :number, default: 100_000, min: 1, doc: 'Size along y. Not used with an outline'
    input :outline, :curve, required: false, doc: 'Closed curve that the land is cut to, seen from above'
    input :height, :number, default: 12_000, min: 0, doc: 'From the lowest to the highest spot'
    input :size, :number, default: 45_000, min: 1, label: 'Size of the hills', doc: 'From one hilltop to the next, about'
    input :roughness, :number, default: 0.35, min: 0, max: 1, doc: '0 = soft meadows, 1 = rocky'
    input :valleys, :number, default: 0.5, min: 0, max: 1, doc: 'How deep water has cut into the land. 0 = not at all'
    input :plain, :number, default: 0, min: 0, max: 0.95, doc: 'Share of the land that is a nearly flat plain at the foot of the hills'
    input :cells, :int, default: 80, min: 4, max: 200, doc: 'Squares along the longest side. More is finer and slower'
    input :seed, :int, default: 1, doc: 'Another number gives another landscape'
    output :mesh, :mesh, doc: 'Open mesh. Wire it into Terrain block for a solid'
    compute do |i|
      outline = i[:outline] && Terrain.flat_outline(i[:outline])
      x0, x1, y0, y1 = outline ? Fabrication.box_of(outline) : [0.0, i[:width].to_f, 0.0, i[:depth].to_f]
      long = [x1 - x0, y1 - y0].max
      step = long / i[:cells]
      nx = [((x1 - x0) / step).round, 2].max
      ny = [((y1 - y0) / step).round, 2].max
      rows = Terrain.hill_rows(nx, ny, [i[:size] / step, 1.0].max, i[:roughness], i[:valleys], i[:plain], i[:seed])
      rows.each { |r| r.map! { |z| z * i[:height] } }
      net = Terrain.grid_net(x0, y0, (x1 - x0) / nx, (y1 - y0) / ny, rows, drained: i[:valleys].positive?)
      net = net.trimmed(outline) if outline
      net.mesh(soften: 75)
    end
  end

  node 'shape_ground', 'Pads and roads', category: 'Terrain',
       keywords: ['earthworks', 'cut and fill', 'grading', 'platform', 'building pad', 'excavation', 'embankment', 'road', 'path', 'level', 'terrace', 'bison', 'site grading'],
       doc: 'Presses flat building pads and roads into the ground, with even slopes back to the land around them. Says how much earth is dug away and brought in, ' \
            'exactly for this mesh. A pad without a height settles where it needs no earth from elsewhere. Roads follow the ground gently and meet the pads they touch at the same height.' do
    input :ground, :mesh, doc: 'From Hills, Terrain from points, or any mesh seen from above'
    input :pads, :curve, access: :list, default: [], doc: 'Closed curves. Only their place counts, not their height'
    input :pad_heights, :number, access: :list, default: [], doc: 'One for each pad, or one for all, in mm. Left out: earth dug away fills the rest of the same pad'
    input :roads, :curve, access: :list, default: [], doc: 'Middle lines of the roads'
    input :road_width, :number, default: 5000, min: 1
    input :road_heights, :text, default: 'ground', options: %w[ground drawn], doc: 'ground: follow the land. drawn: use the heights of the curves themselves'
    input :steepest, :number, default: 12, min: 0.1, max: 100, label: 'Steepest road', doc: 'In percent: 12 climbs 12 m in 100 m. Counts for roads that follow the ground'
    input :side_slope, :number, default: 33, min: 3, max: 80, doc: 'Angle of the banks in degrees. 33 suits most soil, less is safer and takes more room'
    output :terrain, :mesh, doc: 'The new ground, all in one mesh'
    output :land, :mesh, doc: 'The new ground without the pads and roads'
    output :pads, :mesh, access: :list, doc: 'Flat pads, in the order they came. Nothing for one that reaches past the edge of the ground'
    output :roads, :mesh, doc: 'The surface of all roads'
    output :cut, :number, doc: 'Earth dug away, in cubic metres'
    output :fill, :number, doc: 'Earth brought in, in cubic metres'
    output :pad_heights, :number, access: :list
    output :road_lines, :curve, access: :list, doc: 'Middle lines of the roads on the new ground'
    output :road_climb, :number, doc: 'Steepest stretch of road, in percent'
    output :change, :number, access: :list, doc: 'How far each face of Terrain went up or down, in mm, for Colour faces'
    compute do |i, ctx|
      raise CricketError, 'Give at least one pad or road' if i[:pads].empty? && i[:roads].empty?
      raise CricketError, 'Use at most 300 pads and 300 roads at once' if i[:pads].size > 300 || i[:roads].size > 300

      heights = i[:pad_heights].empty? ? [nil] : i[:pad_heights]
      if heights.size > 1 && heights.size != i[:pads].size
        raise CricketError, "There are #{i[:pads].size} pads but #{heights.size} heights. Use one height, or one for each pad"
      end
      raise CricketError, 'A pad height is far too large' if heights.any? { |h| h && h.abs > 1e9 }

      pads = i[:pads].each_with_index.map { |c, k| [Terrain.flat_outline(c, "Pad #{k + 1}"), heights[heights.size == 1 ? 0 : k]&.to_f] }
      roads = i[:roads].each_with_index.map do |c, k|
        pts = c.closed ? c.points + c.points.first(1) : c.points
        pts = pts.each_with_object([]) { |p, l| l << p if l.empty? || Math.hypot(p.x - l[-1].x, p.y - l[-1].y) > 0.05 }
        raise CricketError, "Road #{k + 1} has no length, seen from above" if pts.size < 2

        pts
      end
      w = Terrain::Earthworks.new(Terrain::Net.of(i[:ground]), pads, roads, i[:road_width].to_f, i[:side_slope], i[:steepest], i[:road_heights] == 'drawn')
      w.notes.uniq.each { |n| ctx.warn(n) }
      ctx.warn('Some pads and roads are so close to each other that the bank between them is steeper than asked') if w.squeezed?
      cut, fill, change = w.volumes
      net = w.net
      kinds = w.kinds
      part = lambda do |soften, &want|
        tris = net.tris.each_index.select { |t| want.(kinds[t]) }.map { |t| net.tris[t] }
        tris.empty? ? nil : net.mesh(tris, w.heights, soften: soften)
      end
      { terrain: net.mesh(net.tris, w.heights, soften: 25), land: part.(75) { |k| k.nil? || k == :bank },
        pads: pads.each_index.map { |n| part.(25) { |k| k == n } }, roads: part.(75) { |k| k == :road },
        cut: cut / CUBIC_M, fill: fill / CUBIC_M, pad_heights: pads.each_index.map { |n| w.pads.find { |p| p.number == n }&.height },
        road_lines: w.roads.map { |r| Curve.new(r, smooth: true) }, road_climb: w.steepest * 100, change: change }
    end
  end

  node 'terrain_layers', 'Contour lines and layers', category: 'Terrain',
       keywords: ['contours', 'height lines', 'elevation', 'topographic', 'site model', 'stacked', 'plywood', 'laser cut', 'cardboard', 'steps', 'slices', 'isolines'],
       doc: 'Contour lines at round heights, as on a map, and the ground as a stack of flat plates for a model of card or wood. ' \
            'The top of each plate lies at a contour height, so the plates follow the contour lines. For cuts in another direction use Contours or Ribs.' do
    input :ground, :mesh
    input :interval, :number, default: 1000, min: 0.001, doc: 'Height from one line to the next, and thickness of the plates'
    input :zero, :number, default: 0, doc: 'Lines are counted up and down from this height'
    input :main_every, :int, default: 5, min: 1, doc: 'Every so many lines is a main line'
    input :make_plates, :bool, default: true
    output :lines, :curve, access: :grid, doc: 'A row for each height, from low to high'
    output :main_lines, :curve, access: :list, doc: 'The main lines, to draw thicker'
    output :heights, :number, access: :list, doc: 'The height of each row of lines'
    output :plates, :mesh, access: :list, doc: 'Solid plates from low to high. Several at one height where the ground has several hills'
    output :plate_layers, :int, access: :list, doc: 'The layer of each plate. 0 is the base'
    compute do |i, ctx|
      net = Terrain::Net.of(i[:ground])
      gap = i[:interval].to_f
      lo, hi = net.zs.minmax
      raise CricketError, "That interval gives more than #{(hi - lo) / gap > 1e6 ? 'a million' : 400} lines. Use a larger one" if (hi - lo) / gap > 400

      first = ((lo - i[:zero]) / gap).floor
      count = [((hi - i[:zero]) / gap).ceil - first - 1, 0].max
      heights = Array.new(count) { |k| i[:zero] + ((first + 1 + k) * gap) }
      ctx.warn('The ground is flatter than the interval, so there are no lines') if count.zero?
      spans = Terrain.spans(net, heights[0].to_f, gap, count)
      verts = Array.new(net.xs.size) { |k| V3.new(net.xs[k], net.ys[k], net.zs[k]) }
      lines = heights.each_with_index.map { |z, k| Section.cut_sides(verts, spans[k], net.zs.map { |v| v - z }, V3::Z) }
      plates = []
      layers = []
      if i[:make_plates]
        rim = net.rim
        ([i[:zero] + (first * gap)] + heights).each_with_index do |z, k|
          Terrain.above(net, rim, k.zero? ? [] : spans[k - 1], k.zero? ? lo : z).each do |outer, holes|
            up = ->(l) { l.map { |x, y| V3.new(x, y, z - gap) } }
            plates << Solids.prism(up.(outer), holes.map(&up), V3.new(0, 0, gap), soften: 30)
            layers << k
          end
        end
      end
      { lines: lines, main_lines: lines.each_index.select { |k| ((first + 1 + k) % i[:main_every]).zero? }.flat_map { |k| lines[k] },
        heights: heights, plates: plates, plate_layers: layers }
    end
  end

  node 'terrain_block', 'Terrain block', category: 'Terrain',
       keywords: ['solid terrain', 'base', 'skirt', 'close', 'site model', '3d print', 'cnc', 'volume', 'section model'],
       doc: 'Makes ground into a solid block with straight sides and a flat bottom, for 3D printing, milling, or a clean edge in a picture.' do
    input :ground, :mesh
    input :thickness, :number, default: 2000, min: 0.01, doc: 'Below the lowest spot, in mm'
    input :bottom, :number, required: false, doc: 'Height of the bottom instead, to give several blocks the same one'
    output :mesh, :mesh
    output :volume, :number, doc: 'In cubic metres'
    compute do |i|
      net = Terrain::Net.of(i[:ground])
      low = i[:bottom] || (net.zs.min - i[:thickness])
      raise CricketError, "The bottom must lie below the lowest spot of the ground, at #{Coerce.text(net.zs.min.round(1))}" if low >= net.zs.min - 0.005

      mesh = Terrain.block(net, low.to_f)
      { mesh: mesh, volume: mesh.volume / CUBIC_M }
    end
  end

  node 'terrain_analysis', 'Slope and direction', category: 'Terrain',
       keywords: ['analysis', 'slope analysis', 'aspect', 'exposure', 'gradient', 'steepness', 'elevation', 'hypsometry', 'orientation', 'heat map'],
       doc: 'For every face of the ground: how steep it is, which way it falls and how high it lies. Wire one of them into Colour faces, together with the same mesh.' do
    input :ground, :mesh
    input :north, :number, default: 0, min: -360, max: 360, doc: 'Degrees that north is turned from the green axis (+Y), anticlockwise seen from above'
    output :slope, :number, access: :list, doc: 'Degrees from level: 0 is flat, 90 upright'
    output :direction, :number, access: :list, doc: 'Compass direction in which it falls: 0 north, 90 east, 180 south, 270 west. Flat faces give 0'
    output :height, :number, access: :list, doc: 'Height of the middle of the face, in mm'
    output :steepest, :number
    output :average, :number, doc: 'Average slope. Large faces count for more'
    output :area, :number, doc: 'True area along the slopes, in square metres'
    output :plan_area, :number, doc: 'Area seen from above, in square metres'
    compute do |i|
      mesh = i[:ground]
      raise CricketError, 'The ground has no faces' if mesh.faces.empty?

      total = sum = plan = 0.0
      slope = []
      way = []
      mesh.faces.each_index do |f|
        n = mesh.loops(f).sum(V3::O) { |l| Poly.area_vector(mesh.points_of(l)) }
        n = -n if n.z.negative?
        flat = Math.hypot(n.x, n.y)
        slope << (s = Math.atan2(flat, n.z) * 180 / Math::PI)
        way << (flat <= n.length * 1e-9 ? 0.0 : ((Math.atan2(n.x, n.y) * 180 / Math::PI) + i[:north]) % 360)
        a = n.length
        total += a
        plan += n.z
        sum += s * a
      end
      { slope: slope, direction: way, height: mesh.faces.map { |f| Poly.average(mesh.points_of(f)).z }, steepest: slope.max,
        average: total.zero? ? 0.0 : sum / total, area: total / SQUARE_M, plan_area: plan / SQUARE_M }
    end
  end

  node 'water_path', 'Path of water', category: 'Terrain',
       keywords: ['drainage', 'runoff', 'stream', 'flow', 'rain', 'steepest descent', 'watershed', 'river', 'gully'],
       doc: 'The way a drop of water runs over the ground from each point: straight down the slope, and along the valleys, until it reaches a hollow or the edge.' do
    input :ground, :mesh
    input :points, :point, access: :list, doc: 'Where the water starts. Only the place counts, not the height'
    output :paths, :curve, access: :list, doc: 'One for each point. Nothing for a point beside the ground, or one that lies in a hollow already'
    output :ends, :point, access: :list, doc: 'Where the water ends up'
    output :hollow, :bool, access: :list, doc: 'True where it ends in a hollow, false where it leaves the ground'
    compute do |i, ctx|
      raise CricketError, 'Use at most 5000 points' if i[:points].size > 5000

      net = Terrain::Net.of(i[:ground])
      found = i[:points].map { |p| Terrain.water(net, p.x, p.y) }
      ctx.warn("#{found.count(nil)} of the points do not lie over the ground") if found.any?(&:nil?)
      { paths: found.map { |f| f && f[0].size > 1 ? Curve.new(f[0]) : nil }, ends: found.map { |f| f && f[0][-1] }, hollow: found.map { |f| f && f[1] } }
    end
  end

  node 'streets_and_plots', 'Streets and plots', category: 'Terrain',
       keywords: ['town', 'city', 'urban', 'village', 'blocks', 'parcels', 'parcellation', 'street network', 'road network', 'masterplan', 'subdivision', 'urbano', 'neighbourhood'],
       doc: 'Lays out a town on a site: streets, blocks with a pavement round them, and building plots. Streets, pavements, plots and greens together fill the site exactly ' \
            'and never overlap. Wire Plots and Fronts into Buildings on plots.' do
    input :site, :curve, doc: 'Closed curve, seen from above'
    input :pattern, :text, default: 'organic', options: %w[organic grid], doc: 'organic: the land is split again and again, as towns grow. grid: straight streets both ways'
    input :block_length, :number, default: 90_000, min: 100, doc: 'About, in mm'
    input :block_depth, :number, default: 55_000, min: 100
    input :street, :number, default: 8000, min: 1, label: 'Street width', doc: 'From kerb to kerb'
    input :main_street, :number, default: 13_000, min: 1, label: 'Main street width', doc: 'The first streets of the organic pattern, the middle ones of the grid'
    input :pavement, :number, default: 2500, min: 0, doc: 'Width of the pavement inside every block'
    input :kerb, :number, default: 150, min: 0, label: 'Kerb height', doc: 'Thickness of the pavements. 0 = flat faces'
    input :corner, :number, default: 5000, min: 0, label: 'Corner radius', doc: 'Of the kerb. Smaller where the pavement leaves no room'
    input :plot_width, :number, default: 20_000, min: 100, doc: 'Along the street, about'
    input :parks, :number, default: 0, min: 0, max: 1, doc: 'Share of the blocks that stays green'
    input :irregular, :number, default: 0.5, min: 0, max: 1, doc: '0 = all even, 1 = streets lean and plots differ much'
    input :angle, :number, default: 0, min: -360, max: 360, doc: 'Turns the streets, in degrees. 0 follows the longest side of the site'
    input :seed, :int, default: 1
    output :plots, :curve, access: :list
    output :fronts, :point, access: :list, doc: 'The middle of the street side of each plot'
    output :blocks, :curve, access: :list, doc: 'Kerb lines'
    output :street_lines, :curve, access: :list, doc: 'Middle lines of the streets, for Pads and roads, trees or road markings'
    output :streets, :mesh, doc: 'The street surface, flat'
    output :pavements, :mesh, access: :list, doc: 'One for each block, standing on the street'
    output :greens, :curve, access: :list, doc: 'Parks, and corners too small to build on'
    output :plot_blocks, :int, access: :list, doc: 'The number of the block that each plot belongs to. 0 is the first'
    output :street_share, :number, doc: 'Streets and pavements as a share of the site, 0 to 1'
    compute do |i, ctx|
      site = Terrain.flat_outline(i[:site], 'The site')
      z = i[:site].points.sum(&:z) / i[:site].points.size
      ctx.warn('The site is not level. The town is laid out flat at its middle height') if i[:site].points.any? { |p| (p.z - z).abs > 1 }
      plan = Town::Plan.new(site, { pattern: i[:pattern], block_length: i[:block_length].to_f, block_depth: i[:block_depth].to_f, street: i[:street].to_f,
                                    main: [i[:main_street], i[:street]].max.to_f, pavement: i[:pavement].to_f, corner: i[:corner].to_f, plot: i[:plot_width].to_f,
                                    parks: i[:parks], irregular: i[:irregular], angle: i[:angle], seed: i[:seed] })
      ctx.warn('No plot fits. Use a larger site, smaller blocks or narrower plots') if plan.plots.empty?
      curve = ->(l) { Curve.new(l.map { |x, y| V3.new(x, y, z) }, closed: true) }
      face = lambda do |outer, holes|
        loops = [outer, *holes]
        n = 0
        ids = loops.map { |l| (n...(n += l.size)).to_a }
        Mesh.new(loops.flatten(1).map { |x, y| V3.new(x, y, z) }, [ids[0]], holes: holes.empty? ? nil : { 0 => ids.drop(1).map(&:reverse) })
      end
      pave = lambda do |outer, holes|
        next face.(outer, holes) if i[:kerb] < 0.01

        up = ->(l) { l.map { |x, y| V3.new(x, y, z) } }
        Solids.prism(up.(outer), holes.map(&up), V3.new(0, 0, i[:kerb]))
      end
      kerbs = plan.blocks.map { |b| curve.(b.kerb) }
      ground = Fabrication.combine([curve.(site)], [], kerbs, [], 'difference')
      streets = ground.map { |o, hs| face.(o.points.map { |p| [p.x, p.y] }, hs.map { |h| h.points.map { |p| [p.x, p.y] }.reverse }) }
      used = (plan.plots + plan.greens).sum { |l| Town.area(l) } / Town.area(site)
      { plots: plan.plots.map(&curve), fronts: plan.fronts.map { |x, y| V3.new(x, y, z) }, blocks: kerbs,
        street_lines: plan.streets.flat_map { |s| s.lines.map { |l| Curve.new(l.map { |x, y| V3.new(x, y, z) }) } },
        streets: streets.empty? ? nil : Mesh.join(streets),
        pavements: i[:pavement].zero? ? [] : plan.blocks.reject { |b| b.inner.empty? }.map { |b| pave.(b.kerb, b.inner) },
        greens: plan.greens.map(&curve), plot_blocks: plan.owners, street_share: 1 - used }
    end
  end

  node 'buildings_on_plots', 'Buildings on plots', category: 'Terrain',
       keywords: ['massing', 'building mass', 'volume study', 'floor area ratio', 'far', 'gfa', 'evomass', 'tower', 'courtyard', 'house', 'block', 'city', 'town', 'urban', 'storeys'],
       doc: 'Puts a simple building on each plot, inside its boundary by the setback. Tallness, one number from 0 to 1 for each plot, steers the height: an attractor makes a skyline. ' \
            'Where a type does not fit a plot, a bar is built. A plot that was dropped on a slope gets a base down to its lowest corner.' do
    input :plot, :curve, doc: 'Closed curve, for example Plots of Streets and plots'
    input :front, :point, required: false, doc: 'A point on the street side. Left out: the longest side'
    input :kind, :text, default: 'mixed', options: ['mixed', *Town::KINDS], label: 'Type',
                        doc: 'One for all, or one for each plot. tower: stands on a low base. stepped: storeys step back. house: with a pitched roof. mixed: what suits the plot and height'
    input :tallness, :number, required: false, doc: '0 = fewest storeys, 1 = most. Left out: by chance'
    input :fewest, :int, default: 2, min: 1, max: 150, label: 'Fewest storeys'
    input :most, :int, default: 7, min: 1, max: 150, label: 'Most storeys'
    input :floor_height, :number, default: 3200, min: 1
    input :setback, :number, default: 2500, min: 0, doc: 'Space kept free along the plot boundary'
    input :depth, :number, default: 12_000, min: 10, label: 'Building depth', doc: 'From front to back. Towers are a bit wider, houses a bit narrower'
    input :podium, :int, default: 2, min: 0, max: 20, doc: 'Storeys of the base under a tower'
    input :bay, :number, default: 0, min: 0, label: 'Window distance', doc: 'From one window to the next, for example 3000. 0 = no windows'
    input :seed, :int, default: 1
    output :masses, :mesh, access: :list, doc: 'All solids of the plot, roofs too'
    output :bars, :mesh
    output :courtyards, :mesh
    output :towers, :mesh
    output :stepped, :mesh
    output :houses, :mesh, doc: 'Without the roof'
    output :roofs, :mesh, doc: 'Pitched roofs of the houses'
    output :windows, :mesh, doc: 'Panes just in front of the walls'
    output :floors, :curve, access: :list, doc: 'The outline of every storey, courtyards too'
    output :types, :text, doc: 'What was built'
    output :storeys, :int
    output :footprint, :number, doc: 'In square metres'
    output :floor_area, :number, doc: 'Of all storeys together, in square metres'
    output :area_ratio, :number, doc: 'Floor area divided by the area of the plot'
    compute do |i, ctx|
      plot = Terrain.flat_outline(i[:plot], 'The plot')
      low, high = i[:plot].points.map(&:z).minmax
      x, y = Poly.centroid_2d(plot)
      rng = Rng.new((i[:seed] * 7919) + ((x - plot[0][0]) / 10).round + ((x + (y * 3)) / 100).round)
      tall = i[:tallness] ? i[:tallness].clamp(0, 1) : rng.float
      o = { low: i[:fewest], high: i[:most], floor_height: i[:floor_height].to_f, setback: i[:setback].to_f, depth: i[:depth].to_f, podium: i[:podium], bay: i[:bay].to_f }
      blank = %i[bars courtyards towers stepped houses roofs windows types].to_h { |k| [k, nil] }
      b = Town::Architect.new(plot, i[:front] && [i[:front].x, i[:front].y], low, high, o, rng).build(i[:kind], tall)
      unless b
        ctx.warn('Some plots are too small for a building with this setback')
        next { **blank, masses: [], floors: [], storeys: 0, footprint: 0.0, floor_area: 0.0, area_ratio: 0.0 }
      end
      ctx.warn('Windows need a setback of at least 1 mm to stand in front of the walls') if i[:bay].positive? && i[:setback] < 1
      own = { 'bar' => :bars, 'courtyard' => :courtyards, 'tower' => :towers, 'stepped' => :stepped, 'house' => :houses }[b.kind]
      { **blank, own => b.solids[0], masses: b.solids + b.roofs, roofs: b.roofs[0], windows: b.panes, floors: b.floors, types: b.kind, storeys: b.storeys,
        footprint: b.footprint / SQUARE_M, floor_area: b.floor_area / SQUARE_M, area_ratio: b.floor_area / Town.area(plot) }
    end
  end
end
