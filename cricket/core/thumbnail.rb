# frozen_string_literal: true

module Cricket
  # Read a bounded sample of already-computed geometry. Only projected coordinates
  # leave Ruby. A preview must never run a node or request additional geometry.
  class Thumbnail
    LIMIT = 240

    def self.of(outputs)
      return [] unless outputs.is_a?(Hash)

      preview = new
      outputs.each_value do |value|
        preview.visit(value)
        break unless preview.lines.empty?
      end
      preview.lines
    rescue StandardError, SystemStackError
      [] # Script outputs can include incomplete geometry.
    end

    attr_reader :lines

    def initialize
      @lines = []
      @budget = LIMIT * 4
    end

    def visit(value, transform = nil, depth = 0)
      return if depth > 12 || full?

      @budget -= 1
      case value
      when Mesh
        sample(value.faces, 60) { |face| path(face, true, transform, value.verts) }
      when Curve
        path(value.points, value.closed, transform)
      when Surface
        sample(value.rows, 12) { |row| path(row, value.closed_u, transform, nil, 12) }
        rows = value.rows
        return if rows.empty?

        sample(0...rows.first.size, 8) do |col|
          path(rows, value.closed_v, transform, nil, 12) { |row| row[col] }
        end
      when Instance
        visit(value.shape, transform ? transform * value.xform : value.xform, depth + 1)
      when Part
        visit(value.geometry, transform, depth + 1)
      when Array
        sample(value, LIMIT) { |item| visit(item, transform, depth + 1) }
      when V3
        point = project(value, transform)
        @lines << [*point, *point] if point
      end
    end

    private

    def full? = @budget <= 0 || @lines.size >= LIMIT

    def sample(items, limit)
      count = [items.size, limit].min
      count.times do |i|
        break if full?

        index = count == 1 ? 0 : i * (items.size - 1) / (count - 1)
        yield(items.is_a?(Range) ? index : items[index])
      end
    end

    def path(points, closed, transform, verts = nil, limit = LIMIT)
      return if points.size < 2

      first = previous = nil
      sample(points, limit) do |p|
        @budget -= 1
        p = yield(p) if block_given?
        current = project(verts ? verts[p] : p, transform)
        @lines << [*previous, *current] if previous && current
        first ||= current
        previous = current
      end
      @lines << [*previous, *first] if closed && first && previous && !full?
    end

    def project(p, transform)
      return unless p.is_a?(V3)

      p = transform.point(p) if transform
      x = (p.x - p.y) * 0.8660254
      y = (p.x + p.y) * 0.5 - p.z
      [x, y] if x.finite? && y.finite?
    end
  end
end
