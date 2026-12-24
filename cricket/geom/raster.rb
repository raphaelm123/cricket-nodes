# frozen_string_literal: true

require 'zlib'

module Cricket
  # A small picture of solids without SketchUp. For every pixel it keeps what lies nearest, so whatever crosses or hides
  # something else comes out right. Lines mark the sharp edges.
  class Raster
    FAR = -1e30
    INK = 0x333333ff
    CUT = 0x5a5a5aff # the inside of a solid that is cut open

    attr_reader :wide, :high

    # w, h: what is seen, in mm. scale: pixels for one mm. right, up: directions on the picture. The middle is at 0, 0, 0.
    # knife: everything nearer to the reader than this is left out.
    def initialize(w, h, scale, right, up, knife: nil)
      @wide = [(w * scale).ceil, 1].max
      @high = [(h * scale).ceil, 1].max
      @s = scale.to_f
      @right = right
      @up = up
      @to = right.cross(up)
      @knife = knife
      @z = Array.new(@wide * @high, FAR)
      @c = Array.new(@wide * @high, 0)
    end

    # A shape made ready once, for any number of pictures. hex: '#rrggbb'. edges: pairs of corners to draw as lines.
    # faces: [normal x, y, z, colour, triangles]
    Ready = Struct.new(:verts, :faces, :edges)

    def self.triangles(mesh) = mesh.faces.each_index.map { |i| (f = mesh.faces[i]).size == 3 && !mesh.holes[i] ? [f] : mesh.face_triangles(f, mesh.holes[i]) }

    # triangles: when they are known already, from another copy of the same shape.
    def self.ready(mesh, hex, edges = [], triangles = Raster.triangles(mesh))
      rgb = hex.delete('#').scan(/../).map { |q| q.to_i(16) }
      shades = {}
      faces = mesh.faces.each_index.filter_map do |i|
        n = mesh.face_normal(i)
        next if n.zero?

        light = (n.dot(V3[-0.3, -0.5, 0.81]).clamp(0, 1) * 64).round
        colour = shades[light] ||= begin
          r, g, b = rgb.map { |c| (c * (0.72 + (0.28 * light / 64.0))).round.clamp(0, 255) }
          (r << 24) | (g << 16) | (b << 8) | 255
        end
        [n.x, n.y, n.z, colour, triangles[i]]
      end
      Ready.new(mesh.verts, faces, edges)
    end

    def add(shape)
      xs, ys, zs = seen(shape.verts)
      tx, ty, tz = @to.to_a
      shape.faces.each do |nx, ny, nz, colour, list|
        front = (nx * tx) + (ny * ty) + (nz * tz)
        next if front < 1e-6 && (@knife.nil? || front > -1e-6)

        colour = CUT if front.negative?
        list.each { |a, b, c| triangle(xs, ys, zs, a, b, c, colour) }
      end
      (@lines ||= []) << [xs, ys, zs, shape.edges] if shape.edges.any?
      self
    end

    # Lines come a little forward, or their own faces would hide them.
    def png
      near = 0.8 / @s
      @lines&.each { |xs, ys, zs, edges| edges.each { |a, b| line(xs[a], ys[a], zs[a] + near, xs[b], ys[b], zs[b] + near) } }
      @lines = nil
      rows = @c.each_slice(@wide).map { |r| "\0".b << r.pack('N*') }.join
      chunk = ->(name, data) { [data.bytesize].pack('N') + name + data + [Zlib.crc32(name + data)].pack('N') }
      "\x89PNG\r\n\x1a\n".b + chunk.('IHDR'.b, [@wide, @high, 8, 6, 0, 0, 0].pack('NNC5')) + chunk.('IDAT'.b, Zlib::Deflate.deflate(rows, 4)) + chunk.('IEND'.b, ''.b)
    end

    private

    def seen(verts)
      rx, ry, rz = (@right * @s).to_a
      ux, uy, uz = (@up * @s).to_a
      tx, ty, tz = @to.to_a
      mx = @wide / 2.0
      my = @high / 2.0
      xs = []
      ys = []
      zs = []
      verts.each do |p|
        x = p.x
        y = p.y
        z = p.z
        xs << (mx + (x * rx) + (y * ry) + (z * rz))
        ys << (my - (x * ux) - (y * uy) - (z * uz))
        zs << ((x * tx) + (y * ty) + (z * tz))
      end
      [xs, ys, zs]
    end

    def triangle(xs, ys, zs, i, j, k, colour)
      i, j = j, i if ys[j] < ys[i]
      j, k = k, j if ys[k] < ys[j]
      i, j = j, i if ys[j] < ys[i]
      y0 = ys[i]
      y1 = ys[j]
      y2 = ys[k]
      from = (y0 - 0.5).ceil
      to = (y2 - 0.5).floor
      from = 0 if from.negative?
      to = @high - 1 if to >= @high
      return if from > to

      x0 = xs[i]
      x1 = xs[j]
      x2 = xs[k]
      z0 = zs[i]
      z1 = zs[j]
      area = ((x1 - x0) * (y2 - y0)) - ((x2 - x0) * (y1 - y0))
      return if area.abs < 1e-9

      zx = (((z1 - z0) * (y2 - y0)) - ((zs[k] - z0) * (y1 - y0))) / area
      zy = (((x1 - x0) * (zs[k] - z0)) - ((x2 - x0) * (z1 - z0))) / area
      long = (x2 - x0) / (y2 - y0)
      knife = @knife
      y = from
      while y <= to
        yc = y + 0.5
        a = x0 + ((yc - y0) * long)
        b = if yc < y1 then x0 + ((yc - y0) * (x1 - x0) / (y1 - y0))
            elsif y2 > y1 then x1 + ((yc - y1) * (x2 - x1) / (y2 - y1))
            else x1
            end
        a, b = b, a if b < a
        x = (a - 0.5).ceil
        x = 0 if x.negative?
        last = (b - 0.5).floor
        last = @wide - 1 if last >= @wide
        z = z0 + ((x + 0.5 - x0) * zx) + ((yc - y0) * zy)
        at = (y * @wide) + x
        while x <= last
          if z > @z[at] && (knife.nil? || z <= knife)
            @z[at] = z
            @c[at] = colour
          end
          z += zx
          at += 1
          x += 1
        end
        y += 1
      end
    end

    def line(xa, ya, za, xb, yb, zb)
      n = [(xb - xa).abs, (yb - ya).abs].max.ceil
      return if n > 100_000

      n = 1 if n.zero?
      dx = (xb - xa) / n
      dy = (yb - ya) / n
      dz = (zb - za) / n
      (n + 1).times do |k|
        x = (xa + (dx * k)).floor
        y = (ya + (dy * k)).floor
        next if x.negative? || y.negative? || x >= @wide || y >= @high

        z = za + (dz * k)
        at = (y * @wide) + x
        @c[at] = INK if z >= @z[at] && (@knife.nil? || z <= @knife + (2 / @s))
      end
    end
  end
end
