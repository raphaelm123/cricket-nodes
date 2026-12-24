# frozen_string_literal: true

require 'securerandom'
require_relative 'mesh'

module Cricket
  # BTLx files, which joinery machines for timber read: a straight blank for each timber, and what has to be sawn, milled
  # and drilled on it, measured from one of its four long sides.
  #
  # The blank lies with its corner at 0: x along it, y over its height, z over its width. Each side has a corner of its
  # own from which it is measured, x along the timber, y across it, and depths go into the wood.
  module Btlx
    VERSION = '2.0.0' # the oldest that has everything used here, so that most machines read it
    SITE = 'https://www.design2machine.com'

    # length, height, width of the blank. steps: [name, side, { parameter => value }]. odd: joints that do not fit in the format.
    Work = Struct.new(:length, :height, :width, :steps, :odd) do
      # The blank is measured on its own, so only a mirror image is another timber.
      def transform(xf) = xf.determinant.negative? ? nil : self
      def mark = nil
    end

    # Where a side is measured from, in the timber as it lies in the model.
    Side = Struct.new(:number, :o, :x, :y, :out) do
      def across(p) = (d = p - o) && [d.dot(x), d.dot(y), d.dot(out)]
      def turned(v) = [v.dot(x), v.dot(y), v.dot(out)]
    end

    class Odd < StandardError; end

    module_function

    # member: a Timber::Member. solid: what became of it.
    def work(member, solid)
      along = solid.verts.map { |p| (p - member.a).dot(member.d) }.minmax
      up = member.z
      deep = member.y * -1
      o = member.at(along[0]) - (up * (member.h / 2)) - (deep * (member.w / 2))
      h, w = up * member.h, deep * member.w
      sides = [Side.new(1, o, member.d, deep, up * -1), Side.new(2, o + h, member.d, up * -1, deep * -1),
               Side.new(3, o + h + w, member.d, deep * -1, up), Side.new(4, o + w, member.d, up, deep)]
      steps = []
      odd = []
      member.work.each do |kind, *args|
        kind == :odd ? odd << args[0] : steps << send("#{kind}_step", sides, member, *args)
      rescue Odd => e
        odd << e.message
      end
      Work.new(along[1] - along[0], member.h, member.w, steps, odd.uniq)
    end

    # The side that looks this way.
    def facing(sides, way, what)
      s = sides.max_by { |q| q.out.dot(way) }
      raise Odd, what if s.out.dot(way) < 0.999999

      s
    end

    def width_of(side, member) = side.number.odd? ? member.w : member.h
    def degrees(a) = a * 180 / Math::PI

    # Angle and inclination of a cut, from the direction in which the timber stays, as one side sees it.
    def slant(side, keep, start)
      x, y, z = side.turned(keep)
      [degrees(Math.atan2(start ? x : -x, -y)), degrees(Math.acos(z.clamp(-1, 1)))]
    end

    def cut_step(sides, member, point, keep, at)
      start = at.zero?
      side = sides.min_by { |s| s.out.dot(keep).abs + (s.y.dot(keep).positive? ? 0.001 : 0) }
      n = side.turned(keep)
      raise Odd, 'an end that is cut almost along the timber' if n[0].abs < 0.002

      x = side.across(point).zip(n).sum { |a, b| a * b } / n[0] # where it meets the edge that is measured from
      a, i = slant(side, keep, start)
      ['JackRafterCut', side.number, { 'Orientation' => start ? 'start' : 'end', 'StartX' => x, 'StartY' => 0, 'StartDepth' => 0, 'Angle' => a, 'Inclination' => i }]
    end

    def tenon_step(sides, member, middle, keep, along, long, thick, deep, at)
      start = at.zero?
      # The side the narrow edge of the tenon looks at.
      side = sides.max_by { |s| along.dot(s.out).abs }
      along *= -1 if along.dot(side.out).positive? # down into the wood
      line = side.out.cross(keep)
      raise Odd, 'a tenon that is turned in its timber' if line.length < 1e-6 || line.normalize.dot(along).abs > 1e-4

      x, y, z = side.across(middle - (along * (long / 2)))
      a, i = slant(side, keep, start)
      ['Tenon', side.number, { 'Orientation' => start ? 'start' : 'end', 'StartX' => x, 'StartY' => y, 'StartDepth' => -z, 'Angle' => a, 'Inclination' => i, 'Rotation' => 90,
                               'LengthLimitedTop' => 'yes', 'LengthLimitedBottom' => 'yes', 'Length' => long, 'Width' => thick, 'Height' => deep, 'Shape' => 'square', 'ShapeRadius' => 0, 'Chamfer' => 'no' }]
    end

    def mortise_step(sides, _member, middle, out, along, long, thick, deep)
      side = facing(sides, out, 'a mortise in a corner of the timber')
      along *= -1 if along.dot(side.x) < -1e-9
      x, y, = side.across(middle - (along * (long / 2)))
      u, v, = side.turned(along)
      ['Mortise', side.number, { 'StartX' => x, 'StartY' => y, 'StartDepth' => 0, 'Angle' => degrees(Math.atan2(v, u)), 'Slope' => 90, 'Inclination' => 90, 'LengthLimitedTop' => 'yes',
                                 'LengthLimitedBottom' => 'yes', 'Length' => long, 'Width' => thick, 'Depth' => deep, 'Shape' => 'square', 'ShapeRadius' => 0 }]
    end

    def drill_step(sides, _member, point, way, diameter)
      side = sides.max_by { |s| s.out.dot(way).abs }
      way *= -1 if way.dot(side.out).positive?
      p = side.across(point)
      x, y, z = side.turned(way)
      raise Odd, 'a peg almost along the timber' if z.abs < 0.1

      k = -p[2] / z
      flat = Math.hypot(x, y)
      ['Drilling', side.number, { 'StartX' => p[0] + (x * k), 'StartY' => p[1] + (y * k), 'Angle' => flat < 1e-9 ? 0 : degrees(Math.atan2(y, -x)) % 360,
                                  'Inclination' => degrees(Math.atan2(-z, flat)), 'DepthLimited' => 'no', 'Depth' => 0, 'Diameter' => diameter }]
    end

    # A notch over the whole width. floor: a point on its bottom and its first edge. up: out of the wood. edge: along its
    # edges. over: from the first edge to the second.
    def lap_step(sides, member, floor, up, edge, over, long, _)
      side = facing(sides, up, 'a half lap in a corner of the timber')
      edge *= -1 if edge.dot(side.y).negative?
      raise Odd, 'a half lap almost along the timber' if edge.dot(side.y) < 0.01

      floor += over * long if over.dot(side.x).negative?
      x, y, z = side.across(floor)
      u, v, = side.turned(edge)
      ['Lap', side.number, { 'Orientation' => 'start', 'StartX' => x - (y * u / v), 'StartY' => 0, 'Angle' => degrees(Math.atan2(v, -u)), 'Inclination' => 90, 'Slope' => 0, 'Length' => long,
                             'Width' => width_of(side, member), 'Depth' => -z, 'LeadAngleParallel' => 'yes', 'LeadAngle' => 90, 'LeadInclinationParallel' => 'yes', 'LeadInclination' => 90,
                             'MachiningLimits' => { 'FaceLimitedStart' => 'yes', 'FaceLimitedEnd' => 'yes', 'FaceLimitedFront' => 'no', 'FaceLimitedBack' => 'no', 'FaceLimitedTop' => 'no', 'FaceLimitedBottom' => 'yes' } }]
    end

    # ---- the file --------------------------------------------------------------------------

    NAMES = { 'JackRafterCut' => 'Cut', 'Tenon' => 'Tenon', 'Mortise' => 'Mortise', 'Drilling' => 'Hole', 'Lap' => 'Half lap' }.freeze

    def n(v) = v.is_a?(Numeric) ? format('%.4f', v).sub(/\.?0+\z/, '').then { |s| s == '-0' ? '0' : s } : v
    def x(s) = s.to_s.encode(xml: :text).gsub('"', '&quot;')

    # parts: [[number, name, material, count, Work], ...]
    def file(title, parts, time = Time.now)
      rows = parts.each_with_index.flat_map { |(number, name, material, count, work), k| part(number, name, material, count, work, k + 1) }
      ['<?xml version="1.0" encoding="UTF-8"?>',
       %(<BTLx xmlns="#{SITE}" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="#{SITE} #{SITE}/btlx/btlx_#{VERSION.tr('.', '_')}.xsd" Version="#{VERSION}" Language="en">),
       '  <FileHistory>', %(    <InitialExportProgram CompanyName="" ProgramName="Cricket" ProgramVersion="#{Cricket::VERSION}" ComputerName="" UserName="" FileName="" Date="#{time.strftime('%Y-%m-%d')}" Time="#{time.strftime('%H:%M:%S')}" Comment=""/>), '  </FileHistory>',
       %(  <Project Name="#{x(title)}">), '    <Parts>', *rows, '    </Parts>', '  </Project>', '</BTLx>', ''].join("\r\n")
    end

    def part(number, name, material, count, work, order)
      steps = work.steps.sort_by.with_index { |(kind, *), i| [%w[JackRafterCut Tenon Lap Mortise Drilling].index(kind), i] }
      out = [%(      <Part SingleMemberNumber="#{number.to_s[/\d+/] || order}" AssemblyNumber="" OrderNumber="#{order}" Designation="#{x(name)}" Annotation="" Group="" Package="" Material="#{x(material)}" ) +
             %(TimberGrade="" QualityGrade="" Count="#{count}" Length="#{n(work.length)}" Height="#{n(work.height)}" Width="#{n(work.width)}">),
             # Every piece needs a place of its own. The machine does not use it, so they lie beside each other.
             '        <Transformations>',
             *Array.new(count) do |k|
               %(          <Transformation GUID="{#{SecureRandom.uuid.upcase}}"><Position><ReferencePoint X="0" Y="#{n(order * 1000)}" Z="#{n(k * (work.width + 50))}"/><XVector X="1" Y="0" Z="0"/><YVector X="0" Y="1" Z="0"/></Position></Transformation>)
             end,
             '        </Transformations>', '        <ReferenceSide Side="3" Align="no"/>']
      return out << '      </Part>' if steps.empty?

      out << '        <Processings>'
      steps.each_with_index do |(kind, side, values), i|
        out << %(          <#{kind} Name="#{NAMES[kind]}" Process="yes" Priority="0" ProcessID="#{i + 1}" ReferencePlaneID="#{side}">)
        values.each { |k, v| out << (v.is_a?(Hash) ? "            <#{k} #{v.map { |a, b| "#{a}=\"#{b}\"" }.join(' ')}/>" : "            <#{k}>#{n(v)}</#{k}>") }
        out << "          </#{kind}>"
      end
      out << '        </Processings>' << '      </Part>'
    end
  end
end
