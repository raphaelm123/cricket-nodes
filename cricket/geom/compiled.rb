# frozen_string_literal: true

module Cricket
  # Slow steps in compiled form, from cricket/bin. The file comes inside the .rbz, so nobody installs anything.
  #
  # It is only ever a quicker way to the same numbers. When there is no file for this computer, when it is blocked, belongs to
  # another version, or says no, the Ruby code next to each call does the work.
  module Compiled
    VERSION = 4 # as cricket_version in compiled/carve.cpp
    MOST = 200_000_000 # numbers in one answer; more than that is a mistake
    STEPS = %i[carve combine fits outlines].freeze

    module_function

    def on? = !lib.nil?

    # Why it is not used, for a person who asks. nil when it is.
    def reason
      lib
      @reason
    end

    # For tests, and for comparing: with false everything is done in Ruby.
    def use(yes)
      @off = !yes
    end

    def file
      return nil unless RUBY_PLATFORM.match?(/mswin|mingw/) && [nil].pack('p').bytesize == 8 && !RUBY_PLATFORM.match?(/arm|aarch/)

      # The version is in the name: SketchUp locks the file it uses, so an update could not replace it.
      File.join(ROOT, 'bin', "cricket_x64_#{VERSION}.dll")
    end

    def lib
      return nil if @off
      return @lib if @tried

      @tried = true
      @lib = open_file
    end

    def open_file
      f = file
      return why('There is no compiled file for this computer') unless f && File.file?(f)

      require 'fiddle'
      h = Fiddle.dlopen(f)
      version = Fiddle::Function.new(h['cricket_version'], [], Fiddle::TYPE_INT).call
      return why("The compiled file is version #{version}, not #{VERSION}") unless version == VERSION

      p = Fiddle::TYPE_VOIDP
      n = Fiddle::TYPE_LONG_LONG
      { handle: h, free: Fiddle::Function.new(h['cricket_free'], [p], Fiddle::TYPE_VOID), **STEPS.to_h { |k| [k, Fiddle::Function.new(h["cricket_#{k}"], [p, n, p, n, p], Fiddle::TYPE_INT)] } }
    rescue LoadError, StandardError => e # Fiddle::DLError is a StandardError
      why("The compiled file could not be opened: #{e.message}")
    end

    def why(text)
      @reason = text
      nil
    end

    # Numbers in, numbers out: [doubles, ints], or nil.
    def call(name, doubles, ints)
      l = lib or return nil
      d = doubles.pack('d*')
      i = ints.pack('l*')
      out = "\0".b * 32
      return nil unless l[name].call(d, doubles.size, i, ints.size, out) == 1

      a, an, b, bn = out.unpack('q4')
      begin
        return nil if [an, bn].any? { |k| k.negative? || k > MOST } || (a.zero? && an.positive?) || (b.zero? && bn.positive?)

        [Fiddle::Pointer.new(a)[0, an * 8].unpack('d*'), Fiddle::Pointer.new(b)[0, bn * 4].unpack('l*')]
      ensure
        l[:free].call(a)
        l[:free].call(b)
      end
    end

    # What SolidCut.combine does before it draws the outlines. => [points, groups] as stitch has them, or nil.
    def combine(a, b, way)
      return nil unless on?

      u = SolidCut::RAY.cross(V3::X).normalize
      d = [u, SolidCut::RAY.cross(u), SolidCut::RAY].flat_map(&:to_a)
      i = [{ cut: 0, join: 1, overlap: 2 }.fetch(way)]
      [a, b].each do |m|
        i << m.verts.size
        m.verts.each { |p| d << p.x << p.y << p.z }
        i << m.faces.size
        m.faces.each_with_index do |f, k|
          ls = m.loops(k)
          i << ls.size
          ls.each { |l| i << l.size; i.concat(l) }
          t = m.face_triangles(f, m.holes[k])
          i << t.size
          t.each { |x| i.concat(x) }
        end
      end
      return nil unless i.all?(Integer)

      d, i = call(:combine, d, i) || (return nil)
      x = k = -1
      point = -> { V3.new(d[x += 1], d[x += 1], d[x += 1]) }
      [Array.new(i[k += 1]) { point.() }, Array.new(i[k += 1]) { n = point.(); whole = i[k += 1] == 1; [n, Array.new(i[k += 1]) { n2 = i[k += 1]; k += n2; i[k - n2 + 1, n2] }, whole] }]
    end

    # For PartsList::Kind#fits: [i, j], the corners of other that corners a and b of mine lie on. [] when it does not fit, nil when
    # Ruby has to find out. mine, other: corners from the middle, as flat lists of numbers.
    def fits(mine, other, a, b, side, tolerance)
      return nil unless on?

      call(:fits, mine + other + [tolerance], [mine.size / 3, other.size / 3, a, b || -1, side])&.last
    end

    # For PartsList::Kind#solid_box, for each direction: [lowest, highest, the outline seen from there]. Or nil.
    def outlines(points, ways)
      return nil unless on?

      d, i = call(:outlines, points + ways.flat_map(&:to_a), [points.size / 3, ways.size]) || (return nil)
      k = 0
      i.map { |n| k += 2 + (2 * n); [d[k - (2 * n) - 2], d[k - (2 * n) - 1], d[k - (2 * n), 2 * n].each_slice(2).to_a] }
    end

    # The middle part of SolidCut.carve. => [points, loops, walls] as that has them, or nil.
    def carve(m, hulls, known, near)
      return nil unless on?

      d = []
      i = []
      pt = ->(p) { d << p.x << p.y << p.z }
      planes = ->(l) { i << l.size; l.each { |n, e| pt.(n); d << e } }
      i << m.verts.size
      m.verts.each(&pt)
      i << m.faces.size
      m.faces.each_index { |f| ls = m.loops(f); i << ls.size; ls.each { |l| i << l.size; i.concat(l) } }
      i << hulls.size
      hulls.each { |h| planes.(h.planes); h.box.each(&pt); h.loops.each { |l| i << l.size; l.each(&pt) } }
      i << near.size
      near.each { |f| t = m.face_triangles(m.faces[f], m.holes[f]); i << f << t.size; t.each { |x| i.concat(x) } }
      known.skin.packed.then { |s, n| d.concat(s); i << n }
      i << known.gone.size
      known.gone.each { |h| planes.(h.planes) }
      return nil unless i.all?(Integer)

      d, i = call(:carve, d, i) || (return nil)
      read_carved(m, d, i)
    end

    def read_carved(m, d, i)
      x = k = -1
      point = -> { V3.new(d[x += 1], d[x += 1], d[x += 1]) }
      list = -> { n = i[k += 1]; k += n; i[k - n + 1, n] }
      verts = m.verts + Array.new(i[k += 1]) { point.() }
      loops = Array.new(i[k += 1]) { n = point.(); whole = i[k += 1] == 1; [n, Array.new(i[k += 1]) { list.() }, whole] }
      walls = Array.new(i[k += 1]) { n = point.(); [n, Array.new(i[k += 1]) { [i[k += 1], i[k += 1]] }] }
      [verts, loops, walls]
    end
  end
end
