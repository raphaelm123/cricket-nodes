# frozen_string_literal: true

module Cricket
  # Scripts to start from, in the window of the Ruby script node. Each shows something else that a script can do.
  module Script
    def self.example(name, doc, inputs, outputs, code)
      port = lambda do |(n, type, *rest)|
        way = rest.find { |r| %w[list grid].include?(r) }
        start = (rest - [way]).first
        { 'name' => n, 'type' => type, 'access' => way, 'default' => start }.compact
      end
      { 'name' => name, 'doc' => doc, 'inputs' => inputs.map(&port), 'outputs' => outputs.map(&port), 'code' => code.strip }
    end

    EXAMPLES = [
      example('Sunflower points', 'Points and sizes from one formula: two outputs that belong together.',
              [['count', 'int', 300], ['spread', 'number', 60], ['turn', 'number', 137.508]], [%w[points point list], %w[sizes number list]], <<~'RUBY'),
                # One point for each number. Try a turn of 137.3 or 90.
                points = (0...count).map do |i|
                  angle = i * turn * Math::PI / 180
                  far = spread * Math.sqrt(i)
                  pt(far * Math.cos(angle), far * Math.sin(angle), 0)
                end

                sizes = (0...count).map { |i| 10 + 40.0 * i / count }

                # More than one output: name them all in the last line.
                { points: points, sizes: sizes }
              RUBY
      example('Spiral stair', 'Builds solids with other nodes of Cricket, and works out the step height.',
              [['height', 'number', 3000], ['radius', 'number', 1100], ['step', 'number', 185], ['turns', 'number', 1.0]], [%w[steps mesh list], %w[rail curve], %w[step_height number]], <<~'RUBY'),
                # As many steps as fit, all equally high.
                n = [(height / step).round, 2].max
                rise = height / n
                angle = 360.0 * turns / n
                warn("Steps of #{rise.round} mm are steep") if rise > 200

                at = ->(deg, far, z) { pt(far * Math.cos(deg * Math::PI / 180), far * Math.sin(deg * Math::PI / 180), z) }

                steps = (0...n).map do |i|
                  from = i * angle
                  edge = [at[from, 80, 0]] + (0..6).map { |k| at[from + angle * 1.1 * k / 6, radius, 0] } + [at[from + angle * 1.1, 80, 0]]
                  outline = polyline(edge.map { |p| p + pt(0, 0, (i + 1) * rise - 50) }, closed: true)
                  node('extrude', curve: outline, height: 50) # any node works this way
                end

                rail = polyline((0..n * 4).map { |k| at[k * angle / 4.0, radius - 40, rise * k / 4.0 + 900] })
                { steps: steps, rail: rail, step_height: rise }
              RUBY
      example('Maze', 'A program that decides step by step, which is hard to do with nodes alone.',
              [['columns', 'int', 14], ['rows', 'int', 10], ['cell', 'number', 1000], ['seed', 'int', 1]], [%w[walls curve list], %w[way_out curve]], <<~'RUBY'),
                raise 'Take 2 to 60 columns and rows' unless (2..60).cover?(columns) && (2..60).cover?(rows)

                # Walk to a neighbour nobody was in yet and open the wall. No neighbour left: one step back.
                random = Random.new(seed)
                open = {}
                from = { [0, 0] => nil }
                path = [[0, 0]]
                until path.empty?
                  x, y = path.last
                  free = [[x + 1, y], [x - 1, y], [x, y + 1], [x, y - 1]].select { |a, b| a.between?(0, columns - 1) && b.between?(0, rows - 1) && !from.key?([a, b]) }
                  if free.empty?
                    path.pop
                  else
                    to = free.sample(random: random)
                    from[to] = [x, y]
                    open[[[x, y], to].sort] = true
                    path << to
                  end
                end

                walls = [polyline([[cell, 0], [columns * cell, 0], [columns * cell, rows * cell]].map { |p| pt(*p) }),
                         polyline([[(columns - 1) * cell, rows * cell], [0, rows * cell], [0, 0]].map { |p| pt(*p) })]
                columns.times do |x|
                  rows.times do |y|
                    a = pt((x + 1) * cell, (y + 1) * cell)
                    walls << polyline([pt((x + 1) * cell, y * cell), a]) if x < columns - 1 && !open[[[x, y], [x + 1, y]]]
                    walls << polyline([pt(x * cell, (y + 1) * cell), a]) if y < rows - 1 && !open[[[x, y], [x, y + 1]]]
                  end
                end

                spot = [columns - 1, rows - 1]
                way = []
                while spot
                  way << pt((spot[0] + 0.5) * cell, (spot[1] + 0.5) * cell)
                  spot = from[spot]
                end
                { walls: walls, way_out: polyline(way.reverse) }
              RUBY
      example('Shortest round trip', 'Puts points in a good order, for a drill, a cable or a walk. Takes a whole list at once.',
              [['points', 'point', 'list', [[0, 0, 0], [900, 200, 0], [100, 700, 0], [800, 900, 0], [400, 300, 0]]]], [%w[path curve], %w[order int list], %w[length number]], <<~'RUBY'),
                raise 'Give at least 3 points' if points.size < 3
                raise 'At most 600 points, or it takes too long' if points.size > 600

                far = ->(a, b) { points[a].distance(points[b]) }

                # Always on to the nearest one that is left.
                left = (1...points.size).to_a
                order = [0]
                order << left.delete(left.min_by { |i| far[order.last, i] }) until left.empty?

                # Then take out crossings, as long as that makes it shorter.
                n = order.size
                20.times do
                  better = false
                  (0...n - 1).each do |i|
                    (i + 2...n).each do |j|
                      a, b, c, d = order[i], order[i + 1], order[j], order[(j + 1) % n]
                      next if a == d || far[a, c] + far[b, d] > far[a, b] + far[c, d] - 0.001

                      order[i + 1..j] = order[i + 1..j].reverse
                      better = true
                    end
                  end
                  break unless better
                end

                path = polyline(order.map { |i| points[i] }, closed: true)
                { path: path, order: order, length: path.length }
              RUBY
      example('Brick wall with a door', 'Leaves out and cuts bricks. Wire Bricks and Sizes into Box, or use the solids.',
              [['length', 'number', 3000], ['height', 'number', 2400], ['door', 'number', 900], ['brick', 'vector', [210, 100, 60]], ['joint', 'number', 10]], [%w[bricks mesh list], %w[count int], %w[text text]], <<~'RUBY'),
                raise 'The brick needs a size in all directions' if [brick.x, brick.y, brick.z].min <= 0

                middle = length / 2
                hole = (middle - door / 2)..(middle + door / 2)
                box = ->(from, to, z) { node('box', width: to - from, depth: brick.y, height: brick.z, plane: pt((from + to) / 2, 0, z)) }

                bricks = []
                rows = ((height + joint) / (brick.z + joint)).floor
                raise 'More than 5000 bricks. Make the wall smaller' if rows * length / brick.x > 5000

                rows.times do |row|
                  z = row * (brick.z + joint)
                  x = row.odd? ? -(brick.x + joint) / 2 : 0 # half a brick further in every other row
                  while x < length
                    from = [x, 0].max
                    to = [x + brick.x, length].min
                    # What is left of this brick beside the door.
                    parts = z < 2050 && door > 0 ? [[from, [to, hole.begin].min], [[from, hole.end].max, to]] : [[from, to]]
                    parts.each { |a, b| bricks << box[a, b, z] if b - a > 20 }
                    x += brick.x + joint
                  end
                end
                { bricks: bricks, count: bricks.size, text: "#{bricks.size} bricks in #{rows} rows" }
              RUBY
      example('Numbers in short', 'Several answers about one list of numbers, and a text to show on a panel.',
              [['numbers', 'number', 'list', [3, 8, 5, 12]], ['unit', 'text', 'mm']], [%w[sum number], %w[mean number], %w[smallest number], %w[largest number], %w[text text]], <<~'RUBY'),
                raise 'There are no numbers' if numbers.empty?

                sum = numbers.sum
                mean = sum / numbers.size
                text = "#{numbers.size} pieces, together #{sum.round(1)} #{unit}\nfrom #{numbers.min.round(1)} to #{numbers.max.round(1)}, on average #{mean.round(1)}"
                { sum: sum, mean: mean, smallest: numbers.min, largest: numbers.max, text: text }
              RUBY
      example('Truss', 'Three groups of bars, so that each can get its own profile and material.',
              [['span', 'number', 6000], ['height', 'number', 700], ['fields', 'int', 8], ['camber', 'number', 200]], [%w[top curve], %w[bottom curve], %w[posts curve list], %w[braces curve list], %w[total_length number]], <<~'RUBY'),
                raise 'Take at least 2 fields' if fields < 2

                low = (0..fields).map { |i| t = i.to_f / fields; pt(span * t, 0, 4 * camber * t * (1 - t)) }
                high = low.map { |p| p + pt(0, 0, height) }

                posts = low.zip(high).map { |a, b| polyline([a, b]) }
                # The braces lean towards the middle.
                braces = (0...fields).map { |i| i < fields / 2.0 ? polyline([high[i], low[i + 1]]) : polyline([low[i], high[i + 1]]) }

                all = [polyline(high), polyline(low), *posts, *braces]
                { top: all[0], bottom: all[1], posts: posts, braces: braces, total_length: all.sum(&:length) }
              RUBY
      example('Dragon curve', 'Rules that rewrite a text over and over, drawn as one line.',
              [['rounds', 'int', 10], ['step', 'number', 50], ['start', 'text', 'FX'], ['x_becomes', 'text', 'X+YF+'], ['y_becomes', 'text', '-FX-Y'], ['angle', 'number', 90]], [%w[line curve], %w[corners int]], <<~'RUBY'),
                raise 'Take at most 14 rounds' if rounds > 14

                text = start
                rounds.times do
                  text = text.gsub(/[XY]/) { |c| c == 'X' ? x_becomes : y_becomes }
                  raise 'The line gets too long. Take fewer rounds' if text.size > 200_000
                end

                # F draws a step, + and - turn.
                at = pt(0, 0, 0)
                way = 0.0
                points = [at]
                text.each_char do |c|
                  case c
                  when 'F' then points << (at += pt(step * Math.cos(way), step * Math.sin(way)))
                  when '+' then way += angle * Math::PI / 180
                  when '-' then way -= angle * Math::PI / 180
                  end
                end
                raise 'There is no F, so nothing is drawn' if points.size < 2

                { line: polyline(points), corners: points.size }
              RUBY
      example('Points from a text file', 'Reads a file on this computer: x, y and z on each line, such as from a survey.',
              [['file', 'text', ' '], ['scale', 'number', 1]], [%w[points point list], %w[skipped int]], <<~'RUBY')
                # The full name of the file, such as C:\Survey\points.csv
                name = file.strip
                if name.empty?
                  warn('Fill in the name of a file first')
                  return { points: [], skipped: 0 }
                end
                raise "There is no file #{name}" unless File.file?(name)

                skipped = 0
                points = File.foreach(name, encoding: 'bom|utf-8').filter_map do |line|
                  numbers = line.scrub.split(/[;,\t ]+/).map { |s| Float(s, exception: false) }.compact
                  next (skipped += 1; nil) if numbers.size < 2 # a heading, or an empty line

                  pt(*numbers.first(3)) * scale
                end
                { points: points, skipped: skipped }
              RUBY
    ].freeze

    # What the window lists: the examples, and the scripts among the person's own nodes. waits: not read and allowed yet.
    def self.shelf
      mine = Library.all.filter_map { |id, blocks| (b = blocks[id])['code'] && b.slice('name', 'doc', 'inputs', 'outputs', 'code').merge('id' => id, 'waits' => !allowed?(b['code'])) }
      { examples: EXAMPLES, mine: mine }
    end
  end
end
