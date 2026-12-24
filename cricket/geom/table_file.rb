# frozen_string_literal: true

require 'zlib'

module Cricket
  # Reads a table from the bytes of a CSV, TSV, TXT or .xlsx file, and checks a table that is kept in a recipe.
  # SketchUp's Ruby has no csv, rexml or rubyzip, so the little that is needed of them is here.
  # A file can come from anywhere: every size is limited and nothing outside the file is ever looked at.
  #
  # The value kept in a recipe: { 'rows' => [['Name', 'Width'], ['A', '400']] }, and for a workbook also
  # 'sheet' (the name of the sheet), 'sheets' (how many there are) and sometimes 'note' (what a person should know).
  module TableFile
    MOST_CELLS = 20_000
    MOST_TEXT = 2_000_000 # letters in the whole table
    MOST_BYTES = 20_000_000
    MOST_UNPACKED = 60_000_000 # of all parts of a workbook that are read, together
    MOST_STEPS = 1_500_000 # empty cells and tags looked at
    SEPARATORS = ["\t", ';', '|', ','].freeze # in order of trust: a comma is often a decimal sign
    ADVICE = 'Save it as .xlsx or CSV, and choose it again'
    SAMPLE = [%w[Name X Y Height Colour], %w[Oak 0 0 900 #8f3b22], %w[Birch 700 150 1400 #cf9d63], %w[Pine 1300 -200 1900 #3d6b46],
              %w[Maple 1900 250 1200 #c8693a], %w[Willow 2600 0 650 #7d9f55]].freeze

    module_function

    # => the value for the input "data" of table_file
    def read(bytes, name = '')
      bytes = bytes.to_s.b
      stop(name, 'is empty') if bytes.empty?
      stop(name, "is larger than #{MOST_BYTES / 1_000_000} MB. Keep only the table you need") if bytes.bytesize > MOST_BYTES

      if bytes.start_with?("PK\x03\x04".b, "PK\x05\x06".b) then Workbook.new(bytes, name).read
      elsif bytes.start_with?("\xD0\xCF\x11\xE0".b) then stop(name, "is an old Excel file (.xls) or is protected with a password. Open it in Excel and save it as .xlsx without a password, or as CSV")
      elsif bytes.start_with?('%PDF', '{\rtf', "\x89PNG".b, "\xFF\xD8\xFF".b) then stop(name, "is not a table. #{ADVICE}")
      else
        text = decode(bytes) or stop(name, "is not a table that can be read. #{ADVICE}")
        stop(name, "is a web page or XML, not a table. Open it in Excel. #{ADVICE}") if text.match?(/\A\s*<(?:!doctype|html|\?xml|table|\w+:?\w*[\s>])/i)

        { 'rows' => tidy(separated(text, name), name) }
      end
    end

    # The kept value => rows of text, all equally long. nil when there is no table yet.
    # Besides the value of `read`, plain rows and the text of a CSV file will do.
    def rows(data)
      data = data['rows'] if data.is_a?(Hash)
      return if data.nil? || data == [] || data == [[]]

      if data.is_a?(String)
        return if data.strip.empty? || data.start_with?('(') # Claude gets "(kept ...)" in place of a table

        data = read(data, 'This text')['rows']
      end
      fine = data.is_a?(Array) && data.all? { |r| r.is_a?(Array) && r.none? { |c| c.is_a?(Array) || c.is_a?(Hash) } }
      raise CricketError, 'The table must be a list of rows, such as {"rows": [["Name", "Width"], ["A", 400]]}' unless fine

      wide = data.map(&:size).max
      check(data.size, wide, 'This table')
      return if wide.zero?

      data.map { |r| Array.new(wide) { |k| cell(r[k]) } }
    end

    def cell(v)
      case v
      when nil then ''
      when Float then number(v)
      else Coerce.text(v)
      end
    end

    # A, B ... Z, AA: how spreadsheets call their columns.
    def letters(index)
      out = +''
      n = index + 1
      while n.positive?
        n, r = (n - 1).divmod(26)
        out.prepend((65 + r).chr)
      end
      out
    end

    # 15 figures, as Excel shows them: 0.30000000000000004 is 0.3.
    def number(value)
      return value.to_i.to_s if value == value.round && value.abs < 1e15

      # 1.125 could also be read as 1125 where the point parts thousands. 1.1250 cannot.
      format('%.15g', value).sub(/\A(-?[1-9]\d{0,2}\.\d{3})\z/, '\10')
    end

    def stop(name, why) = raise(CricketError, "#{name.to_s.empty? ? 'This file' : name.to_s.scrub('?')[0, 80]} #{why}")

    def check(rows, columns, name)
      return if rows * columns <= MOST_CELLS

      stop(name, "holds a table of #{rows} rows and #{columns} columns. At most #{MOST_CELLS} cells fit in a recipe. Keep only what you need, " \
                 'and look for a stray value far below or to the right of it')
    end

    def too_much(name) = stop(name, "holds too much. At most #{MOST_CELLS} cells with #{MOST_TEXT} letters fit in a recipe. Keep only what you need")

    # Leaves out empty rows, and empty columns round the table.
    # cells: one { column => text } for each row
    def tidy(cells, name)
      cells = cells.map { |r| r.transform_values { |t| plain(t) }.reject { |_, t| t.empty? } }.reject(&:empty?)
      stop(name, 'has nothing in it') if cells.empty?

      first = cells.map { |r| r.keys.min }.min
      check(cells.size, cells.map { |r| r.keys.max }.max - first + 1, name)
      stop(name, "holds too much text. #{MOST_TEXT} letters is the most") if cells.sum { |r| r.each_value.sum(&:size) } > MOST_TEXT

      cells.map { |r| Array.new(r.keys.max - first + 1) { |k| r[k + first] || '' } }
    end

    def plain(text) = text.gsub(/\r\n?/, "\n").gsub(/[\u0000-\u0008\u000B-\u001F\u007F\uFEFF]/, '').strip

    # ---- text ----------------------------------------------------------------------------

    # Bytes in one of the usual ways of writing text => UTF-8, or nil.
    def decode(bytes)
      if bytes.start_with?("\xEF\xBB\xBF".b) then return bytes.byteslice(3..).force_encoding('UTF-8').scrub('?')
      elsif bytes.start_with?("\xFF\xFE".b) then return wide(bytes.byteslice(2..), 'v*')
      elsif bytes.start_with?("\xFE\xFF".b) then return wide(bytes.byteslice(2..), 'n*')
      end

      head = bytes.byteslice(0, 2000)
      if head.include?("\0")
        # In UTF-16 without a mark, nearly every other byte of plain letters is zero.
        odd, even = head.bytes.each_with_index.partition { |_, k| k.odd? }.map { |l| l.count { |b, _| b.zero? } / [l.size, 1].max.to_f }
        return wide(bytes, 'v*') if odd > 0.4 && even < 0.1
        return wide(bytes, 'n*') if even > 0.4 && odd < 0.1

        return
      end
      text = bytes.dup.force_encoding('UTF-8')
      text.valid_encoding? ? text : bytes.dup.force_encoding('Windows-1252').encode('UTF-8', invalid: :replace, undef: :replace, replace: '?')
    end

    def wide(bytes, order) = bytes.unpack(order).pack('n*').force_encoding('UTF-16BE').encode('UTF-8', invalid: :replace, undef: :replace, replace: '?')

    # => one { column => text } for each line
    def separated(text, name)
      s = text.b # all signs that matter are plain ASCII, and places in bytes are found at once
      first = s[/\A"?sep=([;,|\t])"?\r?\n/n, 1] # written by and for Excel
      if first then s = s.byteslice(s.index("\n") + 1..)
      else first = separator(s)
      end
      found = 0
      out = lines(s.freeze, first, name) { |t| found += 1 unless t.empty?; too_much(name) if found > MOST_CELLS }
      out.map { |r| r.each_with_index.reject { |t, _| t.empty? }.to_h { |t, k| [k, t.dup.force_encoding('UTF-8').scrub('?')] } }
    end

    # The sign that cuts most lines into the same number of pieces.
    def separator(s)
      head = s.byteslice(0, 60_000)
      head = head.byteslice(0, head.rindex("\n") || head.bytesize) if head.bytesize < s.bytesize
      score = SEPARATORS.to_h do |c|
        next [c, 0] unless head.include?(c)

        sizes = lines(head, c, '', 100).reject { |r| r.all?(&:empty?) }.map(&:size)
        n, times = sizes.tally.max_by { |k, t| [k > 1 ? t : 0, k] }
        [c, n.to_i > 1 ? times / sizes.size.to_f * (c == ',' ? 0.85 : 1) : 0]
      end
      best = score.values.max
      best.zero? ? ',' : score.key(best)
    end

    # Cuts text into lines of cells. A cell in quotes may hold separators and line breaks, and "" for a quote.
    def lines(s, separator, name, most = nil)
      stops = /[#{Regexp.escape(separator)}\r\n]/n
      out = []
      row = []
      at = 0
      steps = 0
      open = 0
      while at < s.bytesize
        too_much(name) if (steps += 1) > MOST_STEPS
        cell = nil
        start = at
        start += 1 while s.getbyte(start) == 32
        if s.getbyte(start) == 34 && open < 50
          stop_at = quoted_end(s, start + 1)
          if stop_at
            cell = s.byteslice(start + 1, stop_at - start - 1).gsub('""', '"')
            at = stop_at + 1
          else open += 1 # a lone quote, such as an inch sign: read it as it stands
          end
        end
        to = s.index(stops, at) || s.bytesize
        cell = "#{cell}#{s.byteslice(at, to - at)}"
        yield cell if block_given?
        row << cell
        at = to + 1
        sign = s.getbyte(to)
        if sign == separator.ord
          row << '' if at >= s.bytesize
          next
        end
        at += 1 if sign == 13 && s.getbyte(at) == 10
        out << row
        row = []
        return out if most && out.size >= most
      end
      out << row unless row.empty?
      out
    end

    def quoted_end(s, at)
      while (at = s.index('"', at))
        return at unless s.getbyte(at + 1) == 34

        at += 2
      end
    end

    # ---- workbooks -----------------------------------------------------------------------

    # The parts of a .zip file, unpacked one by one within limits.
    class Zip
      Entry = Struct.new(:flags, :method, :crc, :packed, :size, :at)

      def initialize(bytes, name)
        @bytes = bytes
        @name = name
        @left = MOST_UNPACKED
        @entries = {}
        list
      end

      def include?(path) = @entries.key?(path)
      def broken = TableFile.stop(@name, "is damaged and cannot be read. Open it in Excel. #{ADVICE}")

      def part(path)
        e = @entries[path] or return
        TableFile.stop(@name, 'is protected with a password. Save it without one, or as CSV') if e.flags.odd?
        broken unless e.at + 30 <= @bytes.bytesize && @bytes.byteslice(e.at, 4) == "PK\x03\x04".b

        a, b = @bytes.byteslice(e.at + 26, 4).unpack('vv')
        from = e.at + 30 + a + b
        broken if from + e.packed > @bytes.bytesize

        out = e.method == 8 ? inflate(from, e.packed) : @bytes.byteslice(from, e.packed)
        broken unless [0, 8].include?(e.method) && Zlib.crc32(out) == e.crc
        spend(out.bytesize) if e.method.zero?
        out
      rescue Zlib::Error
        broken
      end

      private

      def list
        tail = [@bytes.bytesize - 65_557, 0].max
        last = @bytes.rindex("PK\x05\x06".b)
        broken unless last && last >= tail && last + 22 <= @bytes.bytesize

        count, _, at = @bytes.byteslice(last + 10, 10).unpack('vVV')
        count.times do
          broken if at + 46 > @bytes.bytesize
          h = @bytes.byteslice(at, 46)
          broken unless h.start_with?("PK\x01\x02".b)

          flags, method, _, crc, packed, size, n, extra, note = h.byteslice(8, 26).unpack('vvVVVVvvv')
          from = h.byteslice(42, 4).unpack1('V')
          name = @bytes.byteslice(at + 46, n).to_s.force_encoding('UTF-8').scrub('?').tr('\\', '/')
          size, packed, from = large(@bytes.byteslice(at + 46 + n, extra).to_s, size, packed, from) if [size, packed, from].include?(0xFFFFFFFF)
          @entries[name] ||= Entry.new(flags, method, crc, packed, size, from)
          at += 46 + n + extra + note
        end
      end

      # Some programs write even small sizes in the long form.
      def large(extra, *sizes)
        while extra.bytesize >= 4
          tag, n = extra.unpack('vv')
          if tag == 1
            long = extra.byteslice(4, n).unpack('Q<*')
            return sizes.map { |v| v == 0xFFFFFFFF ? long.shift || broken : v }
          end
          extra = extra.byteslice(4 + n..).to_s
        end
        broken
      end

      def inflate(at, size)
        z = Zlib::Inflate.new(-Zlib::MAX_WBITS)
        out = +''.b
        take = lambda do |piece|
          spend(piece.bytesize)
          out << piece
        end
        stop_at = at + size
        while at < stop_at && !z.finished?
          n = [stop_at - at, 16_384].min
          z.inflate(@bytes.byteslice(at, n), &take)
          at += n
        end
        broken unless z.finished?
        out
      ensure
        z&.close
      end

      # What a part says about its own size is not to be trusted, so this counts what really comes out.
      def spend(n)
        @left -= n
        TableFile.stop(@name, "unpacks to more than #{MOST_UNPACKED / 1_000_000} MB. Copy the table you need to a new workbook") if @left.negative?
      end
    end

    # Goes through the tags and texts of an XML file, in order. No entities of its own, no outside files.
    class Xml
      TAG = /\G<(\/?)([^\s\/>"'=<]+)((?:[^>"']|"[^"]*"|'[^']*')*+)>/n
      SIGNS = { 'amp' => '&', 'lt' => '<', 'gt' => '>', 'quot' => '"', 'apos' => "'" }.freeze

      def self.attributes(text)
        text.scan(/([^\s=\/"']+)\s*=\s*(?:"([^"]*)"|'([^']*)')/n).to_h { |k, a, b| [k.split(':').last, plain(a || b)] }
      end

      def self.plain(text)
        s = text.dup.force_encoding('UTF-8').scrub('?')
        return s unless s.include?('&')

        s.gsub(/&(#x\h{1,6}|#\d{1,7}|[a-z]{2,4});/) do |all|
          key = Regexp.last_match(1)
          next SIGNS[key] || all unless key.start_with?('#')

          code = key[1] == 'x' ? key[2..].hex : key[1..].to_i
          code.between?(1, 0x10FFFF) && !code.between?(0xD800, 0xDFFF) ? [code].pack('U') : '?'
        end
      end

      def initialize(bytes, name, &broken)
        utf16 = bytes.start_with?("\xFF\xFE".b, "\xFE\xFF".b)
        @s = (utf16 ? TableFile.decode(bytes).b : bytes).freeze # frozen, so that a match does not copy it
        @name = name
        @broken = broken
      end

      # Yields kind (:open, :close, :text), the name without its prefix or the text, the attributes as text, and whether the tag closes itself.
      def each
        at = 0
        steps = 0
        while (tag = @s.index('<', at))
          TableFile.too_much(@name) if (steps += 1) > MOST_STEPS
          yield :text, Xml.plain(@s.byteslice(at, tag - at)) if tag > at
          case @s.getbyte(tag + 1)
          when 33 # !
            if @s.byteslice(tag, 4) == '<!--' then at = past('-->', tag)
            elsif @s.byteslice(tag, 9) == '<![CDATA['
              at = past(']]>', tag)
              yield :text, @s.byteslice(tag + 9, at - tag - 12).force_encoding('UTF-8').scrub('?')
            else @broken.call # a DOCTYPE could define entities; workbooks never have one
            end
          when 63 then at = past('?>', tag)
          else
            m = TAG.match(@s, tag) or @broken.call
            at = m.end(0)
            name = m[2].split(':').last
            if m[1] == '/' then yield :close, name
            else
              single = m[3].end_with?('/')
              yield :open, name, m[3], single
              yield :close, name if single
            end
          end
        end
      end

      private

      def past(sign, from) = (@s.index(sign, from) || @broken.call) + sign.size
    end

    # The first sheet of an .xlsx file.
    class Workbook
      LAST_COLUMN = 16_384
      DATES = [*14..22, *27..36, *45..47, *50..58].freeze # ready-made formats of Excel that show a date or a time
      Sheet = Struct.new(:name, :path)

      def initialize(bytes, name)
        @name = name
        @zip = Zip.new(bytes, name)
      end

      def read
        book = links('').find { |l| l[:type] == 'officeDocument' }&.dig(:path) || 'xl/workbook.xml'
        TableFile.stop(@name, "is not an Excel workbook of the kind .xlsx. #{ADVICE}") unless @zip.include?(book) && book.end_with?('.xml')

        sheets = sheets_of(book)
        first = sheets.first or TableFile.stop(@name, 'has no sheet with cells')
        cells = cells_of(first.path)
        others = links(book)
        words = strings(others.find { |l| l[:type] == 'sharedStrings' }&.dig(:path), cells)
        dates = date_styles(others.find { |l| l[:type] == 'styles' }&.dig(:path))
        empty = 0
        size = 0
        rows = cells.map do |row|
          row.to_h do |column, (kind, value, style, formula)|
            empty += 1 if formula && value.empty? && kind != 'str'
            text = shown(kind, value, words, dates[style])
            TableFile.too_much(@name) if (size += text.bytesize) > 4 * MOST_TEXT # one long text may be used by many cells
            [column, text]
          end
        end
        out = { 'rows' => TableFile.tidy(rows, @name), 'sheet' => first.name, 'sheets' => sheets.size }
        out['note'] = "#{empty == 1 ? 'One formula has' : "#{empty} formulas have"} no saved result and stay empty. Open the workbook in Excel, save it, and choose it again" if empty.positive?
        out
      end

      private

      def xml(path) = (part = path && @zip.part(path)) && Xml.new(part, @name) { @zip.broken }

      # Which part of the workbook belongs to what.
      def links(path)
        folder = path.include?('/') ? path[0..path.rindex('/')] : ''
        out = []
        xml("#{folder}_rels/#{path.delete_prefix(folder)}.rels")&.each do |kind, name, text|
          next unless kind == :open && name == 'Relationship'

          a = Xml.attributes(text)
          next if a['TargetMode'] == 'External' || !a['Target']

          out << { id: a['Id'], type: a['Type'].to_s.split('/').last, path: a['Target'].start_with?('/') ? a['Target'][1..] : join(folder, a['Target']) }
        end
        out
      end

      def join(folder, target) = (folder.split('/') + target.split('/')).each_with_object([]) { |p, l| p == '..' ? l.pop : (l << p unless p == '.') }.join('/')

      # Those a person can see; if all are hidden, all of them.
      def sheets_of(book)
        to = links(book).select { |l| l[:type] == 'worksheet' }.to_h { |l| [l[:id], l[:path]] }
        all = []
        xml(book).each do |kind, name, text|
          next unless kind == :open

          a = Xml.attributes(text) if %w[sheet workbookPr].include?(name)
          @from1904 = %w[1 true].include?(a['date1904']) if name == 'workbookPr'
          all << [Sheet.new(a['name'].to_s, to[a['id']]), a['state']] if name == 'sheet' && to[a['id']]
        end
        seen = all.reject { |_, state| %w[hidden veryHidden].include?(state) }
        (seen.empty? ? all : seen).map(&:first)
      end

      # => one { column => [kind, value, style, formula?] } for each row that has something in it
      def cells_of(path)
        rows = {}
        row = 0
        column = -1
        count = 0
        cell = nil
        inside = nil
        (xml(path) || @zip.broken).each do |kind, name, text, single|
          case kind
          when :open
            case name
            when 'row'
              row = [Xml.attributes(text)['r'].to_i, row + 1].max
              column = -1
            when 'c'
              a = Xml.attributes(text)
              column = place(a['r']) || (column + 1)
              cell = single ? nil : [a['t'] || 'n', +'', a['s'].to_i.clamp(0, 99_999), false]
            when 'v', 't' then inside = name unless single || inside == :skip
            when 'f' then cell[3] = true if cell
            when 'rPh' then inside = :skip
            end
          when :text then cell[1] << name if cell && %w[v t].include?(inside)
          else
            case name
            when 'v', 't' then inside = nil unless inside == :skip
            when 'rPh' then inside = nil
            when 'c'
              if cell && (cell[3] || !cell[1].empty?) && column < LAST_COLUMN
                TableFile.too_much(@name) if (count += 1) > MOST_CELLS
                (rows[row] ||= {})[column] = cell
              end
              cell = nil
            when 'sheetData' then break
            end
          end
        end
        rows.sort.map(&:last)
      end

      # "AB12" => 27
      def place(ref)
        letters = ref.to_s[/\A[A-Z]{1,3}(?=\d)/] or return
        letters.bytes.inject(0) { |n, b| (n * 26) + b - 64 } - 1
      end

      # Only the texts this sheet uses: { number => text }
      def strings(path, cells)
        wanted = cells.flat_map { |r| r.each_value.select { |c| c[0] == 's' }.map { |c| c[1].to_i } }.to_h { |k| [k, +''] }
        last = wanted.keys.max or return {}
        at = -1
        reading = false
        aside = false
        (xml(path) || @zip.broken).each do |kind, name, _, single|
          if kind == :text then wanted[at]&.<<(name) if reading && !aside
          elsif name == 'si'
            at += 1 if kind == :open
            break if at >= last && kind == :close
          elsif name == 't' then reading = kind == :open && !single
          elsif name == 'rPh' then aside = kind == :open # how to pronounce it
          end
        end
        wanted.transform_values { |t| unescape(t) }
      end

      # => for each style whether it shows :date, :time, :both, :span, or nil for a number
      def date_styles(path)
        own = {}
        styles = []
        inside = false
        xml(path)&.each do |kind, name, text|
          if name == 'cellXfs' then inside = kind == :open
          elsif kind == :open && name == 'numFmt'
            a = Xml.attributes(text)
            own[a['numFmtId'].to_i] = a['formatCode'].to_s
          elsif kind == :open && inside && name == 'xf' then styles << Xml.attributes(text)['numFmtId'].to_i
          end
        end
        styles.map { |id| own.key?(id) ? date_kind(own[id]) : ready_made(id) }
      end

      def ready_made(id)
        return unless DATES.include?(id)

        case id
        when 18..21, 45, 47 then :time
        when 22 then :both
        when 46 then :span
        else :date
        end
      end

      def date_kind(code)
        code = code.gsub(/"[^"]*"|\\.|[_*]./, '').split(';').first.to_s
        return :span if code.match?(/\[(h+|m+|s+)\]/i)

        code = code.gsub(/\[[^\]]*\]/, '')
        return if code.match?(/general|standard/i)

        day = code.match?(/[dy]/i) || (code.match?(/m/i) && !code.match?(/[hs]/i))
        time = code.match?(/[hs]/i)
        return :both if day && time

        day ? :date : (:time if time)
      end

      def shown(kind, value, words, date)
        case kind
        when 's' then words[value.to_i].to_s
        when 'str', 'inlineStr' then unescape(value)
        when 'b' then value.strip == '1' ? 'TRUE' : 'FALSE'
        when 'e' then value
        when 'd' then value.sub(/T00:00(:00(\.0+)?)?Z?\z/, '').tr('T', ' ')
        else
          return value unless value.match?(Coerce::NUMBER) && (v = value.to_f).finite?

          (date && day(v, date)) || TableFile.number(v)
        end
      end

      # Excel writes odd signs in texts as _x000D_.
      def unescape(text) = text.include?('_x') ? text.gsub(/_x(\h{4})_/) { |all| c = Regexp.last_match(1).hex; c.between?(0xD800, 0xDFFF) ? all : [c].pack('U') } : text

      # Excel counts days from 1900 and believes that year had a 29 February.
      def day(value, kind)
        return if value.negative? || value >= 2_958_466

        seconds = (value * 86_400).round
        clock = lambda do |s|
          h, rest = s.divmod(3600)
          m, s = rest.divmod(60)
          format(s.zero? ? '%02d:%02d' : '%02d:%02d:%02d', h, m, s)
        end
        return clock.(seconds) if kind == :span

        days, rest = seconds.divmod(86_400)
        return clock.(rest) if kind == :time || (days.zero? && !@from1904)

        start = @from1904 ? Time.utc(1904, 1, 1) : Time.utc(1899, 12, days < 60 ? 31 : 30)
        date = days == 60 && !@from1904 ? '1900-02-29' : (start + (days * 86_400)).strftime('%Y-%m-%d')
        kind == :date || rest.zero? ? date : "#{date} #{clock.(rest)}"
      end
    end
  end
end
