# frozen_string_literal: true

module Cricket
  # Own random numbers, so a seed gives the same design in every version of Ruby.
  # Two combined generators (L'Ecuyer 1988); all sums stay in small, fast integers.
  class Rng
    M1 = 2_147_483_563
    M2 = 2_147_483_399

    def initialize(seed = 0)
      s = seed.to_i % 1_000_000_007
      @a = ((s * 7919) + 12_345) % (M1 - 1) + 1
      @b = ((s * 104_729) + 67_891) % (M2 - 1) + 1
      12.times { int }
    end

    def int
      @a = (@a * 40_014) % M1
      @b = (@b * 40_692) % M2
      z = @a - @b
      z < 1 ? z + M1 - 1 : z
    end

    # 0 up to, but not including, 1.
    def float = (int - 1) / (M1 - 1).to_f
    def between(low, high) = low + ((high - low) * float)
    def below(n) = (float * n).floor

    def shuffle(list)
      out = list.dup
      (out.size - 1).downto(1) { |i| j = below(i + 1); out[i], out[j] = out[j], out[i] }
      out
    end

    # Even spread of directions.
    def direction
      z = between(-1.0, 1.0)
      a = float * 2 * Math::PI
      r = Math.sqrt(1 - (z * z))
      V3.new(r * Math.cos(a), r * Math.sin(a), z)
    end
  end

  # Finds near neighbours quickly by sorting points into cubes.
  class PointHash
    def initialize(size)
      @size = size.to_f
      @cells = {}
    end

    def add(p, value = p)
      (@cells[key(p.x, p.y, p.z)] ||= []) << [p, value]
    end

    # Value of the first point closer than `limit` (no more than the cube size), or nil.
    def near(p, limit = @size)
      kx, ky, kz = key(p.x, p.y, p.z)
      (kx - 1..kx + 1).each do |i|
        (ky - 1..ky + 1).each do |j|
          (kz - 1..kz + 1).each do |k|
            cell = @cells[[i, j, k]] or next
            cell.each { |q, v| return v if (!block_given? || yield(v)) && q.distance(p) < limit }
          end
        end
      end
      nil
    end

    private

    def key(x, y, z) = [(x / @size).floor, (y / @size).floor, (z / @size).floor]
  end
end
