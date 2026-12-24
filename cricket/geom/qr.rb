# frozen_string_literal: true

module Cricket
  # QR codes for short texts: up to 106 bytes, readable with 15 % of it damaged (level M).
  module QR
    # version => [bytes for repair in each block, blocks, bytes of data in each block, where the small squares sit]
    SIZES = { 1 => [10, 1, 16, nil], 2 => [16, 1, 28, 18], 3 => [26, 1, 44, 22], 4 => [18, 2, 32, 26], 5 => [24, 2, 43, 30], 6 => [16, 4, 27, 34] }.freeze
    EXP = (1..511).each_with_object([1]) { |_, a| v = a[-1] << 1; a << (v > 255 ? v ^ 0x11d : v) }.freeze
    LOG = EXP.first(255).each_with_index.to_h.freeze
    MASKS = [->(r, c) { (r + c).even? }, ->(r, _) { r.even? }, ->(_, c) { (c % 3).zero? }, ->(r, c) { ((r + c) % 3).zero? }, ->(r, c) { ((r / 2) + (c / 3)).even? },
             ->(r, c) { (((r * c) % 2) + ((r * c) % 3)).zero? }, ->(r, c) { (((r * c) % 2) + ((r * c) % 3)).even? }, ->(r, c) { (((r + c) % 2) + ((r * c) % 3)).even? }].freeze
    MOST = 106

    module_function

    # Rows of true (dark) and false.
    def make(text)
      bytes = text.to_s.encode('UTF-8').bytes
      v, (repair, blocks, each,) = SIZES.find { |_, (_, b, e)| bytes.size <= (b * e) - 2 }
      raise CricketError, "A QR code here holds #{MOST} letters at most" unless v

      room = blocks * each
      bits = format('0100%08b', bytes.size) + bytes.map { |b| format('%08b', b) }.join
      bits += '0' * [4, (room * 8) - bits.size].min
      bits += '0' * (-bits.size % 8)
      data = bits.scan(/.{8}/).map { |b| b.to_i(2) }
      data << [0xec, 0x11][(data.size - bytes.size) % 2] while data.size < room
      parts = data.each_slice(each).to_a
      fix = parts.map { |p| repair_of(p, repair) }
      stream = (parts[0].zip(*parts[1..]) + fix[0].zip(*fix[1..])).flatten.map { |b| format('%08b', b) }.join
      best(v, stream)
    end

    def repair_of(data, n)
      gen = (0...n).reduce([1]) { |g, i| (g + [0]).each_with_index.map { |a, k| a ^ (k.zero? ? 0 : times(g[k - 1], EXP[i])) } }
      rest = data + ([0] * n)
      data.size.times { |i| f = rest[i]; next if f.zero?; gen.each_with_index { |g, k| rest[i + k] ^= times(g, f) } }
      rest.last(n)
    end

    def times(a, b) = a.zero? || b.zero? ? 0 : EXP[LOG[a] + LOG[b]]

    def best(v, stream)
      n = 17 + (4 * v)
      fixed = Array.new(n) { Array.new(n) }
      square = lambda do |r, c, reach|
        (-reach..reach).each { |i| (-reach..reach).each { |j| fixed[r + i][c + j] = [i.abs, j.abs].max != reach - 1 if (r + i).between?(0, n - 1) && (c + j).between?(0, n - 1) } }
      end
      [[3, 3], [3, n - 4], [n - 4, 3]].each do |r, c|
        (-4..4).each { |i| (-4..4).each { |j| d = [i.abs, j.abs].max; fixed[r + i][c + j] = d != 2 && d != 4 if (r + i).between?(0, n - 1) && (c + j).between?(0, n - 1) } }
      end
      square[SIZES[v][3], SIZES[v][3], 2] if SIZES[v][3]
      (8..(n - 9)).each { |i| fixed[6][i] = fixed[i][6] = i.even? }
      spots = info_spots(n)
      spots.flatten(1).each { |r, c| fixed[r][c] = false }
      fixed[n - 8][8] = true
      way = []
      c = n - 1
      up = true
      while c.positive?
        c -= 1 if c == 6
        (up ? (n - 1).downto(0) : 0.upto(n - 1)).each { |r| [c, c - 1].each { |k| way << [r, k] if fixed[r][k].nil? } }
        up = !up
        c -= 2
      end
      MASKS.each_with_index.map do |mask, m|
        g = fixed.map(&:dup)
        way.each_with_index { |(r, k), i| g[r][k] = (stream[i] == '1') ^ mask[r, k] }
        info = info_bits(m)
        spots.each { |l| l.each_with_index { |(r, k), i| g[r][k] = info[i] == '1' } }
        g
      end.min_by { |g| penalty(g) }
    end

    # Both places of the 15 bits, first bit first.
    def info_spots(n)
      one = (0..5).map { |i| [8, i] } + [[8, 7], [8, 8], [7, 8]] + 5.downto(0).map { |i| [i, 8] }
      two = (1..7).map { |i| [n - i, 8] } + (0..7).map { |i| [8, n - 8 + i] }
      [one, two]
    end

    def info_bits(mask)
      rest = mask << 10 # level M is 00
      14.downto(10) { |i| rest ^= 0x537 << (i - 10) if rest[i] == 1 }
      format('%015b', ((mask << 10) | rest) ^ 0x5412)
    end

    def penalty(g)
      n = g.size
      lines = g + g.transpose
      runs = lines.sum { |l| l.chunk_while { |a, b| a == b }.sum { |r| r.size >= 5 ? r.size - 2 : 0 } }
      blocks = (0...(n - 1)).sum { |r| (0...(n - 1)).count { |c| g[r][c] == g[r][c + 1] && g[r][c] == g[r + 1][c] && g[r][c] == g[r + 1][c + 1] } } * 3
      eyes = lines.sum { |l| s = l.map { |x| x ? '1' : '0' }.join; s.scan(/(?=10111010000)/).size + s.scan(/(?=00001011101)/).size } * 40
      dark = g.sum { |r| r.count(true) } * 100.0 / (n * n)
      runs + blocks + eyes + (((dark - 50).abs / 5).floor * 10)
    end
  end

  # Sheets of A4 with a sticker for every single piece: 3 x 8 of 70 x 37 mm, a common size of label paper.
  module Stickers
    ACROSS, DOWN = 3, 8
    WIDE, HIGH = 70.0, 37.0
    MOST = 2400

    module_function

    # rows: [number, name, size, material]; one for each piece. => svg texts
    def pages(title, rows)
      rows.each_slice(ACROSS * DOWN).map do |list|
        inside = list.each_with_index.map { |r, i| sticker(title, r, (i % ACROSS) * WIDE, 0.5 + ((i / ACROSS) * HIGH)) }.join("\n")
        %(<svg xmlns="http://www.w3.org/2000/svg" width="210mm" height="297mm" viewBox="0 0 210 297">\n<g font-family="Segoe UI, Arial, sans-serif" fill="#000">\n#{inside}\n</g>\n</svg>\n)
      end
    end

    def short(text, most) = text.size > most ? "#{text[0, most - 1]}…" : text

    def code(title, row)
      s = [row[0], row[1], row[2], row[3], title].compact.reject(&:empty?).join(' | ')
      s = s[0...-1] while s.bytesize > QR::MOST - 2
      s
    end

    def sticker(title, row, x, y)
      no, name, size, material = row.map(&:to_s)
      g = (@codes ||= {})[code(title, row)] ||= QR.make(code(title, row))
      @codes.shift if @codes.size > 500
      s = 25.0 / g.size
      dark = g.each_with_index.map do |r, i|
        at = 0
        r.chunk_while { |a, b| a == b }.map { |run| p = run[0] ? format('M%.3f %.3fh%.3fv%.3fh-%.3fz', x + 40 + (at * s), y + 6 + (i * s), run.size * s, s, run.size * s) : ''; at += run.size; p }.join
      end.join
      t = ->(dy, h, text, bold = '') { %(<text x="#{(x + 5).round(2)}" y="#{(y + dy).round(2)}" font-size="#{h}"#{bold}>#{text.encode(xml: :text)}</text>) }
      %(<path d="#{dark}"/>) + t.(14, no.size > 5 ? 6 : 9, short(no, 9), ' font-weight="700"') + t.(20, 3.2, short(name, 20)) + t.(24.5, 2.8, short(size, 25)) + t.(28.5, 2.8, short(material, 25)) + t.(32.5, 2.4, short(title, 28))
    end
  end
end
