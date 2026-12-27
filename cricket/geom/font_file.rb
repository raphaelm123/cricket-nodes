# frozen_string_literal: true

module Cricket
  # Reads letters from the TrueType fonts that are on this computer. Every place in the file is checked before it is read,
  # every count has a limit, and nothing that a person sees names a file or folder.
  class FontFile
    Damaged = Class.new(StandardError)
    # Outlines of another kind (CFF), or none at all.
    Other = Class.new(StandardError)
    # contours: lists of [x, y, on the curve?]. wide: how far it is to the next letter. All in units of the font.
    Glyph = Struct.new(:contours, :wide)

    KINDS = ["\0\1\0\0", 'true', 'OTTO', 'typ1'].map(&:b).freeze # how a font file begins
    LARGEST = 80 * (1 << 20) # bytes
    POINTS = 6000   # of one letter
    PIECES = 64     # that one letter is put together from
    DEEP = 6
    LONGEST = 400   # length of all outlines of a letter, in heights of the font: far more than any real one has

    # ---- finding a font by its name --------------------------------------------------------------------

    module Installed
      # families: { family => its styles in this file }
      Entry = Struct.new(:path, :start, :families, :names)
      ENDS = %w[.ttf .ttc .otf].freeze
      PLAIN = ['', 'regular', 'normal', 'book', 'roman', 'standard'].freeze
      KEPT = 6 # fonts in memory

      class << self
        # For the tests: other folders to look in.
        attr_writer :folders

        def folders
          @folders || if RUBY_PLATFORM.match?(/darwin/)
                        ['/System/Library/Fonts', '/System/Library/Fonts/Supplemental', '/Library/Fonts', File.join(Dir.home, 'Library/Fonts')]
                      elsif RUBY_PLATFORM.match?(/mingw|mswin/)
                        [File.join(ENV['WINDIR'] || 'C:/Windows', 'Fonts'), ENV['LOCALAPPDATA'] && File.join(ENV['LOCALAPPDATA'], 'Microsoft/Windows/Fonts')].compact
                      else ['/usr/share/fonts/truetype', '/usr/share/fonts/TTF']
                      end
        rescue ArgumentError # no home folder
          []
        end

        def forget = @files = @entries = @fonts = nil

        # [font, does it have the style?], or nil when there is no such font here.
        def find(name, style)
          name = tidy(name)
          return if name.empty?

          look_again
          # Nearly always the file begins like the name of the font. Only else all of them are opened.
          near = @files.select { |f| tidy(File.basename(f)).start_with?(name[0, 3]) }
          entry, fits = pick(near.flat_map { |f| entries(f) }, name, style)
          entry, fits = pick(@files.flat_map { |f| entries(f) }, name, style) unless fits
          entry && [font(entry), fits]
        end

        private

        def tidy(text) = text.downcase.gsub(/[^[:alnum:]]/, '')

        # A folder that has changed is read again, so a new font is found without a restart.
        def look_again
          stamp = folders.map { |d| [d, File.directory?(d) ? File.mtime(d).to_f : 0] }
          return if @files && @stamp == stamp

          forget
          @stamp = stamp
          @files = folders.flat_map do |d|
            File.directory?(d) ? Dir.children(d).select { |f| ENDS.include?(File.extname(f).downcase) }.sort.map { |f| File.join(d, f) } : []
          rescue SystemCallError
            []
          end
        end

        def pick(entries, name, style)
          want = tidy(style)
          whole = entries.find { |e| e.names.include?(name) } # "Arial Narrow Bold" says it all
          family = entries.select { |e| e.families.key?(name) }
          exact = family.find { |e| fits?(e.families[name], want) }
          return [exact, true] if exact

          whole ||= family.find { |e| fits?(e.families[name], '') } || family.first
          whole && [whole, PLAIN.include?(want) || whole.families.values.any? { |l| fits?(l, want) }]
        end

        def fits?(styles, want)
          return styles.any? { |s| PLAIN.include?(s) } if PLAIN.include?(want)

          styles.any? { |s| s == want || s.sub('oblique', 'italic') == want }
        end

        def entries(path) = (@entries ||= {})[path] ||= read_names(path)

        # Opens only the few pieces of the file that hold its names. A file that cannot be read keeps the name of the file,
        # so that asking for it gives a clear answer.
        def read_names(path)
          File.open(path, 'rb') do |f|
            head = f.read(12).to_s
            raise Damaged if head.bytesize < 12

            starts = [0]
            if head.start_with?('ttcf')
              n = head.unpack1('N', offset: 8).clamp(0, 64)
              starts = f.read(n * 4).to_s.unpack('N*')
            end
            starts.map { |s| names_at(f, path, s) }
          end
        rescue Damaged, SystemCallError, IOError, ArgumentError, RangeError
          name = tidy(File.basename(path, '.*'))
          [Entry.new(path, 0, { name => [''] }, [name])]
        end

        def names_at(file, path, start)
          file.seek(start)
          head = file.read(12).to_s
          raise Damaged if head.bytesize < 12

          rows = file.read(head.unpack1('n', offset: 4) * 16).to_s
          at = (0...(rows.bytesize / 16)).find { |i| rows[i * 16, 4] == 'name' } or raise Damaged
          offset, length = rows.unpack('N2', offset: (at * 16) + 8)
          file.seek(offset)
          names = FontFile.names(file.read([length, 1 << 20].min).to_s)
          families = {}
          # A large family has two names: Arial with the style Narrow is also Arial Narrow with the style Regular.
          [[1, 2], [16, 17]].each { |f, t| names[f].each { |n| (families[tidy(n)] ||= []).concat(names[t].map { |x| tidy(x) }).uniq! } }
          raise Damaged if families.empty?

          Entry.new(path, start, families, names[4].map { |t| tidy(t) }.uniq)
        end

        def font(entry)
          @fonts ||= {}
          key = [entry.path, entry.start]
          found = @fonts.delete(key) || begin
            raise Damaged if File.size(entry.path) > LARGEST

            FontFile.new(File.binread(entry.path), entry.start)
          rescue SystemCallError, IOError
            raise Damaged
          end
          @fonts[key] = found
          @fonts.shift if @fonts.size > KEPT
          found
        end
      end
    end

    # { number of the name => its texts }: 1 family, 2 style, 4 whole name, 16 and 17 family and style of large families.
    def self.names(table)
      out = Hash.new { |h, k| h[k] = [] }
      return out if table.bytesize < 6

      count, texts = table.unpack('n2', offset: 2)
      count.times do |i|
        break if 18 + (i * 12) > table.bytesize

        platform, _, language, id, length, offset = table.unpack('n6', offset: 6 + (i * 12))
        next unless [1, 2, 4, 16, 17].include?(id)

        raw = table.byteslice(texts + offset, length) or next
        text = if platform == 1 then raw.force_encoding('macRoman').encode('UTF-8', invalid: :replace, undef: :replace)
               else raw.byteslice(0, raw.bytesize & ~1).force_encoding('UTF-16BE').encode('UTF-8', invalid: :replace, undef: :replace)
               end
        # English first: that is what a person sees and what the message shows.
        language == 0x409 || platform == 1 ? out[id].unshift(text) : out[id] << text
      end
      out
    end

    # ---- one font --------------------------------------------------------------------------------------

    attr_reader :name, :capital

    def initialize(data, start = 0)
      @data = data
      @tables = {}
      need(start, 12)
      raise Damaged unless KINDS.include?(data.byteslice(start, 4))

      u16(start + 4).times do |i|
        o = start + 12 + (i * 16)
        need(o, 16)
        @tables[data.byteslice(o, 4)] = [u32(o + 8), u32(o + 12)]
      end
      at, length = @tables['name']
      names = FontFile.names(at && at + length <= data.bytesize ? data.byteslice(at, length) : '')
      @name = (names[4].first || names[1].first || 'this font').gsub(/[[:cntrl:]]/, '')[0, 60]
      raise Other unless @tables['glyf'] && @tables['loca']

      head = table('head', 54)
      @unit = u16(head + 18)
      raise Damaged unless @unit.between?(16, 16_384)

      @long = u16(head + 50) == 1
      @count = u16(table('maxp', 6) + 4)
      @rows = u16(table('hhea', 36) + 34)
      raise Damaged if @count.zero? || @rows.zero?

      @hmtx = table('hmtx', 4 * @rows)
      @loca = table('loca', (@count + 1) * (@long ? 4 : 2))
      @glyf = @tables['glyf']
      @glyphs = {}
      @codes = pick_codes
      @pairs = read_pairs
      @capital = find_capital
    end

    # The letter for a character, or nil when the font has none.
    def glyph(char)
      id = number(char.ord)
      return if id.zero?

      @glyphs[id] ||= begin
        pieces = [0]
        contours = outline(id, 0, pieces)
        long = contours.sum { |c| c.each_index.sum { |i| Math.hypot(c[i][0] - c[i - 1][0], c[i][1] - c[i - 1][1]) } }
        raise Damaged if long > LONGEST * @unit

        Glyph.new(contours, width(id))
      end
    end

    # How much closer (or further) two letters stand than their widths say.
    def pair(one, two) = @pairs.empty? ? 0 : @pairs.fetch((number(one.ord) << 16) | number(two.ord), 0)

    private

    def need(offset, bytes) = offset + bytes <= @data.bytesize || raise(Damaged)

    def u16(o)
      need(o, 2)
      @data.unpack1('n', offset: o)
    end

    def s16(o)
      need(o, 2)
      @data.unpack1('s>', offset: o)
    end

    def u32(o)
      need(o, 4)
      @data.unpack1('N', offset: o)
    end

    def u8(o) = @data.getbyte(o) || raise(Damaged)

    # Where a table starts. It must be there and have this many bytes.
    def table(tag, bytes)
      offset, length = @tables[tag]
      raise Damaged if offset.nil? || length < bytes

      need(offset, bytes)
      offset
    end

    def width(id) = u16(@hmtx + (4 * [id, @rows - 1].min))

    def find_capital
      %w[H E X A 0].each do |c|
        g = glyph(c) or next
        top = g.contours.flatten(1).map { |p| p[1] }.max
        return top if top && top > @unit * 0.1
      end
      @unit * 0.7
    end

    # ---- which character is which letter ----

    # The best table: all of Unicode, then the common part of it, then signs.
    def pick_codes
      cmap = table('cmap', 4)
      found = Array.new([u16(cmap + 2), 100].min) { |i| [u16(cmap + 4 + (i * 8)), u16(cmap + 6 + (i * 8)), cmap + u32(cmap + 8 + (i * 8))] }
      found.filter_map do |platform, kind, at|
        format = u16(at)
        next unless [4, 12].include?(format)

        rank = { [3, 10] => 0, [0, 6] => 1, [0, 4] => 1, [3, 1] => 2, [3, 0] => 4 }.fetch([platform, kind], platform.zero? ? 3 : 9)
        [rank, format, at, platform == 3 && kind.zero?]
      end.min_by.with_index { |r, i| [r[0], i] } || raise(Damaged)
    end

    def number(code)
      (@numbers ||= {})[code] ||= begin
        _, format, at, signs = @codes
        id = format == 12 ? in_groups(at, code) : in_segments(at, code)
        # Fonts with signs keep them from F000 on.
        id = in_segments(at, 0xf000 + code) if id.zero? && signs && format == 4 && code < 256
        id < @count ? id : 0
      end
    end

    def in_groups(at, code)
      low = 0
      high = u32(at + 12)
      need(at + 16, high * 12)
      while low < high
        mid = (low + high) / 2
        o = at + 16 + (mid * 12)
        if code < u32(o) then high = mid
        elsif code > u32(o + 4) then low = mid + 1
        else return u32(o + 8) + code - u32(o)
        end
      end
      0
    end

    def in_segments(at, code)
      return 0 if code > 0xffff

      n = u16(at + 6) / 2
      ends = at + 14
      need(ends, (n * 8) + 2)
      low = 0
      high = n
      while low < high
        mid = (low + high) / 2
        u16(ends + (mid * 2)) < code ? low = mid + 1 : high = mid
      end
      return 0 if low == n

      starts = ends + (n * 2) + 2
      from = u16(starts + (low * 2))
      return 0 if code < from

      delta = u16(starts + (n * 2) + (low * 2))
      place = starts + (n * 4) + (low * 2)
      jump = u16(place)
      return (code + delta) & 0xffff if jump.zero?

      id = u16(place + jump + ((code - from) * 2))
      id.zero? ? 0 : (id + delta) & 0xffff
    end

    # ---- outlines ----

    def outline(id, deep, pieces)
      raise Damaged if id >= @count || deep > DEEP || (pieces[0] += 1) > PIECES

      from, to = @long ? [u32(@loca + (id * 4)), u32(@loca + (id * 4) + 4)] : [u16(@loca + (id * 2)) * 2, u16(@loca + (id * 2) + 2) * 2]
      return [] if from == to # a space
      raise Damaged if to < from || to > @glyf[1]

      at = @glyf[0] + from
      n = s16(at)
      n.negative? ? composite(at + 10, deep, pieces) : simple(at + 10, n)
    end

    def simple(at, count)
      return [] if count.zero?

      ends = Array.new(count) { |i| u16(at + (i * 2)) }
      raise Damaged if ends.each_cons(2).any? { |a, b| b < a } || ends[-1] >= POINTS

      points = ends[-1] + 1
      at += count * 2
      at += 2 + u16(at)
      flags = []
      while flags.size < points
        f = u8(at)
        at += 1
        flags << f
        next unless f.anybits?(8)

        [u8(at), points - flags.size].min.times { flags << f }
        at += 1
      end
      xs, at = places(flags, at, 2, 16)
      ys, = places(flags, at, 4, 32)
      from = 0
      ends.map { |e| (from..e).map { |i| [xs[i], ys[i], flags[i].anybits?(1)] }.tap { from = e + 1 } }.reject(&:empty?)
    end

    # Each number says how far it is from the one before: in one byte, in two, or not at all.
    def places(flags, at, short, same)
      v = 0
      list = flags.map do |f|
        if f.anybits?(short)
          v += f.anybits?(same) ? u8(at) : -u8(at)
          at += 1
        elsif f.nobits?(same)
          v += s16(at)
          at += 2
        end
        v
      end
      [list, at]
    end

    # A letter made of others, such as an e with its accent.
    def composite(at, deep, pieces)
      out = []
      loop do
        flags = u16(at)
        id = u16(at + 2)
        at += 4
        if flags.anybits?(1)
          dx = s16(at)
          dy = s16(at + 2)
          at += 4
        else
          dx, dy = [u8(at), u8(at + 1)].map { |v| v > 127 ? v - 256 : v }
          at += 2
        end
        dx = dy = 0 if flags.nobits?(2) # they name points to lay on each other; hardly any font does
        a = d = 1.0
        b = c = 0.0
        part = ->(o) { s16(o) / 16_384.0 }
        if flags.anybits?(8)
          a = d = part.(at)
          at += 2
        elsif flags.anybits?(0x40)
          a = part.(at)
          d = part.(at + 2)
          at += 4
        elsif flags.anybits?(0x80)
          a, b, c, d = Array.new(4) { |i| part.(at + (i * 2)) }
          at += 8
        end
        out.concat(outline(id, deep + 1, pieces).map { |l| l.map { |x, y, on| [(x * a) + (y * c) + dx, (x * b) + (y * d) + dy, on] } })
        raise Damaged if out.sum(&:size) > POINTS
        break if flags.nobits?(0x20)
      end
      out
    end

    # Pairs such as AV that stand closer together, from the older kind of table. Without one there are none.
    def read_pairs
      at, length = @tables['kern']
      return {} if at.nil? || length < 18 || u16(at) != 0

      n = u16(at + 10)
      return {} unless u16(at + 8) == 1 && at + 18 + (n * 6) <= @data.bytesize

      Array.new(n) { |i| o = at + 18 + (i * 6); [u32(o), s16(o + 4)] }.to_h
    end
  end
end
