# frozen_string_literal: true

module Cricket
  # Looks for the settings of the published controls that suit a Goal node best.
  #
  #   s = Search.new(graph, context, budget: { tries: 500 })
  #   s.work(0.05) until s.done?      # or from a timer, so that the window stays alive
  #   Search.graph_values(graph, s.best[:values])
  #
  # No threads: `work` tries one design after another and returns when its time is up.
  # The order of the tries depends only on the recipe and the seed, never on the clock.
  class Search
    KINDS = %w[slider toggle choice].freeze
    BUDGET = { seconds: 60, tries: 2000 }.freeze
    CACHE = 1_000_000 # points and faces kept from earlier tries
    DIFFERENT = 0.15 # of the range of a slider: what counts as another design in `top`

    # One design that was tried. level: 0 allowed, 1 breaks limits, 2 gave no value. spare: how far each limit is from
    # breaking, for those where that can be told.
    Tried = Struct.new(:number, :key, :level, :broken, :score, :value, :spare, :trouble) do
      def short? = spare.any?(&:negative?) # broken, and it is known by how much
    end

    # A control as a row of possible values, counted from 0.
    class Control
      attr_reader :id, :title, :type, :count, :start

      def initialize(node)
        @id = node.id
        @title = node.title
        @type = node.type
        get = ->(k) { v = node.inputs[k]; Coerce.literal(v.nil? ? node.spec.inputs[k.to_sym].default : v, node.spec.inputs[k.to_sym].type) }
        type == 'slider' ? slider(get) : pick(type == 'toggle' ? [false, true] : get.('options').uniq, get.('value'))
      end

      def kind? = !@options.nil? # no order: on / off, or a choice

      def at(index)
        return @options[index] if @options
        return @extra if @extra && index == @start

        index -= 1 if @extra && index > @start
        v = @low + (index * @step)
        @whole ? v.round : v.to_f.round(@digits)
      end

      private

      def pick(options, value)
        @options = options
        @count = options.size
        @start = options.index(value) || 0
      end

      # As the slider in Entity Info: from min in whole steps. A present value between two steps stays possible.
      def slider(get)
        @low, high = [get.('min'), get.('max')].minmax
        @step = get.('step')
        @whole = [@low, high, @step].all? { |v| v == v.round }
        @step = @whole ? 1 : (high - @low) / 1000.0 unless @step.positive?
        @step = 1 if @step.zero?
        @digits = [10, 3 - Math.log10(@step).floor].max
        @count = ((high - @low) / @step.to_f + 1e-9).floor + 1
        now = get.('value').clamp(@low, high)
        now = now.round if @whole
        at = (now - @low) / @step.to_f
        @start = at.round.clamp(0, @count - 1)
        return if (at - @start).abs < 1e-6

        @start = at.ceil
        @extra = @whole ? now : now.to_f
        @count += 1
      end
    end

    # Every design tried so far, and which of two is better. A key holds one index per control.
    class Ledger
      attr_reader :counts, :kinds, :start, :rng, :tried, :best

      def initialize(counts, kinds, start, seed)
        @counts = counts
        @kinds = kinds
        @start = start
        @rng = Random.new(seed)
        @tried = {}
        @worst = [] # how far each limit was broken at most
      end

      def add(design)
        @tried[design.key] = design
        design.spare.each_with_index { |s, k| @worst[k] = [-s, @worst[k] || 1e-12].max }
        @best = design if @best.nil? || better?(design, @best)
        design
      end

      # Fewer broken limits first, then those broken by less. When nobody can tell by how much, the design closest to
      # the best allowed one leads back.
      def rank(d)
        return [0, 0, d.score] if d.level.zero?
        return [d.level, d.broken, d.spare.each_with_index.sum { |s, k| s.negative? ? -s / @worst[k].to_f : 0 }] if d.short?

        [d.level, d.broken, @best&.level&.zero? ? gap(d.key, @best.key) : 0]
      end

      def better?(a, b) = (rank(a) <=> rank(b)).negative?
      def sort(designs) = designs.sort_by { |d| rank(d) << d.number }
      def apart(a, b, i) = @kinds[i] ? (a[i] == b[i] ? 0.0 : 1.0) : (a[i] - b[i]).abs / @counts[i].to_f
      def gap(a, b) = a.each_index.sum { |i| apart(a, b, i) }
      def size = @counts.size
      def combinations = @counts.inject(:*)
      def latest(n) = @tried.values.last(n)
      def limits? = @tried.each_value.any? { |d| d.level == 1 }
      def unit(key) = key.each_with_index.map { |k, i| (k + 0.5) / @counts[i] }
      def key(unit) = unit.each_with_index.map { |u, i| (u * @counts[i]).floor.clamp(0, @counts[i] - 1) }
      def normal = Math.sqrt(-2 * Math.log(1 - @rng.rand)) * Math.cos(2 * Math::PI * @rng.rand)
    end

    # The stages of a search. `ask` gives the next keys to try, or nil at the end; `tell` brings the results,
    # with how many of them were new.

    # Evenly spread over all settings: every control gets every part of its range once.
    class Scatter
      def initialize(ledger, count)
        @l = ledger
        @count = count
      end

      def ask
        return if @asked

        @asked = true
        columns = Array.new(@l.size) { Array.new(@count) { |k| (k + @l.rng.rand) / @count }.shuffle(random: @l.rng) }
        columns.transpose.map { |u| @l.key(u) }
      end

      def tell(*) = nil
    end

    # Everything that is left, closest to the best first. For recipes with few combinations.
    class Sweep
      def initialize(ledger) = @l = ledger

      def ask
        return if @asked

        @asked = true
        first, *rest = @l.counts.map { |n| (0...n).to_a }
        first.product(*rest).reject { |k| @l.tried.key?(k) }.sort_by { |k| [@l.gap(k, @l.best.key), k] }
      end

      def tell(*) = nil
    end

    # Walks downhill one control at a time (Hooke and Jeeves), with ever smaller strides down to single steps.
    # In pairs it also changes two controls together, to follow a narrow valley or the edge of a limit: there the best
    # design usually lies, and every single change either breaks the limit or makes it worse.
    class Walk
      attr_reader :at

      def initialize(ledger, from, reach, pairs: false)
        @l = ledger
        @at = from
        @pairs = pairs
        @stride = @l.counts.map { |n| [(n * reach).round, 1].max }
        @way = Array.new(@l.size, 1)
        @sliders, @kinds = (0...@l.size).partition { |i| !@l.kinds[i] }
        start_round
        @moves.concat(@kinds.flat_map { |i| (0...@l.counts[i]).map { |o| [:set, i, o] } })
      end

      def ask
        loop do
          return if @moves.empty? && !refill

          @move = @moves.shift
          key = moved(@move) if @move
          return [key] if key && key != @at.key
        end
      end

      def tell(designs, _new)
        what, i, sign = @move
        return missed(designs[0]) unless @l.better?(designs[0], @at)

        @at = designs[0]
        @tempting.clear
        @moves.reject! { |m| m[0] == :edge }
        return unless what == :go

        @way[i] *= sign
        @moves.reject! { |m| m[0] == :go && m[1] == i }
      end

      private

      # A better score that breaks a limit is worth remembering: another control may make up for it.
      def missed(design)
        return unless @pairs && @at.level.zero? && design.level == 1 && design.score < @at.score

        what, i, a, j, b, base = @move
        if what == :go then @tempting << [i, a * @way[i] * @stride[i], design.score]
        elsif what == :edge && design.score >= base && b.abs < 32 * @stride[j] then @moves.unshift([:edge, i, a, j, b * 2, design.score])
        end
      end

      def edges
        @tempting.shuffle(random: @l.rng).flat_map do |i, a, score|
          (@sliders - [i]).shuffle(random: @l.rng).flat_map { |j| [@way[j], -@way[j]].map { |b| [:edge, i, a, j, b * @stride[j], score] } }
        end
      end

      def start_round
        @from = @at
        @paired = false
        @tempting = []
        @moves = @sliders.shuffle(random: @l.rng).flat_map { |i| [[:go, i, 1], [:go, i, -1]] }
      end

      # What comes after a round of moves. false at the end.
      def refill
        if !@at.equal?(@from) # it went somewhere: try the same again, then look around from there
          jump = @at.key.each_with_index.map { |k, i| @l.kinds[i] ? k : (2 * k) - @from.key[i] }
          start_round
          @moves.unshift([:jump, jump])
        elsif @pairs && !@paired
          @paired = true
          @moves = edges + both
        elsif @stride.all?(1) || (@at.level.positive? && !@at.short?) # on a plain of broken designs small strides find nothing
          return false
        else
          @stride.map! { |s| [s / 2, 1].max }
          start_round
        end
        true
      end

      def both
        two = @sliders.combination(2).to_a.shuffle(random: @l.rng).first(2 * @l.size)
        two.flat_map { |i, j| [[1, -1], [-1, 1], [1, 1], [-1, -1]].map { |a, b| [:both, i, j, a, b] } }
      end

      def moved(move)
        what, i, j, a, b = move
        key = what == :jump ? i : @at.key.dup
        case what
        when :go then key[i] += j * @way[i] * @stride[i]
        when :set then key[i] = j
        when :edge
          key[i] += j
          key[a] += b
        when :both
          key[i] += a * @stride[i]
          key[j] += b * @stride[j]
        end
        key.each_with_index.map { |k, n| k.clamp(0, @l.counts[n] - 1) }
      end
    end

    # A cloud of designs that moves downhill and takes the shape of the valley (CMA-ES, after Hansen's tutorial).
    # Finds its way where several sliders must change together. Choices stay as they are.
    class Cloud
      def initialize(ledger, from, spread)
        @l = ledger
        @from = @l.unit(from.key)
        @on = (0...@l.size).reject { |i| @l.kinds[i] }
        n = @n = @on.size
        return if n.zero?

        @spread = spread
        @many = [4 + (3 * Math.log(n)).floor, 6].max
        w = (1..@many / 2).map { |k| Math.log((@many / 2) + 0.5) - Math.log(k) }
        @weights = w.map { |x| x / w.sum }
        @eff = 1 / @weights.sum { |x| x * x }
        @cc = (4 + (@eff / n)) / (n + 4 + (2 * @eff / n))
        @cs = (@eff + 2) / (n + @eff + 5)
        @c1 = 2 / (((n + 1.3)**2) + @eff)
        @cm = [1 - @c1, 2 * (@eff - 2 + (1 / @eff)) / (((n + 2)**2) + @eff)].min
        @damp = 1 + (2 * [0, Math.sqrt((@eff - 1) / (n + 1)) - 1].max) + @cs
        @usual = Math.sqrt(n) * (1 - (1.0 / (4 * n)) + (1.0 / (21 * n * n)))
        @mean = @on.map { |i| @from[i] }
        @shape = Array.new(n) { |i| Array.new(n) { |j| i == j ? 1.0 : 0.0 } }
        @path = Array.new(n, 0.0)
        @drift = Array.new(n, 0.0)
        @round = @stale = 0
      end

      def ask
        return if @n.zero? || @stale >= 6 || @spread > 1e3
        return if @on.each_with_index.all? { |i, k| @spread * Math.sqrt(@shape[k][k]) < 0.25 / @l.counts[i] }

        @round += 1
        @root = root
        @cloud = Array.new(@many) { sample }
        @cloud.map(&:last)
      end

      def tell(designs, new)
        @stale = new.zero? ? @stale + 1 : 0
        good = designs.each_index.sort_by { |k| @l.rank(designs[k]) << k }.first(@weights.size).map { |k| @cloud[k][0] }
        move = Array.new(@n) { |i| good.each_with_index.sum { |y, k| @weights[k] * y[i] } }
        @n.times { |i| @mean[i] += @spread * move[i] }
        a = Math.sqrt(@cs * (2 - @cs) * @eff)
        straight(move).each_with_index { |z, i| @drift[i] = ((1 - @cs) * @drift[i]) + (a * z) }
        length = Math.sqrt(@drift.sum { |x| x * x })
        calm = length / Math.sqrt(1 - ((1 - @cs)**(2 * @round))) / @usual < 1.4 + (2.0 / (@n + 1))
        b = calm ? Math.sqrt(@cc * (2 - @cc) * @eff) : 0
        @n.times { |i| @path[i] = ((1 - @cc) * @path[i]) + (b * move[i]) }
        reshape(good, 1 - @c1 - @cm + (calm ? 0 : @c1 * @cc * (2 - @cc)))
        @spread *= Math.exp([(@cs / @damp) * ((length / @usual) - 1), 0.6].min)
      end

      private

      # [step from the mean, key]. A few throws to find a design that is new.
      def sample
        step = key = nil
        4.times do
          z = Array.new(@n) { @l.normal }
          unit = @from.dup
          step = Array.new(@n) do |i|
            u = @mean[i] + (@spread * (0..i).sum { |k| @root[i][k] * z[k] })
            u = -u if u.negative? # back in at the ends of a slider
            u = 2 - u if u >= 1
            unit[@on[i]] = u = u.clamp(0.0, 1.0)
            (u - @mean[i]) / @spread
          end
          key = @l.key(unit)
          break unless @l.tried.key?(key)
        end
        [step, key]
      end

      # Lower triangle whose square is the shape (Cholesky).
      def root
        r = Array.new(@n) { Array.new(@n, 0.0) }
        @n.times do |i|
          (0..i).each do |j|
            s = @shape[i][j] - (0...j).sum { |k| r[i][k] * r[j][k] }
            r[i][j] = i == j ? Math.sqrt([s, 1e-14].max) : s / r[j][j]
          end
        end
        r
      end

      def straight(move)
        z = []
        @n.times { |i| z << ((move[i] - (0...i).sum { |k| @root[i][k] * z[k] }) / @root[i][i]) }
        z
      end

      def reshape(good, keep)
        @n.times do |i|
          (0..i).each do |j|
            @shape[i][j] = @shape[j][i] = (keep * @shape[i][j]) + (@c1 * @path[i] * @path[j]) +
                                          (@cm * good.each_with_index.sum { |y, k| @weights[k] * y[i] * y[j] })
          end
        end
      end
    end

    # Fits smooth formulas (up to squares and products) to the designs near the best, for the score and for how far each
    # limit is from breaking, works out where those have their best point, and tries that. A few tries replace hundreds
    # wherever the recipe behaves smoothly; where it does not, this stage gives up soon.
    class Guess
      GIVE_UP = 7 # wrong guesses in a row

      def initialize(ledger, from)
        @l = ledger
        @at = from
        @on = (0...@l.size).reject { |i| @l.kinds[i] }
        @n = @on.size
        @far = 0.25 # how far from the best the formulas are trusted, as part of each slider
        @wrong = 0
      end

      def ask
        return if @n.zero?

        while @wrong < GIVE_UP && @on.any? { |i| @far * @l.counts[i] >= 1 }
          near = neighbours
          short = [(1.1 * full).ceil + 1, (3 * @n) + 3].min - near.size
          if short.positive? && @filled != @far # a few more around the best first, once for each distance
            @filled = @far
            return Array.new(short) { around }
          end

          key = (models = fit(near)) && steps(models, lowest(models)) if near.size > (@n + 1) * 1.2
          return [key] if key

          miss
        end
      end

      def tell(designs, _new)
        better = designs.select { |d| @l.better?(d, @at) }.min_by { |d| @l.rank(d) }
        if better
          @at = better
          @wrong = 0
          @far = [@far * 1.5, 0.5].min
        elsif designs.size == 1 then miss
        end
      end

      private

      def miss
        @wrong += 1
        @far /= 1.6
      end

      def around
        unit = @l.unit(@at.key)
        @on.each { |i| unit[i] = (unit[i] + (@far * ((2 * @l.rng.rand) - 1))).clamp(0.0, 1.0) }
        @l.key(unit)
      end

      # [place seen from the best, in units of @far; design], the closest first.
      def neighbours
        limits = @at.spare.size
        list = @l.tried.each_value.filter_map do |d|
          next unless d.level < 2 && d.spare.size == limits && @l.kinds.each_index.all? { |i| !@l.kinds[i] || d.key[i] == @at.key[i] }

          t = @on.map { |i| (d.key[i] - @at.key[i]) / (@far * @l.counts[i]) }
          [t, d] if t.all? { |x| x.abs <= 3 }
        end
        list.sort_by { |t, d| [t.sum { |x| x * x }, d.number] }.first(3 * full)
      end

      def full = @n <= 6 ? (@n + 1) * (@n + 2) / 2 : (2 * @n) + 1

      def terms(t, count)
        row = [1.0, *t]
        row.concat(t.map { |x| x * x }) if count > @n + 1
        t.each_index { |i| (0...i).each { |j| row << (t[i] * t[j]) } } if count > (2 * @n) + 1
        row
      end

      # Least squares for the score and every limit at once. => [[constant, slopes, bends], ...]
      def fit(near)
        count = [full, (2 * @n) + 1, @n + 1].find { |c| near.size > 1.1 * c }
        rows = near.map { |t, _| terms(t, count) }
        weights = near.map { |t, _| 1 / (1 + t.sum { |x| x * x }) }
        wanted = near.map { |_, d| [d.score, *d.spare] }.transpose
        sizes = wanted.map { |v| [v.max - v.min, 1e-12].max.to_f }
        base = wanted.map(&:first)
        m = Array.new(count) { Array.new(count + wanted.size, 0.0) }
        rows.each_with_index do |row, k|
          right = row + wanted.each_with_index.map { |v, q| (v[k] - base[q]) / sizes[q] }
          m.each_with_index do |line, i|
            f = weights[k] * row[i]
            j = right.size
            line[j] += f * right[j] while (j -= 1) >= 0
          end
        end
        (1...count).each { |i| m[i][i] += 1e-6 * near.size } # keeps it solvable when the designs lie in a row
        solved = solve(m, count) or return
        wanted.each_index.map { |q| shape(solved.map { |r| r[q] }, base[q] / sizes[q] * (q.zero? ? 0 : 1)) }
      end

      def shape(c, constant)
        bend = Array.new(@n) { |i| Array.new(@n) { |j| i == j ? 2 * c.fetch(1 + @n + i, 0.0) : 0.0 } }
        k = 2 * @n
        @n.times { |i| i.times { |j| bend[i][j] = bend[j][i] = c.fetch(k += 1, 0.0) } }
        [c[0] + constant, c[1..@n], bend]
      end

      def solve(m, n)
        n.times do |c|
          p = (c...n).max_by { |r| m[r][c].abs }
          return if m[p][c].abs < 1e-12

          m[c], m[p] = m[p], m[c]
          top = m[c]
          n.times do |r|
            next if r == c || (f = m[r][c] / top[c]).zero?

            row = m[r]
            (c...row.size).each { |k| row[k] -= f * top[k] }
          end
        end
        m.each_with_index.map { |r, i| r[n..].map { |v| v / r[i] } }
      end

      def slope(model, t) = Array.new(@n) { |i| model[1][i] + dot(model[2][i], t) }
      def height(model, t) = model[0] + dot(model[1], t) + (0.5 * dot(model[2].map { |row| dot(row, t) }, t))

      # Called most of all, hence the plain loop.
      def dot(a, b)
        s = 0.0
        i = @n
        s += a[i] * b[i] while (i -= 1) >= 0
        s
      end

      # Lowest score within reach where no limit is below 0 (augmented Lagrangian, projected gradient).
      def lowest(models)
        score, *limits = models
        middle = @l.unit(@at.key)
        low = @on.map { |i| [-1.0, -middle[i] / @far].max }
        high = @on.map { |i| [1.0, (1 - middle[i]) / @far].min }
        push = limits.map { 0.0 }
        hard = 4.0
        t = Array.new(@n, 0.0)
        8.times do
          worth = lambda do |x|
            height(score, x) + limits.each_with_index.sum { |g, k| v = [push[k] - (hard * height(g, x)), 0].max; v * v / (2 * hard) }
          end
          now = worth.(t)
          step = 0.5
          before = t
          15.times do
            g = slope(score, t)
            limits.each_with_index do |l, k|
              v = push[k] - (hard * height(l, t))
              slope(l, t).each_with_index { |s, i| g[i] -= v * s } if v.positive?
            end
            moved = nil
            while step > 1e-5
              to = Array.new(@n) { |i| (t[i] - (step * g[i])).clamp(low[i], high[i]) }
              break moved = to if (w = worth.(to)) < now - 1e-10

              step /= 3
            end
            break unless moved

            t = moved
            now = w
            step *= 2
          end
          break if limits.empty?

          limits.each_with_index { |l, k| push[k] = [push[k] - (hard * height(l, t)), 0].max }
          hard *= 1.5
          break if limits.none? { |l| height(l, t) < -1e-4 } && t.zip(before).all? { |a, b| (a - b).abs < 1e-3 }
        end
        t
      end

      # The best new design on the slider steps around this place.
      def steps(models, t)
        exact = @on.each_with_index.map { |i, k| @at.key[i] + (t[k] * @far * @l.counts[i]) }
        free = exact.each_index.sort_by { |k| -(exact[k] - exact[k].round).abs }.first(6)
        keys = (0...(1 << free.size)).map do |bits|
          key = @at.key.dup
          exact.each_with_index do |x, k|
            f = free.index(k)
            key[@on[k]] = (f ? x.floor + bits[f] : x.round).clamp(0, @l.counts[@on[k]] - 1)
          end
          key
        end
        keys.uniq.reject { |k| @l.tried.key?(k) }.min_by do |key|
          x = @on.map { |i| (key[i] - @at.key[i]) / (@far * @l.counts[i]) }
          [models.drop(1).sum { |g| [-height(g, x) - 1e-9, 0].max }.round(6), height(models[0], x)]
        end
      end
    end

    # Decides what to try next, knowing nothing about recipes. The start comes first; then a scatter, a walk from the
    # best, a guess, a cloud and a last walk; then the same again from fresh places until nobody asks any more.
    class Explorer
      FEW = 3000 # with this many combinations or fewer, all of them are tried
      IDLE = 60 # stages without anything new before it gives up

      attr_reader :ledger

      def initialize(counts, kinds, start, seed)
        @ledger = Ledger.new(counts, kinds, start, seed)
        @todo = [start]
        @plan = []
        @guessed = []
        @idle = 0
      end

      # One new design: gives its key to the block, which returns [level, broken, score, value, spare, trouble].
      # nil when there is nothing left to try.
      def step
        until (key = @todo.shift)
          return if finished?

          plan
        end
        @ledger.add(Tried.new(@ledger.tried.size + 1, key, *yield(key)))
      end

      def finished? = @idle > IDLE || @ledger.tried.size >= @ledger.combinations

      private

      # Fills @todo, or moves on to the next stage.
      def plan
        @stage&.tell(@asked.map { |k| @ledger.tried[k] }, @new) if @asked
        @asked = @stage&.ask
        if @asked
          @todo = @asked.uniq.reject { |k| @ledger.tried.key?(k) }
          @new = @todo.size
          @idle = 0 if @new.positive?
        else
          @idle += 1
          @stage = next_stage
        end
      end

      def next_stage
        @plan = again if @plan.empty?
        name, *rest = @plan.shift
        l = @ledger
        case name
        when :scatter
          @spread = rest[0]
          Scatter.new(l, @spread)
        when :walk then @walk = Walk.new(l, l.sort(l.latest(@spread)).first, 0.2)
        when :cloud then Cloud.new(l, @walk.at, rest[0]) if @walk.at.level.zero?
        when :pairs then Walk.new(l, l.best, rest[0], pairs: true) if l.best.level.zero?
        when :edge then Walk.new(l, l.best, 0.05, pairs: true) if l.best.level.zero? && l.limits?
        when :guess then guess(@walk.at)
        when :closer then guess(l.best)
        when :sweep then Sweep.new(l) if l.combinations <= FEW
        end
      end

      # Guessing twice from the same place brings nothing new.
      def guess(from)
        return if from.level == 2 || @guessed.include?(from.key) || unclear?

        @guessed << from.key
        Guess.new(@ledger, from)
      end

      # Limits that break without a number to tell by how much: guesses would keep running into them.
      def unclear? = @ledger.tried.each_value.count { |d| d.level == 1 && !d.short? } > 2

      def again
        return [[:scatter, 10], [:walk], [:guess], [:cloud, 0.08], [:closer], [:pairs, 0.05]] if @begun

        @begun = true
        [[:scatter, 6 + (2 * @ledger.size)], [:walk], [:guess], [:edge], [:cloud, 0.1], [:closer], [:pairs, 0.02], [:sweep]]
      end
    end

    class << self
      # Puts values found by a search into a recipe and returns it, like Host.apply_values. A control that
      # was removed or changed since keeps what it has.
      def graph_values(graph, values)
        values.each do |id, v|
          n = graph[id.to_s]
          n.inputs['value'] = v if n&.publish && KINDS.include?(n.type) && States.fits?(n, 'value', v)
        end
        graph
      end

      # The ids a node depends on, itself included.
      def upstream(graph, id)
        seen = {}
        stack = [id]
        while (n = stack.pop)
          next if seen[n] || !graph[n]

          seen[n] = true
          stack.concat(graph[n].sources)
        end
        seen.keys
      end
    end

    attr_reader :goal, :budget, :left_out

    # goal: id of the Goal node, needed only when there are several.
    # controls: ids of published sliders, on / offs and choices. nil for all of them, except those that only set a
    # limit or the target: a search that may lower "Volume needed" would do just that.
    # budget: seconds, or { tries: 500 }, { seconds: 30 } or both.
    # patience: a design that takes longer than this many seconds counts as failed.
    def initialize(graph, context = Context.new, goal: nil, controls: nil, seed: 1, budget: BUDGET, patience: 10.0)
      @goal = find_goal(graph, goal)
      self.budget = budget
      @context = context
      @left_out = []
      needed = Search.upstream(graph, @goal)
      @graph = graph.dup
      @graph.nodes.keep_if { |id, _| needed.include?(id) }
      @graph.problems.first&.then { |p| raise CricketError, "#{title(p[:node])}: #{p[:message]}" }
      @controls = find_controls(graph, controls, needed)
      watch_limits
      @evaluator = Evaluator.new(budget: patience)
      @weights = {}
      @explorer = Explorer.new(@controls.map(&:count), @controls.map(&:kind?), @controls.map(&:start), Integer(seed))
      @seconds = 0.0
      @history = []
      @trouble = Hash.new(0)
    end

    # Tries designs for about this many seconds, at least one. => done?
    def work(seconds)
      t0 = last = now
      before = @seconds
      until done?
        tried = @explorer.step { |key| evaluate(key) }
        t = now
        @seconds = before + t - t0
        note(tried) if tried
        @finished = tried.nil?
        break if t - t0 + ((t - last) / 2) >= seconds # the next try would take it too far over

        last = t
      end
      done?
    end

    def done? = @stopped || @finished || @explorer.finished? || spent >= 1
    def stop = @stopped = true

    # Goes on after `stop` or after the budget ran out. A new budget counts from the very beginning.
    def resume(budget = nil)
      self.budget = budget if budget
      @stopped = false
      self
    end

    def controls = @controls.map { |c| { id: c.id, title: c.title, type: c.type, count: c.count } }
    def start = (d = ledger.tried[ledger.start]) && describe(d)
    def best = ledger.best && describe(ledger.best)

    # part: how much of the budget is used, 0 to 1. trouble: what most often went wrong, if anything did.
    def progress
      levels = ledger.tried.each_value.map(&:level).tally
      { tries: ledger.tried.size, seconds: @seconds, part: done? ? 1.0 : spent, combinations: ledger.combinations, best: ledger.best&.score,
        value: ledger.best&.value, allowed: ledger.best ? ledger.best.level.zero? : false, not_allowed: levels.fetch(1, 0), failed: levels.fetch(2, 0),
        trouble: @trouble.max_by { |_, n| n }&.first, history: @history }
    end

    # Up to n good designs that clearly differ, the best first. They come from the better half of all allowed designs,
    # and none is worse than the start.
    def top(n)
      from = ledger.tried[ledger.start]
      good = ledger.sort(ledger.tried.values.select { |d| d.level.zero? && (from.level.positive? || d.score <= from.score) })
      good = good.first([[good.size / 2, n].max, 400].min)
      peaks, others = good.each_with_index.partition { |d, i| good.first(i).none? { |b| alike?(b, d, DIFFERENT * 2) } }.map { |l| l.map(&:first) }
      chosen = (peaks + others).each_with_object([]) { |d, list| list << d if list.size < n && list.none? { |b| alike?(b, d, DIFFERENT) } }
      ledger.sort(chosen).map { |d| describe(d) }
    end

    private

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    def ledger = @explorer.ledger
    def title(id) = @graph[id.to_s]&.title || 'Recipe'
    def alike?(a, b, far) = a.key.each_index.all? { |i| ledger.apart(a.key, b.key, i) < far }

    def spent
      [@budget[:tries] ? ledger.tried.size / @budget[:tries].to_f : 0, @budget[:seconds] ? @seconds / @budget[:seconds] : 0].max.clamp(0.0, 1.0)
    end

    def budget=(budget)
      b = budget.is_a?(Hash) ? budget.transform_keys(&:to_sym).slice(:tries, :seconds).compact : { seconds: budget }
      raise CricketError, 'Give the search some seconds or tries, more than 0' unless b.any? && b.each_value.all? { |v| v.is_a?(Numeric) && v.positive? }

      @budget = b
    end

    def find_goal(graph, id)
      goals = graph.nodes.values.select { |n| n.type == 'goal' }
      if id
        n = graph.fetch(id)
        raise CricketError, "'#{n.title}' is not a Goal node" unless n.type == 'goal'

        return n.id
      end
      raise CricketError, 'Add a Goal node first and connect the number that must be improved' if goals.empty?
      raise CricketError, "There are #{goals.size} Goal nodes. Choose one: #{goals.map(&:id).join(', ')}" if goals.size > 1

      goals[0].id
    end

    def find_controls(graph, ids, needed)
      nodes = ids ? Array(ids).map { |id| graph.fetch(id) }.uniq : graph.published
      if ids
        odd = nodes.find { |n| !KINDS.include?(n.type) }
        raise CricketError, "'#{odd.title}' cannot be searched. Use sliders, on / offs and choices" if odd
        odd = nodes.find { |n| !n.publish }
        raise CricketError, "'#{odd.title}' is not in Entity Info. Publish it first" if odd
      end
      design = Array(graph[@goal].wires.dig('value', 'from')).flat_map { |r| Search.upstream(graph, Graph.split(r).first) }
      used = nodes.filter_map do |n|
        next leave_out(n, 'does not affect the goal') unless needed.include?(n.id)
        next leave_out(n, 'only sets a limit or the target') unless ids || design.include?(n.id)
        next leave_out(n, 'only sliders, on / offs and choices are searched') unless KINDS.include?(n.type)

        c = Control.new(n)
        c.count > 1 ? c : leave_out(n, 'has only one possible value')
      end
      return used if used.any?

      why = @left_out.map { |o| "#{o[:title]} #{o[:why]}" }.join('; ')
      raise CricketError, "No published slider, on / off or choice affects the goal, so there is nothing to search#{". #{why}" unless why.empty?}"
    end

    def leave_out(node, why)
      @left_out << { id: node.id, title: node.title, why: why }
      nil
    end

    def values(key) = @controls.each_with_index.to_h { |c, i| [c.id, c.at(key[i])] }

    def evaluate(key)
      values(key).each { |id, v| @graph[id].inputs['value'] = v }
      result = @evaluator.run(@graph, @context, only: @last)
      forget
      out = result.values[@goal]
      if out.nil?
        id, message = result.errors.find { |_, m| !m.start_with?('Waiting') } || result.errors.first
        [2, 0, nil, nil, [], "#{title(id)}: #{message}"]
      elsif !out[:score].is_a?(Numeric)
        [2, 0, nil, nil, [], "#{title(@goal)}: #{out[:score].nil? ? 'there is no value' : 'give it one aim and one target, not a list'}"]
      else
        spare = @spares.flat_map { |s| [result.values.dig(s, :result)].flatten.grep(Numeric) }
        [out[:broken].zero? ? 0 : 1, out[:broken], out[:score], out[:value], spare]
      end
    end

    # A limit only says yes or no. Where it comes from a comparison, a formula next to it tells by how much, so that the
    # search can see the edge coming. These formulas live in the search's own copy of the recipe.
    def watch_limits
      @spares = Array(@graph[@goal].wires.dig('must', 'from')).uniq.filter_map do |ref|
        spare_formulas(@graph[Graph.split(ref).first]).map { |inputs| @graph.add('type' => 'formula', 'inputs' => inputs).id }
      end.flatten
      @last = @spares.empty? ? @goal : @graph.add('type' => 'merge', 'inputs' => { 'a' => { 'from' => @goal }, 'b' => { 'from' => @spares } }).id
    end

    def spare_formulas(node)
      case node.type
      when 'compare'
        op = node.inputs.fetch('op', '>')
        return [] unless op.is_a?(String) && op.match?(/[<>]/)

        [{ 'formula' => op.start_with?('>') ? 'x - y' : 'y - x', 'x' => node.inputs['a'], 'y' => node.inputs['b'] }]
      when 'formula' then differences(node.inputs['formula'].to_s).map { |f| node.inputs.merge('formula' => f) }
      else []
      end
    end

    # "x >= 5 and y < 3" => ["(x) - (5)", "(3) - (y)"]. Nothing for anything less plain than that.
    def differences(text)
      return [] if text.match?(/\b(or|not)\b|\|\||!/)

      parts = text.split(/\band\b|&&/).map { |part| part.match(/\A([^<>=]+)([<>]=?)([^<>=]+)\z/)&.captures }
      return [] unless parts.all? { |p| p && p.values_at(0, 2).all? { |side| side.count('(') == side.count(')') } }

      parts.map { |left, op, right| op.start_with?('>') ? "(#{left}) - (#{right})" : "(#{right}) - (#{left})" }
    end

    # The evaluator keeps 600 results, which is too much when each is a large mesh. The last few designs are enough.
    def forget
      cache = @evaluator.cache
      cache.shift while cache.size > @graph.nodes.size * 6
      @weights = cache.to_h { |k, (outputs, _)| [k, @weights[k] || weight(outputs)] }
      total = @weights.each_value.sum
      total -= @weights[cache.shift[0]] while total > CACHE && cache.any?
    end

    def weight(v)
      case v
      when Hash then v.each_value.sum { |x| weight(x) }
      when Array then v[0].is_a?(Numeric) ? v.size : 1 + v.sum { |x| weight(x) }
      when Mesh then v.verts.size + v.faces.size
      when Curve then v.points.size
      when Surface then v.rows.sum(&:size)
      else 1
      end
    end

    def note(design)
      @trouble[design.trouble] += 1 if design.trouble
      return unless design.equal?(ledger.best)

      @history << { try: design.number, seconds: @seconds, score: design.score, value: design.value, allowed: design.level.zero? }
    end

    def describe(d) = { values: values(d.key), value: d.value, score: d.score, allowed: d.level.zero? }
  end
end
