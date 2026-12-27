# frozen_string_literal: true

require 'timeout'

module Cricket
  # Handles in the model: grips that change a slider by dragging the thing it changes. A slider has one only when somebody switched it on.
  # Where it belongs is found by itself: the slider is changed a little in the engine, and what moves gets the handle, an outer side of the
  # whole or else a corner, edge, hole or curve inside it. What goes round, such as an angle, gets a handle that goes along the bend.
  #
  # The setting "handle" of a slider:
  #   nothing   no handle
  #   true      Cricket finds the place
  #   {"part": "Shelves", "piece": 0, "kind": "corner", ...}   on the point somebody clicked, see Finder#link
  module Handles
    KEYS = %w[part piece kind low high at].freeze
    RATES = (0.05..4.0).freeze # how far it may move for 1 mm: slower or faster than this cannot be dragged with any care
    CLEAN = [1.0, 0.5].freeze  # moves as far as the size changes, or half as far on both sides
    ORDER = %w[middle corner centre vertex].freeze
    MOST = 30_000 # points that are compared
    SHOWN = 300   # points to choose from when somebody places a handle
    SAMPLES = 36  # places along a bend
    TIME = 2.0    # seconds for one bend
    PATIENCE = 5  # seconds to work the recipe out once: with a slower one, looking for handles would hold SketchUp up for too long
    SIDES = [0, 1, 2].flat_map { |a| [[a, 1], [a, -1]] }.freeze
    AXES = [V3.new(1, 0, 0), V3.new(0, 1, 0), V3.new(0, 0, 1)].freeze

    # at: where it is now, in mm. way and rate: the direction, and how far it goes for 1 on the slider; or path: [[value, place], ...].
    # sides: for an outer side, how fast each of the six sides of low and high moves. spot: for a point, which one it is.
    Handle = Struct.new(:id, :label, :unit, :value, :min, :max, :step, :kind, :at, :way, :rate, :path, :sides, :low, :high, :spot, keyword_init: true) do
      # Where the handle is when the slider has this value.
      def place(v)
        return at + (way * (rate * (v - value))) unless path

        k = path.index { |x, _| x >= v } || path.size - 1
        k = 1 if k.zero?
        (a, p), (b, q) = path[k - 1], path[k]
        p + ((q - p) * ((v - a) / (b - a).to_f))
      end

      # A value the slider can have: on its steps and within its ends.
      def snap(v)
        v = min + (((v - min) / step.to_f).round * step) if step.positive?
        Handles.tidy(v.clamp(min, max))
      end

      # The outer box at this value, for the outline of a slow recipe.
      def box(v)
        return unless sides

        d = v - value
        l = low.to_a
        h = high.to_a
        SIDES.each_with_index { |(a, s), k| s.positive? ? h[a] += sides[k] * d : l[a] -= sides[k] * d }
        [V3.new(*l), V3.new(*h)]
      end

      # What the slider says when the handle is dragged so many mm along its way.
      def dragged(from, distance) = snap(from + (distance / rate))
      def words(v) = [Handles.tidy(v), unit].reject { |x| x.to_s.empty? }.join(' ')
    end

    # One of the points of a shape. part, piece: where; mark: a Snapping::Feature; index: its place among the marks of that piece.
    Spot = Struct.new(:part, :piece, :mark, :index, :ways, keyword_init: true) do
      def at = mark.at
    end

    TOO_SLOW = 'This recipe takes too long to work out, so handles would hold SketchUp up. Use the sliders in Entity Info, or switch Draft on first'
    class Slow < Exception; end # not a StandardError, or a node would catch it as a mistake of its own

    module_function

    def tidy(v) = (v % 1).zero? ? v.to_i : v.round(4)
    def get(node, key) = SliderInfo.get(node, key)
    def placed?(node) = node.handle.is_a?(Hash)

    # As it is kept in a recipe. Anything that cannot be right counts as nothing.
    def read(v) = v == true || (v.is_a?(Hash) && (KEYS - v.keys).empty?) ? v : nil

    # The sliders that have a handle now: not while Entity Info hides them.
    def sliders(graph)
      graph.nodes.each_value.select do |n|
        n.type == 'slider' && n.handle && !n.off && !Conditions.hidden?(graph, n) && get(n, 'value').is_a?(Numeric) && get(n, 'min') != get(n, 'max')
      end
    end

    # Changes the slider as the canvas does: a length may go past its end, and the end goes along. Any other number stops there.
    def set(node, value)
      ends = %w[min max].sort_by { |k| get(node, k) }
      if get(node, 'unit') == 'mm'
        node.inputs[ends[0]] = value.floor if value < get(node, ends[0])
        node.inputs[ends[1]] = value.ceil if value > get(node, ends[1])
      else
        value = value.clamp(*ends.map { |k| get(node, k) })
      end
      node.inputs['value'] = tidy(value)
    end

    # A result, and the points on it.
    class Look
      attr_reader :low, :high, :parts

      def initialize(result)
        @parts = result.parts
        @low, @high = FrameTools.bounds(@parts.flat_map { |p| FrameTools.points_of(p.geometry) })
        @marks = {}
      end

      def empty? = @low.nil?
      def size = (@high - @low).length
      def groups = @groups ||= @parts.group_by { |p| p.name.to_s }.transform_values { |l| l.flat_map { |p| Snapping.pieces(p.geometry) } }

      # Corners, middles and centres first, then every point: a round shape has only those.
      def marks(part, k)
        @marks[[part, k]] ||= begin
          shape, xform = piece = groups[part][k]
          verts = (shape.is_a?(Surface) ? shape.to_mesh : shape).verts
          verts = [] if verts.size > MOST
          Snapping.features(piece) + verts.map { |v| Snapping::Feature.new('vertex', xform ? xform.point(v) : v) }
        end
      end
    end

    # Finds the handles of a recipe. It keeps its evaluator, so a change that leaves most of the recipe alone is quick.
    class Finder
      attr_reader :why

      def initialize(graph, context = Context.new, evaluator: Evaluator.new)
        @graph = Graph.load(graph.to_h) # its sliders are changed for a moment
        @context = context
        @evaluator = evaluator
        @why = {}
      end

      def all = Handles.sliders(@graph).filter_map { |n| handle(n.id) }

      def now = @now ||= look

      # The handle of one slider, or nil; then why says the reason.
      def handle(id)
        node = @graph.fetch(id)
        @probes = {}
        return no(id, 'there is nothing to see yet') if now.empty?

        (Handles.placed?(node) && placed(node)) || automatic(node)
      rescue CricketError => e
        no(id, e.message)
      ensure
        @probes = nil
      end

      # The same handles after a change of values, without trying every slider again: how fast a side or point moves stays the same.
      # A handle that cannot be told this way is left out, for handle to look at.
      def renew(graph, handles)
        before = now
        old = @graph
        @graph = Graph.load(graph.to_h)
        @now = nil
        return [] if now.empty?

        changed = @graph.nodes.each_value.select { |n| n.inputs != old[n.id]&.inputs }.map(&:id)
        open = Handles.sliders(@graph).to_h { |n| [n.id, n] }
        handles.filter_map { |h| open[h.id] && again(open[h.id], h, before, changed) }
      end

      # The points that move with this slider, for somebody who places its handle: those that say most first.
      def spots(id)
        node = @graph.fetch(id)
        @probes = {}
        list = movers(node, even: false)
        sharp, rest = list.partition { |s| s.mark.kind != 'vertex' }
        near = sharp.to_h { |s| [s.at.to_a.map { |c| c.round(2) }, true] }
        rest = rest.reject { |s| near[s.at.to_a.map { |c| c.round(2) }] }.uniq { |s| s.at.to_a.map { |c| c.round(2) } }
        rest = rest.each_slice((rest.size / [SHOWN - sharp.size, 40].max.to_f).ceil.clamp(1, nil)).map(&:first)
        sharp.uniq { |s| s.at.to_a.map { |c| c.round(2) } }.first(SHOWN * 4) + rest
      ensure
        @probes = nil
      end

      # What the recipe keeps of a point: which part and piece, and how far it is from each side of it.
      def link(spot)
        h = Snapping.describe(now.groups[spot.part], spot.piece, spot.mark)
        h['part'] = spot.part
        h.merge!('index' => spot.index, 'of' => now.marks(spot.part, spot.piece).size) if spot.mark.kind == 'vertex'
        h
      end

      private

      def again(node, h, before, changed)
        case h.kind
        when :side then outer(node, h.rate, h.sides, h.sides.each_index.find { |i| (AXES[SIDES[i][0]] * SIDES[i][1]) == h.way })
        when :point
          s = h.spot
          mark = same_mark(s, before) or return
          base(node, kind: :point, at: mark.at, way: h.way, rate: h.rate, spot: s.dup.tap { |x| x.mark = mark })
        else
          # A slow recipe has only a part of its bend, around the value it had. Then the rest is looked for again.
          return unless (changed - [node.id]).empty? && h.path.first[0] <= h.min + h.step && h.path.last[0] >= h.max - h.step

          v = Handles.get(node, 'value')
          p = same_mark(h.spot, before)&.at || h.place(v)
          base(node, kind: :bend, path: [*h.path.reject { |x, _| x == v }, [v, p]].sort_by(&:first), at: p, spot: h.spot)
        end
      end

      # The same point after a change, if its piece still has as many points as it had.
      def same_mark(s, before)
        return unless now.groups[s.part]&.at(s.piece) && before.groups[s.part]&.at(s.piece)

        marks = now.marks(s.part, s.piece)
        marks[s.index] if marks.size == before.marks(s.part, s.piece).size
      end

      def no(id, reason) = (@why[id] = reason; nil)

      # Once it took too long, it is not tried again for every other slider.
      def look
        raise CricketError, TOO_SLOW if @slow

        Timeout.timeout(PATIENCE, Slow) { Look.new(@evaluator.run(@graph, @context, later: true, hold: :look)) }
      rescue Slow
        @slow = true
        raise CricketError, TOO_SLOW
      end

      # The recipe with another value on this slider. Errors count as nothing to see.
      def at(node, value)
        @probes[value] ||= begin
          was = node.inputs['value']
          node.inputs['value'] = value
          look
        ensure
          node.inputs['value'] = was
        end
      end

      def range(node) = %w[min max].map { |k| Handles.get(node, k) }.minmax

      # Two other values: one close by, and one further away to see whether it moves evenly.
      def tries(node)
        v = Handles.get(node, 'value')
        lo, hi = range(node)
        step = Handles.get(node, 'step').abs
        by = [step, (hi - lo) / 200.0].max
        by = step * (by / step).ceil if step.positive?
        by = [by, hi - lo].min
        up = hi - v >= v - lo
        near = up ? v + by : v - by
        far = up ? [v + (by * 7), hi].min : [v - (by * 7), lo].max
        [near, far].map { |x| Handles.tidy(x) }.uniq
      end

      def base(node, **more)
        lo, hi = range(node)
        Handle.new(id: node.id, label: node.title, unit: Handles.get(node, 'unit').to_s, value: Handles.get(node, 'value'), min: lo, max: hi, step: Handles.get(node, 'step').abs, **more)
      end

      # Best is a handle that moves just as far as the size changes. Then an outer side goes first, since it is easy to see.
      def automatic(node)
        size = Handles.get(node, 'unit') == 'mm'
        bent = bend(node) if Handles.get(node, 'unit') == 'deg' # what turns goes round, even if a small part of it looks straight
        return bent if bent

        side = side(node, size)
        return side if side && (!size || clean?(side.rate))

        inside = point(node, size)
        return inside if inside && (side.nil? || clean?(inside.rate))

        side || bend(node) || no(node.id, "no place found for the handle of #{node.title}")
      end

      def clean?(rate) = CLEAN.any? { |c| (rate.abs - c).abs < c * 0.03 }

      def side(node, size)
        v = Handles.get(node, 'value')
        near, far = tries(node)
        a = at(node, near)
        return if a.empty?

        rates = SIDES.map { |s| (reach(a, s) - reach(now, s)) / (near - v) }
        k = SIDES.each_index.max_by { |i| [rates[i].abs.round(4), SIDES[i][1], -i] }
        rate = rates[k]
        return if size ? !RATES.cover?(rate.abs) : rate.abs * range(node).then { |l, h| h - l } < now.size * 0.05
        return if far && !(b = at(node, far)).empty? && ((reach(b, SIDES[k]) - reach(now, SIDES[k])) - (rate * (far - v))).abs > (rate * (far - v)).abs * 0.1

        outer(node, rate, rates, k)
      end

      def outer(node, rate, rates, k)
        axis, s = SIDES[k]
        mid = ((now.low + now.high) * 0.5).to_a
        mid[axis] = (s.positive? ? now.high : now.low).to_a[axis]
        base(node, kind: :side, at: V3.new(*mid), way: AXES[axis] * s, rate: rate, sides: rates, low: now.low, high: now.high)
      end

      def reach(look, (axis, s)) = s * (s.positive? ? look.high : look.low).to_a[axis]

      # A point inside the shape that moves evenly.
      def point(node, size)
        best = movers(node, even: true).select { |s| !size || RATES.cover?(s.ways[:rate]) }.min_by do |s|
          r = s.ways[:rate]
          p = s.at.to_a
          [if !size then -Math.log2(r).round else clean?(r) ? (r - 1).abs.round(1) : 2 + Math.log2(r).abs.round(1) end, ORDER.index(s.mark.kind), -p[2].round(1), p[1].round(1), -p[0].round(1)]
        end
        best && base(node, kind: :point, at: best.at, way: best.ways[:way], rate: best.ways[:rate], spot: best)
      end

      # The points that are somewhere else when the slider changes, with the way they go. Only pieces with as many points as before can be compared.
      def movers(node, even:)
        v = Handles.get(node, 'value')
        near, far = tries(node)
        a = at(node, near)
        b = far && at(node, far)
        least = [now.size * 1e-7, 1e-4].max
        seen = 0
        now.groups.flat_map do |part, pieces|
          next [] unless a.groups[part]&.size == pieces.size

          pieces.each_index.flat_map do |k|
            next [] if seen > MOST || same?(pieces[k], a.groups[part][k])

            was = now.marks(part, k)
            to = a.marks(part, k)
            next [] unless was.size == to.size

            seen += was.size
            on = b && b.groups[part]&.size == pieces.size && b.marks(part, k).then { |m| m if m.size == was.size }
            next [] if even && b && !on

            was.each_index.filter_map do |i|
              d = to[i].at - was[i].at
              next if d.length < least
              next if even && on && (on[i].at - was[i].at - (d * ((far - v) / (near - v).to_f))).length > (on[i].at - was[i].at).length * 0.1

              # In some shapes the pieces change places. Such a point jumps, where one that turns goes on: further away, and not back.
              e = on && (on[i].at - was[i].at)
              goes_on = e.nil? || (e.dot(d).positive? && (e.length / (d.length * (far - v) / (near - v))).between?(0.4, 1.05))
              d *= -1 if near < v
              Spot.new(part: part, piece: k, mark: was[i], index: i, ways: { way: d.normalize, rate: d.length / (near - v).abs, goes_on: goes_on })
            end
          end
        end
      end

      def same?(a, b) = a[0].equal?(b[0]) && (a[1].equal?(b[1]) || (a[1] && b[1] && a[1].point(V3::O) == b[1].point(V3::O) && AXES.all? { |x| a[1].point(x) == b[1].point(x) }))

      # The point somebody clicked. It may go along a line or a bend.
      def placed(node)
        spot = find(node.handle) or return no(node.id, 'the point it was on is gone')
        v = Handles.get(node, 'value')
        near, far = tries(node)
        p = follow(spot, at(node, near))
        q = far ? follow(spot, at(node, far)) : p
        d = p && (p - spot.at)
        if d && d.length > now.size * 1e-7 && q && (q - spot.at - (d * (((far || near) - v) / (near - v).to_f))).length <= (q - spot.at).length * 0.03
          d *= -1 if near < v
          return base(node, kind: :point, at: spot.at, way: d.normalize, rate: d.length / (near - v).abs, spot: spot)
        end
        along(node, spot) || no(node.id, "the chosen point does not move with #{node.title}")
      end

      def find(link)
        part = link['part'].to_s
        pieces = now.groups[part] or return
        k = link['piece'].to_i
        return unless pieces[k]

        marks = now.marks(part, k)
        i = if link['kind'] == 'vertex' && link['of'] == marks.size then link['index']
            else
              p, sure = nearest(link, part, pieces, k, marks)
              sure ? marks.index { |m| m.kind == link['kind'] && m.at == p } : nil
            end
        i && marks[i] && Spot.new(part: part, piece: k, mark: marks[i], index: i)
      end

      def nearest(link, _part, pieces, k, marks)
        return Snapping.locate(link, pieces) unless link['kind'] == 'vertex'

        low, high = Snapping.box(pieces[k])
        size = (high - low).to_a
        best = marks.select { |m| m.kind == 'vertex' }.min_by { |m| Snapping.apart(link, m.at, low, high, size).then { |near, share| near + (share * 1e-3) } }
        best && [best.at, Snapping.apart(link, best.at, low, high, size)[0] <= size.max * Snapping::LOST]
      end

      # Where this point is in another result.
      def follow(spot, look)
        pieces = look.groups[spot.part] or return
        return unless pieces[spot.piece]

        marks = look.marks(spot.part, spot.piece)
        return marks[spot.index].at if marks.size == now.marks(spot.part, spot.piece).size

        p, sure = nearest(link(spot), spot.part, pieces, spot.piece, marks)
        p if sure
      end

      # Automatic, for a slider that moves nothing along a straight line: the point that goes furthest.
      def bend(node)
        list = movers(node, even: false)
        list = list.select { |s| s.ways[:goes_on] }.then { |l| l.any? ? l : list }
        # A corner of the mesh stays the same corner when it turns. What counts as a sharp corner or an edge may change, so those come second.
        list.partition { |s| s.mark.kind == 'vertex' }.each do |some|
          spot = some.max_by { |s| [s.ways[:rate].round(3), s.at.z.round(1), -s.at.y.round(1)] } or next
          h = along(node, spot)
          return h unless h.nil? || wild?(h.path)
        end
        nil
      end

      # A point that jumps to and fro says nothing about the slider.
      def wild?(path)
        moves = path.each_cons(2).map { |(_, a), (_, b)| b - a }.reject { |d| d.length < now.size * 1e-6 }.map(&:normalize)
        moves.empty? || moves.each_cons(2).count { |a, b| a.dot(b) < 0.2 } > [1, moves.size * 0.2].max
      end

      # The places of a point for values over the whole range, as many as there is time for.
      def along(node, spot)
        v = Handles.get(node, 'value')
        lo, hi = range(node)
        step = Handles.get(node, 'step').abs
        steps = step.positive? ? ((hi - lo) / step.to_f).floor : SAMPLES
        n = steps.clamp(1, SAMPLES)
        values = (0..n).map { |i| x = lo + ((hi - lo) * i / n.to_f); step.positive? ? lo + (((x - lo) / step.to_f).round * step) : x }.map { |x| Handles.tidy(x) }.uniq - [v]
        t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        path = [[v, spot.at]]
        # The closest values first, on both sides in turn, so a slow recipe still has the bend around where it is now.
        values.sort_by { |x| (x - v).abs }.each do |x|
          break if Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0 > TIME

          p = follow(spot, at(node, x)) and path << [x, p]
        end
        path.sort_by!(&:first)
        return if path.size < 2 || path.all? { |_, p| p.distance(spot.at) < now.size * 1e-6 }

        base(node, kind: :bend, at: spot.at, path: path, spot: spot)
      end
    end
  end
end
