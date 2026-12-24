# frozen_string_literal: true

require_relative 'random'

module Cricket
  # Smooth random fields (Perlin gradient noise). The same seed always gives the same field.
  module Noise
    GX = [1, -1, 1, -1, 1, -1, 1, -1, 0, 0, 0, 0, 1, 0, -1, 0].map(&:to_f).freeze
    GY = [1, 1, -1, -1, 0, 0, 0, 0, 1, -1, 1, -1, 1, -1, 1, -1].map(&:to_f).freeze
    GZ = [0, 0, 0, 0, 1, 1, -1, -1, 1, 1, -1, -1, 0, 1, 0, -1].map(&:to_f).freeze

    module_function

    def table(seed)
      @tables ||= {}
      @tables.shift if @tables.size > 64
      @tables[seed] ||= begin
        t = Rng.new(seed).shuffle((0..255).to_a)
        (t + t).freeze
      end
    end

    # One layer, about -1..1, changing over a distance of 1.
    def raw(x, y, z, t)
      fx = x.floor
      fy = y.floor
      fz = z.floor
      x -= fx
      y -= fy
      z -= fz
      fx &= 255
      fy &= 255
      fz &= 255
      u = x * x * x * ((x * ((x * 6) - 15)) + 10)
      v = y * y * y * ((y * ((y * 6) - 15)) + 10)
      w = z * z * z * ((z * ((z * 6) - 15)) + 10)
      a = t[fx] + fy
      aa = t[a] + fz
      ab = t[a + 1] + fz
      b = t[fx + 1] + fy
      ba = t[b] + fz
      bb = t[b + 1] + fz
      x1 = x - 1
      y1 = y - 1
      z1 = z - 1
      h = t[aa] & 15
      p = (GX[h] * x) + (GY[h] * y) + (GZ[h] * z)
      h = t[ba] & 15
      p += u * ((GX[h] * x1) + (GY[h] * y) + (GZ[h] * z) - p)
      h = t[ab] & 15
      q = (GX[h] * x) + (GY[h] * y1) + (GZ[h] * z)
      h = t[bb] & 15
      q += u * ((GX[h] * x1) + (GY[h] * y1) + (GZ[h] * z) - q)
      p += v * (q - p)
      h = t[aa + 1] & 15
      r = (GX[h] * x) + (GY[h] * y) + (GZ[h] * z1)
      h = t[ba + 1] & 15
      r += u * ((GX[h] * x1) + (GY[h] * y) + (GZ[h] * z1) - r)
      h = t[ab + 1] & 15
      q = (GX[h] * x) + (GY[h] * y1) + (GZ[h] * z1)
      h = t[bb + 1] & 15
      q += u * ((GX[h] * x1) + (GY[h] * y1) + (GZ[h] * z1) - q)
      r += v * (q - r)
      p + (w * (r - p))
    end

    # Layered noise at a point, -1..1. `scale` is the size of the largest blobs in mm.
    def at(p, scale: 1000.0, seed: 0, octaves: 1)
      t = table(seed)
      # The shift keeps regular grids off the lattice, where this noise is always zero.
      x = (p.x / scale) + 0.137
      y = (p.y / scale) + 0.731
      z = (p.z / scale) + 0.419
      return raw(x, y, z, t).clamp(-1.0, 1.0) if octaves <= 1

      sum = 0.0
      amp = 1.0
      total = 0.0
      octaves.times do
        sum += raw(x, y, z, t) * amp
        total += amp
        amp *= 0.5
        x = (x * 2) + 17.31
        y = (y * 2) + 5.77
        z = (z * 2) + 9.13
      end
      (sum / total).clamp(-1.0, 1.0)
    end

    # Three independent noises as a vector.
    def vector(p, scale: 1000.0, seed: 0, octaves: 1)
      V3.new(at(p, scale: scale, seed: seed, octaves: octaves),
             at(p, scale: scale, seed: seed + 101, octaves: octaves),
             at(p, scale: scale, seed: seed + 211, octaves: octaves))
    end

    # Swirling direction that never bunches up or thins out (curl of a noise field). Unit length.
    # flat: stays in the XY plane.
    def swirl(p, scale: 1000.0, seed: 0, flat: true)
      t = table(seed)
      x = (p.x / scale) + 0.137
      y = (p.y / scale) + 0.731
      z = (p.z / scale) + 0.419
      e = 0.01
      if flat
        dx = raw(x + e, y, z, t) - raw(x - e, y, z, t)
        dy = raw(x, y + e, z, t) - raw(x, y - e, z, t)
        v = V3.new(dy, -dx, 0)
      else
        t2 = table(seed + 101)
        t3 = table(seed + 211)
        v = V3.new((raw(x, y + e, z, t3) - raw(x, y - e, z, t3)) - (raw(x, y, z + e, t2) - raw(x, y, z - e, t2)),
                   (raw(x, y, z + e, t) - raw(x, y, z - e, t)) - (raw(x + e, y, z, t3) - raw(x - e, y, z, t3)),
                   (raw(x + e, y, z, t2) - raw(x - e, y, z, t2)) - (raw(x, y + e, z, t) - raw(x, y - e, z, t)))
      end
      v.length2 < 1e-16 ? V3::X : v.normalize
    end
  end
end
