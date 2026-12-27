# frozen_string_literal: true

module Cricket
  # Equal values, for Group by key, Clean list and Look up in a table.
  module DataTools
    COLOUR = /\A#\h{6}(?:\h{2})?\z/
    BLANK = /\A[[:space:]]*\z/

    module_function

    # How far apart two numbers may be and still count as one. Always less than 1, so whole numbers stay apart.
    def noise(v) = (v.abs * 1e-12).clamp(1e-9, 1e-3)

    def gap?(v) = v.nil? || (v.is_a?(Float) && !v.finite?)

    # For each value the position of the first one that is equal, or nil for a gap. A shape is only equal to itself.
    def same(values)
      first = {}
      out = values.each_with_index.map { |v, k| first[plain(v)] ||= k unless gap?(v) || v.is_a?(Numeric) }
      groups = []
      values.each_index.select { |k| values[k].is_a?(Numeric) && !gap?(values[k]) }.sort_by { |k| [values[k], k] }.each do |k|
        low = groups.any? && values[groups.last[0]]
        low && values[k] - low <= noise(low) ? groups.last << k : groups << [k]
      end
      groups.each { |g| g.min.then { |f| g.each { |k| out[k] = f } } }
      out
    end

    def plain(v)
      case v
      when String then v.match?(COLOUR) ? v.downcase : v
      when V3 then v + V3::O # -0 is 0
      when Frame then [v.origin + V3::O, v.x + V3::O, v.y + V3::O]
      else v
      end
    end

    # Lists of lists row by row, as the evaluator does it, but gaps stay where they are, so that positions keep their meaning.
    # The block gets plain lists and returns { output => value }.
    def by_row(lists, &work)
      lists = lists.transform_values { |l| l.is_a?(Array) ? l : [l] }
      deep = lists.select { |_, l| l.any?(Array) }
      return work.(*lists.values) if deep.empty?

      sizes = deep.transform_values(&:size).reject { |_, n| n == 1 }
      if sizes.values.uniq.size > 1
        raise CricketError, "The lists have different numbers of rows: #{sizes.map { |name, n| "#{name} has #{n}" }.join(', ')}"
      end

      rows = Array.new(sizes.values.first || 1) do |i|
        by_row(lists.to_h { |name, l| [name, deep.key?(name) ? [l.size == 1 ? l[0] : l[i]].compact.flatten(1) : l] }, &work)
      end
      rows[0].keys.to_h { |o| [o, rows.map { |r| r[o] }] }
    end

    # ---- groups ----------------------------------------------------------------------

    # => { groups:, keys:, counts:, index: }
    def group(list, keys, sorted, ctx)
      odd = keys.find { |k| ![nil, true, false].include?(k) && !k.is_a?(String) && !k.is_a?(Numeric) }
      raise CricketError, "A key must be a text, a number, a colour or yes or no, not #{Coerce.describe(odd)}" if odd

      first = same(keys)
      lost = first.count(nil)
      ctx.warn("#{lost} of #{list.size} items #{lost == 1 ? 'has' : 'have'} no key and #{lost == 1 ? 'is' : 'are'} left out") if lost.positive?
      at = (0...list.size).group_by { |k| first[k] }.reject { |k, _| k.nil? }
      at = at.sort_by { |k, _| [rank(keys[k]), k] } if sorted
      at = at.to_a
      { groups: at.map { |_, ks| ks.map { |k| list[k] } }, keys: at.map { |k, _| keys[k] }, counts: at.map { |_, ks| ks.size }, index: at.map(&:last) }
    end

    # Numbers from low to high, then texts from A to Z with 2 before 10, then no and yes.
    def rank(key)
      case key
      when Numeric then [0, key]
      when Coerce::NUMBER then [0, key.to_f]
      when String then [1, key.downcase.scan(/\d+|\D+/).map { |s| s.match?(/\d/) ? [0, s.to_i, ''] : [1, 0, s] }]
      else [2, key ? 1 : 0]
      end
    end

    # ---- cleaning --------------------------------------------------------------------

    # => the positions of what stays
    def keep(list, empty_text:, zeros:, repeats:)
      left = list.each_index.reject do |k|
        v = list[k]
        broken?(v) || (empty_text && v.is_a?(String) && v.match?(BLANK)) || (zeros && v.is_a?(Numeric) && v.abs <= 1e-9)
      end
      return left unless repeats

      same(left.map { |k| list[k] }).each_with_index.select { |f, n| f == n }.map { |_, n| left[n] }
    end

    def broken?(v)
      case v
      when V3 then !v.finite?
      when Curve then v.points.empty?
      when Mesh then v.faces.empty?
      when Surface then v.rows.empty?
      else gap?(v)
      end
    end

    # ---- looking up ------------------------------------------------------------------

    # One column of a table, ready for many questions.
    class Lookup
      EXACT = 'exact'
      LOOSE = 'ignoring capitals and spaces'
      BELOW = 'nearest below'
      WAYS = [EXACT, LOOSE, BELOW].freeze

      def initialize(cells, way, decimal, name, ctx)
        @cells = cells
        @way = way
        @decimal = decimal
        @name = name
        @texts = {}
        @numbers = []
        way == BELOW ? read_steps(ctx) : cells.each_with_index { |c, k| add(c, k) }
        @numbers.sort!
      end

      # => the numbers of all rows that fit, in order
      def rows(key)
        case key
        when String
          return [] if key.match?(BLANK)
          return below(TextTools.number(key, @decimal)&.number) if @way == BELOW

          typed = key.match?(Coerce::NUMBER) ? near(Coerce.number(key)).select { |k| @cells[k].is_a?(Numeric) } : []
          ((@texts[plain(key)] || []) | typed).sort
        when Numeric then @way == BELOW ? below(key) : near(key)
        when true, false then @way == BELOW ? [] : @texts[plain(key.to_s)] || []
        else raise CricketError, "Look for a text or a number, not #{Coerce.describe(key)}"
        end
      end

      # Why nothing was found, and what to do. Only says what was looked for, not what else is in the table.
      def missing(keys)
        said = keys.map { |k| Lookup.say(k) }.uniq
        names = "#{said.first(3).join(', ')}#{" and #{said.size - 3} more" if said.size > 3}"
        odd = keys.find { |k| !k.is_a?(Numeric) && !(k.is_a?(String) && TextTools.number(k, @decimal)) } if @way == BELOW
        why = if odd then "To find the nearest below, look for a number. #{Lookup.say(odd)} is not one"
              elsif @way == BELOW && @numbers.any? then "#{names} is below the lowest number in the column #{@name}"
              else "There is no row for #{names} in the column #{@name}"
              end
        near = @way == EXACT && keys.all? { |k| Lookup.new(@cells, LOOSE, @decimal, @name, nil).rows(k).any? }
        "#{why}. #{near ? "It is there with other capitals or spaces: set Match to '#{LOOSE}'" : 'Check it, or fill in Otherwise'}"
      end

      def self.say(key) = key.is_a?(String) ? (key.match?(BLANK) ? 'an empty text' : "'#{key.strip[0, 30]}'") : Coerce.text(key)

      private

      def plain(text) = @way == LOOSE ? text.downcase(:fold).gsub(/[[:space:]]+/, '') : text

      def add(cell, k)
        return @numbers << [cell, k] if cell.is_a?(Numeric)

        text = Coerce.text(cell)
        return if text.match?(BLANK)

        (@texts[plain(text)] ||= []) << k
        r = TextTools.number(text, @decimal)
        @numbers << [r.number, k] if r && r.unit.empty?
      end

      def read_steps(ctx)
        cells = @cells.each_with_index.reject { |c, _| c.is_a?(String) && c.match?(BLANK) }
        good = cells.select { |c, _| c.is_a?(Numeric) || (c.is_a?(String) && TextTools.number(c, @decimal)) }
        raise CricketError, "The column #{@name} has no numbers, so there is no nearest one. Choose another column or another Match" if good.empty? && cells.any?

        lost = cells.size - good.size
        ctx.warn("#{lost} of #{cells.size} cells in the column #{@name} #{lost == 1 ? 'is not a number and is' : 'are not numbers and are'} skipped") if lost.positive?
        reads = TextTools.numbers(good.map(&:first), @decimal, ctx) # says so when 1,250 can be read in two ways
        @numbers = reads.zip(good).map { |r, (_, k)| [r.number, k] }
      end

      def near(v)
        t = DataTools.noise(v)
        from = @numbers.bsearch_index { |n, _| n >= v - t } or return []
        @numbers[from..].take_while { |n, _| n <= v + t }.map(&:last).sort
      end

      def below(v)
        return [] if v.nil?

        past = @numbers.bsearch_index { |n, _| n > v + DataTools.noise(v) } || @numbers.size
        past.zero? ? [] : near(@numbers[past - 1][0])
      end
    end
  end
end
