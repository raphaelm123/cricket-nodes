# frozen_string_literal: true

# Text: cutting, joining and changing it, tables from a file, and colours as numbers.
module Cricket
  # Shared by the text nodes.
  module TextTools
    MOST = 1_000_000 # letters in one text
    SPACES = "\u00A0\u2007\u2009\u202F" # the special spaces that part thousands
    FRACTIONS = { '½' => '1/2', '⅓' => '1/3', '⅔' => '2/3', '¼' => '1/4', '¾' => '3/4', '⅛' => '1/8', '⅜' => '3/8', '⅝' => '5/8', '⅞' => '7/8' }.freeze
    SIGNS = { 'point' => '.', 'comma' => ',' }.freeze
    # What may follow a number: one word such as mm, sq ft or pcs., a sign such as % or ", or m2 and kg/m3.
    UNIT = /\A(?:[°%‰"'′″€$£¥]{1,2}[CF]?|(?:(?:sq|cu)\.? )?(?:\p{L}{0,8}(?:m|ft|in|yd)[23²³]|\p{L}{1,12})(?:\/(?:\p{L}{0,3}m[23²³]|\p{L}{1,8}))?\.?)\z/
    # sure: false when the text can be read in two ways, such as 1,250. sign: the decimal sign that is certain.
    Read = Struct.new(:number, :unit, :sure, :sign)

    module_function

    # Lets a person type a line break or a tab in a one-line box.
    def signs(text) = text.gsub('\n', "\n").gsub('\t', "\t")

    def limit(size)
      raise CricketError, "This makes a text of #{size} letters. At most #{MOST} are possible" if size > MOST
    end

    def split(text, how, separator, trim, skip_empty)
      return text.scan(/\X/) if how == 'letters'

      if how == 'lines' then parts = text.gsub(/\r\n?/, "\n").split("\n", -1)
      else
        sign = signs(separator)
        raise CricketError, 'Give the separator, for example a comma. To cut between all letters, set By to letters' if sign.empty?

        parts = text.index(sign) ? text.split(sign == ' ' ? / / : sign, -1) : [text]
      end
      parts = parts.map(&:strip) if trim
      skip_empty ? parts.reject { |p| p.strip.empty? } : parts
    end

    CAPITALS = { 'as they are' => :itself, 'ALL CAPITALS' => :upcase, 'small letters' => :downcase, 'First letter' => :capitalize }.freeze

    def capitals(text, way)
      way == 'Every Word' ? text.downcase.gsub(/(?<![\p{L}\p{N}'’])\p{L}/, &:upcase) : text.public_send(CAPITALS.fetch(way))
    end

    # ---- numbers in text -----------------------------------------------------------

    # => Read, or nil when the text is not one number.
    def number(text, decimal)
      s = text.tr(SPACES, ' ').tr('−–', '-').strip
      return if s.empty? || s.size > 60

      s = s.gsub(/[½⅓⅔¼¾⅛⅜⅝⅞]/) { |c| " #{FRACTIONS[c]}" }.tr('⁄', '/').sub(/\A([-+]?)\s+/, '\1')
      s = s.sub(/\A([-+]?)[€$£¥]\s*/, '\1')
      if (m = s.match(/\A([-+]?)(?:(\d+)(?:\s+|-))?(\d+)\s*\/\s*(\d+)(?!\d)\s*(.*)\z/m))
        return if m[4].to_i.zero? || !unit?(m[5])

        v = m[2].to_i + (m[3].to_i / m[4].to_f)
        return Read.new(whole(m[1] == '-' ? -v : v), m[5], true)
      end
      m = s.match(/\A([-+]?)((?:\d|[.,](?=\d))(?:\d|[.,](?=\d)|[ '’](?=\d{3}(?!\d)))*)[.,]?(e[-+]?\d{1,3}(?![\p{L}\d]))?\s*(.*)\z/im) or return
      return unless unit?(m[4])

      digits, sure, sign = plain(m[2], decimal)
      v = digits && "#{m[1]}#{digits}#{m[3]}".then { |t| digits.include?('.') || m[3] || digits.size > 15 ? t.to_f : t.to_i }
      Read.new(whole(v), m[4], sure, sign) if v && v.to_f.finite?
    end

    def unit?(text) = text.empty? || text.match?(UNIT)
    def whole(v) = v.is_a?(Float) && v == v.round && v.abs < 1e15 ? v.round : v

    # "1.250,5" => ["1250.5", certain?, the decimal sign if certain], or nil when the signs make no sense.
    def plain(s, decimal)
      gaps = s.match?(/[ '’]/)
      return if gaps && !s.match?(/\A\d{1,3}([ '’]\d{3})+(?:[.,]\d+)?\z/)

      s = s.gsub(/[ '’]/, '')
      used = s.scan(/[.,]/)
      return [s, true] if used.empty?

      last = used.last
      other = last == '.' ? ',' : '.'
      if used.uniq.size == 2
        front, back = s.split(last)
        return unless used.count(last) == 1 && thousands?(front, other)

        return ["#{front.delete(other)}.#{back}", true, last]
      end
      return thousands?(s, last) ? [s.delete(last), true, other] : nil if used.size > 1

      two_ways = !gaps && s.match?(/\A[1-9]\d{0,2}[.,]\d{3}\z/)
      return [s.tr(',', '.'), !two_ways, two_ways ? nil : last] unless two_ways && SIGNS[decimal] != last

      [s.delete(last), false]
    end

    def thousands?(s, sign) = s.match?(/\A\d{1,3}(?:#{Regexp.escape(sign)}\d{3})+\z/)

    # Reads many texts, and says once what could not be read. => the texts' Reads, in order
    def numbers(values, decimal, ctx, otherwise: nil, quiet: false)
      reads = values.map { |v| v.is_a?(Numeric) ? Read.new(v, '', true) : (v.is_a?(String) ? number(v, decimal) : nil) }
      lost = values.zip(reads).select { |_, r| r.nil? }.map { |v, _| v.is_a?(String) ? v : Coerce.describe(v) }
      if lost.any? && !(quiet && lost.size == values.size)
        shown = lost.uniq.first(3).map { |t| t.strip.empty? ? 'an empty text' : "'#{t.strip[0, 30]}'" }.join(', ')
        ctx.warn("#{lost.size} of #{values.size} #{lost.size == 1 ? 'is' : 'are'} not a number: #{shown}. #{otherwise ? 'Otherwise is used' : 'A gap is left'} there")
      end
      unsure = values.zip(reads).find { |_, r| r && !r.sure }
      sign = SIGNS[decimal]
      against = values.zip(reads).find { |_, r| r&.sign && r.sign != sign } if unsure
      if against
        ctx.warn("'#{unsure[0].strip[0, 30]}' was read as #{Coerce.text(unsure[1].number)}, but '#{against[0].strip[0, 30]}' " \
                 "has a #{SIGNS.key(against[1].sign)} as decimal sign. Check Decimal sign")
      end
      reads
    end

    # ---- tables ----------------------------------------------------------------------

    # Which column a person means: its heading, or its number counted from 0.
    def column(wanted, headings, wide, ctx)
      key = Coerce.text(wanted).strip
      same = headings.each_index.select { |k| headings[k].strip.casecmp?(key) }
      ctx.warn("#{same.size} columns are called '#{key}'. The first is used. Give its number to use another") if same.size > 1
      return same[0] if same.any?

      n = key.to_i
      return n % wide if key.match?(/\A-?\d{1,9}\z/) && n.between?(-wide, wide - 1)

      known = headings.reject { |h| h.strip.empty? }
      names = known.any? ? ". The headings are: #{known.first(12).join(', ')}#{' and more' if known.size > 12}" : ''
      raise CricketError, "There is no column '#{key[0, 40]}'. The table has #{wide}, counted from 0#{names}"
    end

    # ---- colours ---------------------------------------------------------------------

    # hue in degrees, strength and lightness from 0 to 100 => red, green, blue from 0 to 255
    def rgb(hue, strength, lightness)
      l = lightness / 100.0
      a = strength / 100.0 * [l, 1 - l].min
      [0, 8, 4].map do |n|
        k = (n + (hue % 360 / 30.0)) % 12
        (255 * (l - (a * [k - 3, 9 - k, 1].min.clamp(-1, 1)))).round.clamp(0, 255)
      end
    end

    def hsl(rgb)
      r, g, b = rgb.map { |v| v / 255.0 }
      lo, hi = [r, g, b].minmax
      d = hi - lo
      l = (lo + hi) / 2
      return [0.0, 0.0, l * 100] if d.zero?

      h = if hi == r then ((g - b) / d) % 6
          elsif hi == g then ((b - r) / d) + 2
          else ((r - g) / d) + 4
          end
      [h * 60, [d / (1 - ((2 * l) - 1).abs) * 100, 100.0].min, l * 100]
    end
  end

  node 'split_text', 'Split text', category: 'Lists', keywords: %w[string cut separator delimiter comma words lines characters letters explode parse],
       doc: 'Cuts a text into a list of pieces: at a separator, line by line, or into single letters.' do
    input :text, :text
    input :by, :text, default: 'separator', options: %w[separator lines letters]
    input :separator, :text, default: ',', doc: 'One or more signs to cut at. \n is a line break and \t a tab'
    input :trim, :bool, default: true, label: 'Cut spaces', doc: 'Takes away the spaces round each piece'
    input :skip_empty, :bool, default: false, doc: 'Leaves out pieces with nothing in them'
    output :pieces, :text, access: :list
    compute { |i| TextTools.split(i[:text], i[:by], i[:separator], i[:trim], i[:skip_empty]) }
  end

  node 'join_text', 'Join text', category: 'Lists', keywords: %w[string concatenate combine merge separator glue comma],
       doc: "Makes one text of a list, with a separator between the items. Numbers can go in too.#{EACH_ROW}" do
    input :list, :text, access: :list
    input :separator, :text, default: ', ', doc: 'Goes between the items. \n is a line break and \t a tab'
    output :text, :text
    compute do |i|
      sign = TextTools.signs(i[:separator])
      TextTools.limit(i[:list].sum(&:size) + (sign.size * i[:list].size))
      i[:list].join(sign)
    end
  end

  node 'replace_text', 'Replace text', category: 'Lists', keywords: %w[string find substitute swap change case upper lower uppercase lowercase capitals remove],
       doc: 'Finds a piece of text and puts another in its place, everywhere. It can also change the capitals of the result.' do
    input :text, :text
    input :find, :text, default: '', doc: 'Exactly these signs. Leave it empty to change only the capitals'
    input :replace, :text, default: '', label: 'Replace with', doc: 'Leave it empty to remove what was found'
    input :ignore_capitals, :bool, default: false, doc: 'Also finds "Oak" when you look for "oak"'
    input :capitals, :text, default: 'as they are', options: [*TextTools::CAPITALS.keys, 'Every Word']
    output :text, :text
    output :found, :int, doc: 'How many times it was found'
    compute do |i|
      find = TextTools.signs(i[:find])
      put = TextTools.signs(i[:replace])
      look = i[:ignore_capitals] ? /#{Regexp.escape(find)}/i : find
      n = find.empty? ? 0 : i[:text].scan(look).size
      TextTools.limit(i[:text].size + (n * [put.size - find.size, 0].max))
      { text: TextTools.capitals(n.zero? ? i[:text] : i[:text].gsub(look) { put }, i[:capitals]), found: n }
    end
  end

  node 'text_to_number', 'Text to numbers', category: 'Lists', keywords: %w[string parse convert value integer decimal comma fraction unit thousands],
       doc: 'Reads the number in each text: "1,250.5", "1.250,5", "12 mm" or "3/4". The unit is not converted: "2 m" gives 2.' do
    input :text, :any, access: :tree, doc: 'One text or many, in any grouping'
    input :decimal, :text, default: 'point', options: TextTools::SIGNS.keys, label: 'Decimal sign',
                           doc: 'Only matters where both are possible: with point "1,250" is 1250, with comma it is 1.25'
    input :otherwise, :number, required: false, doc: 'Used for a text that is not a number. Leave it out to get a gap'
    output :number, :number
    output :unit, :text, doc: 'What follows the number, such as mm'
    output :is_number, :bool, doc: 'Ready for Filter'
    compute do |i, ctx|
      flat = [i[:text]].flatten
      reads = TextTools.numbers(flat, i[:decimal], ctx, otherwise: i[:otherwise])
      put = lambda do |list|
        n = -1
        walk = ->(v) { v.is_a?(Array) ? v.map(&walk) : list[n += 1] }
        walk.(i[:text])
      end
      { number: put.(reads.map { |r| r ? r.number : i[:otherwise] }), unit: put.(reads.map { |r| r ? r.unit : '' }), is_number: put.(reads.map { |r| !r.nil? }) }
    end
  end

  node 'table_file', 'Table from a file', category: 'Controls', keywords: %w[excel csv tsv xlsx spreadsheet import read data sheet rows columns schedule],
       doc: 'A table from Excel (.xlsx) or a CSV file; of a workbook, the first sheet. A copy is kept in the recipe, so the file itself is not needed ' \
            'later. Choose the file again after changing it. Take out one column with Column of a table.' do
    input :data, :any, access: :tree, required: false, wire: false, label: 'Table', doc: 'A copy, kept in this recipe: {"rows": [["Name", "Width"], ["A", 400]]}'
    input :name, :text, default: '', wire: false, label: 'File', doc: 'Name of the file it came from'
    input :heading, :bool, default: true, label: 'Headings', doc: 'The first row holds the names of the columns'
    input :skip, :int, default: 0, min: 0, label: 'Skip rows', doc: 'Rows to leave out at the top, such as a title. Empty rows do not count'
    output :headings, :text, access: :list, doc: 'Without headings: A, B, C and so on'
    output :rows, :text, access: :grid, doc: 'One list of texts for each row, without the headings'
    output :columns, :text, access: :grid, doc: 'The same, column by column'
    output :row_count, :int, label: 'Number of rows'
    output :column_count, :int, label: 'Number of columns'
    compute do |i, ctx|
      all = TableFile.rows(i[:data])
      ctx.warn('No file is chosen yet, so a small sample table is used') unless all
      ctx.warn(Coerce.text(i[:data]['note'])) if i[:data].is_a?(Hash) && i[:data]['note']
      all ||= TableFile::SAMPLE
      all = i[:skip] >= all.size ? [] : all.drop(i[:skip])
      raise CricketError, "Skip rows is #{i[:skip]}, which leaves no rows" if all.empty?

      wide = all[0].size
      heads = i[:heading] ? all[0] : Array.new(wide, '')
      rows = i[:heading] ? all.drop(1) : all
      ctx.warn('There are no rows below the headings') if rows.empty?
      { headings: heads.each_with_index.map { |h, k| h.empty? ? TableFile.letters(k) : h }, rows: rows, columns: Array.new(wide) { |k| rows.map { |r| r[k] } },
        row_count: rows.size, column_count: wide }
    end
  end

  node 'table_column', 'Column of a table', category: 'Lists', keywords: %w[excel csv spreadsheet field heading header pick get data],
       doc: 'Takes one column out of the rows of a table, as text and as numbers. Wire in Rows and Headings of Table from a file.' do
    input :rows, :any, access: :grid
    input :headings, :text, access: :list, default: []
    input :column, :text, default: '0', doc: 'The heading, capitals do not matter; or the number of the column: 0 is the first and -1 the last'
    input :decimal, :text, default: 'point', options: TextTools::SIGNS.keys, label: 'Decimal sign',
                           doc: 'Only matters where both are possible: with point "1,250" is 1250, with comma it is 1.25'
    input :otherwise, :number, required: false, doc: 'Used where the cell is not a number. Leave it out to get a gap'
    output :text, :text, access: :list
    output :numbers, :number, access: :list
    compute do |i, ctx|
      rows = i[:rows].map { |r| r.is_a?(Array) ? r : [r] }
      wide = [rows.map(&:size).max || 0, i[:headings].size].max
      raise CricketError, 'The table is empty' if wide.zero?

      k = TextTools.column(i[:column], i[:headings], wide, ctx)
      cells = rows.map { |r| r[k].nil? ? '' : r[k] }
      reads = TextTools.numbers(cells, i[:decimal], ctx, otherwise: i[:otherwise], quiet: true)
      { text: cells.map { |c| Coerce.text(c) }, numbers: reads.map { |r| r ? r.number : i[:otherwise] } }
    end
  end

  node 'colour_from_numbers', 'Colour from numbers', category: 'Finish', keywords: %w[color rgb hsl hue saturation red green blue mix create wheel],
       doc: 'Makes a colour from red, green and blue, or from hue, strength and lightness. Every different colour becomes a material in SketchUp.' do
    input :from, :text, default: 'red, green, blue', options: ['red, green, blue', 'hue, strength, lightness'], label: 'Made from'
    input :red, :number, default: 200, min: 0, max: 255
    input :green, :number, default: 120, min: 0, max: 255
    input :blue, :number, default: 60, min: 0, max: 255
    input :hue, :number, default: 25, doc: 'Place on the colour wheel in degrees: 0 red, 120 green, 240 blue, 360 red again'
    input :strength, :number, default: 60, min: 0, max: 100, doc: '0 is grey, 100 is the pure colour'
    input :lightness, :number, default: 50, min: 0, max: 100, doc: '0 is black, 50 the colour itself, 100 white'
    output :colour, :color
    compute do |i|
      c = i[:from].start_with?('red') ? [i[:red], i[:green], i[:blue]] : TextTools.rgb(i[:hue], i[:strength], i[:lightness])
      format('#%02x%02x%02x', *c.map(&:round))
    end
  end

  node 'colour_to_numbers', 'Colour to numbers', category: 'Finish', keywords: %w[color rgb hsl hue saturation red green blue split deconstruct read],
       doc: 'Takes a colour apart: red, green and blue, and also hue, strength and lightness. Of a material it reads the colour.' do
    input :colour, :color
    output :red, :int, doc: '0 to 255'
    output :green, :int, doc: '0 to 255'
    output :blue, :int, doc: '0 to 255'
    output :hue, :number, doc: '0 to 360 degrees. A grey has 0'
    output :strength, :number, doc: '0 to 100'
    output :lightness, :number, doc: '0 to 100'
    compute do |i|
      c = Palette.rgb(Matter.read(i[:colour])&.hex || i[:colour])
      { red: c[0], green: c[1], blue: c[2] }.merge(%i[hue strength lightness].zip(TextTools.hsl(c)).to_h)
    end
  end
end
