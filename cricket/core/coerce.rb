# frozen_string_literal: true

module Cricket
  # Turns typed-in JSON literals into engine values, and converts between types
  # when a wire joins two different ones.
  module Coerce
    NUMBER = /\A\s*[-+]?(\d+\.?\d*|\.\d+)(e[-+]?\d+)?\s*\z/i

    module_function

    # JSON literal -> engine value. For points/vectors, [1,2,3] is ONE point.
    def literal(value, type)
      case value
      when Array
        if %i[point vector plane any geometry field transform].include?(type) && value.size == 3 && value.all?(Numeric) && type != :any
          return convert(xyz(value), type)
        end

        value.map { |v| literal(v, type) }
      when Hash then literal_hash(value, type)
      else convert(value, type)
      end
    end

    # {"origin":, "normal":} or {"origin":, "x":, "y":} is a plane, {"points":} a curve. Both still have to suit the input.
    def literal_hash(h, type)
      if h.key?('origin') || h.key?('normal')
        o = xyz(h['origin'] || [0, 0, 0], 'origin')
        return convert(Frame.new(o, xyz(h['x'], 'x'), xyz(h['y'], 'y')), type) if h['x'] && h['y']

        return convert(Frame.from_normal(o, xyz(h['normal'] || [0, 0, 1], 'normal')), type)
      end
      if h.key?('points')
        raise CricketError, 'The points of a curve must be a list such as [[0, 0, 0], [100, 0, 0]]' unless h['points'].is_a?(Array)

        return convert(Curve.new(h['points'].map { |p| xyz(p, 'points') }, closed: h['closed'] ? true : false, smooth: h['smooth'] ? true : false), type)
      end

      raise CricketError, h.empty? ? "Expected #{type}, got nothing" : "Cannot read #{h.keys.first(5).join(', ')} as #{type}"
    end

    # Up to three typed-in numbers => a point.
    def xyz(list, what = nil)
      fine = list.is_a?(Array) && list.size.between?(1, 3) && list.all? { |n| n.is_a?(Numeric) || (n.is_a?(String) && n.match?(NUMBER)) }
      raise CricketError, "#{"#{what}: " if what}expected three numbers such as [0, 0, 100], got #{list.is_a?(Array) ? "[#{list.first(4).map { |n| n.nil? ? 'nothing' : text(n)[0, 20] }.join(', ')}]" : describe(list)}" unless fine

      V3.new(*list.map { |n| number(n) })
    end

    # Converts a whole (possibly nested) value.
    def deep(value, type) = value.is_a?(Array) ? value.map { |v| deep(v, type) } : convert(value, type)

    def convert(v, type)
      return nil if v.nil?

      complete(v) if type != :any && (v.is_a?(Curve) || v.is_a?(Surface))
      case type
      when :any then v
      when :number then number(v)
      when :int then number(v).round
      when :bool
        return v if [true, false].include?(v)
        return !%w[false no off 0].include?(v.downcase) if v.is_a?(String)

        !number(v).zero?
      when :text then text(v)
      when :color then color(v)
      when :point then point(v)
      when :vector then v.is_a?(Curve) ? v.points.last - v.points.first : point(v, :vector)
      when :plane then v.is_a?(Frame) ? v : Frame.new(point(v))
      when :curve then v.is_a?(Curve) ? v : bad(v, type)
      when :surface then v.is_a?(Surface) ? v : bad(v, type)
      when :mesh
        return v if v.is_a?(Mesh)
        return v.to_mesh if v.respond_to?(:to_mesh) # Surface and closed Curve get this from geom/
        return Mesh.join(FrameTools.bake(v).grep(Mesh)) if v.is_a?(Instance)

        bad(v, type)
      when :geometry
        case v
        when Mesh, Curve, Surface, Instance, V3 then v
        when Frame then v.origin
        else bad(v, type)
        end
      when :field
        case v
        when Field then v
        when V3, Frame then Field.ball(point(v), 0.0)
        when Curve then Field.bar(v.closed ? v.points + [v.points[0]] : v.points, 0.0)
        when Mesh, Surface, Instance then Field.mesh(convert(v, :mesh))
        else raise CricketError, "Expected a shape, got #{describe(v)}"
        end
      when :transform
        case v
        when Xform then v
        when V3 then Xform.translate(v)
        when Frame then v.to_xform # from the ground to this plane
        when Instance then v.xform
        else bad(v, type)
        end
      else v
      end
    end

    # Only a script can make these; every other node counts on real curves and surfaces.
    def complete(v)
      if v.is_a?(Curve)
        raise CricketError, 'This curve has no points' if v.points.empty?
      elsif v.rows.size < 2 || (n = v.rows[0].size) < 2 || v.rows.any? { |r| r.size != n }
        raise CricketError, 'This surface is not complete. It needs at least 2 rows of 2 points, and as many points in every row'
      end
    end

    def number(v)
      case v
      when Integer
        raise CricketError, 'This number is too large to use' if v.bit_length > 1000

        v
      when Float
        raise CricketError, 'Got a number that is endless or no real number' unless v.finite?

        v
      when true then 1
      when false then 0
      when NUMBER then number(v.to_f)
      when V3 then v.length
      when Curve then v.respond_to?(:length) ? v.length : bad(v, :number)
      else bad(v, :number)
      end
    end

    def point(v, type = :point)
      case v
      when V3 then v
      when Frame then type == :vector ? v.z : v.origin
      when Numeric then type == :vector ? V3.new(0, 0, v) : bad(v, type)
      when Instance then v.xform.o
      when /\A\s*\{?\s*[-\d.]+\s*[,;]\s*[-\d.]+\s*([,;]\s*[-\d.]+\s*)?\}?\s*\z/
        parts = v.scan(/[-\d.]+/)
        parts.all?(NUMBER) ? V3.new(*parts.map { |n| number(n) }) : bad(v, type)
      else bad(v, type)
      end
    end

    def color(v)
      return v if v.is_a?(String)

      bad(v, :color)
    end

    def text(v)
      case v
      when Float then v == v.round && v.abs < 1e15 ? v.to_i.to_s : v.round(4).to_s
      when String then v
      else
        return v.to_s if v.is_a?(Symbol) || v.is_a?(Integer) || [true, false].include?(v)

        s = v.inspect
        s.start_with?('#<') ? describe(v) : s
      end
    end

    NAMES = { V3 => 'a point', Frame => 'a plane', Curve => 'a curve', Surface => 'a surface', Mesh => 'a mesh',
              Instance => 'a placed copy', Xform => 'a transform', String => 'text', TrueClass => 'yes or no', FalseClass => 'yes or no',
              Hash => 'a group of settings', Array => 'a list', NilClass => 'nothing' }.freeze

    def describe(v) = NAMES[v.class] || (v.is_a?(Field) && 'a field') || (v.is_a?(Numeric) ? 'a number' : v.class.name.split('::').last.downcase)
    def bad(v, type)
      hint = v.is_a?(Field) ? '. Use "Field to solid" first' : ''
      raise CricketError, "Expected #{type}, got #{describe(v)}#{hint}"
    end
  end
end
