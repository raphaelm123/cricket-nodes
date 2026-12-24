# frozen_string_literal: true

module Cricket
  # A material with more than a colour travels as text, in every place where a colour can go:
  #   "material:Brass|#b08d57ff|0.9|0.25"             (name, colour with opacity, metal, rough)
  #   "material:Lamp|#ffffffff|0|0.5|5000|#fff8dc"     (and how bright it glows, and in which colour)
  module Matter
    PREFIX = 'material:'
    PRESETS = { # metal, rough, see-through in percent
      'polished metal' => [1.0, 0.08, 0], 'brushed metal' => [1.0, 0.42, 0], 'glass' => [0.0, 0.03, 65], 'water' => [0.1, 0.05, 35],
      'light' => [0.0, 0.5, 0], 'glossy' => [0.0, 0.12, 0], 'satin' => [0.0, 0.45, 0], 'matt' => [0.0, 0.95, 0]
    }.freeze
    OWN = 'own values'
    LAMP = 5000 # cd/m2, a bright lamp cover
    Kind = Struct.new(:name, :hex, :alpha, :metal, :rough, :glow, :light)

    module_function

    def write(name, colour, metal, rough, see_through, glow = 0, light = nil)
      rgb = Palette.rgb(colour).map { |c| format('%02x', c) }.join
      name = name.to_s.gsub(/[|\r\n]/, ' ').strip[0, 60]
      name = "##{rgb}" if name.empty?
      "#{PREFIX}#{name}|##{rgb}#{format('%02x', (255 * (1 - (see_through / 100.0))).round)}|#{metal.to_f.round(3)}|#{rough.to_f.round(3)}" +
        (glow.positive? ? "|#{glow.to_f.round(1)}|##{light ? Palette.rgb(light).map { |c| format('%02x', c) }.join : rgb}" : '')
    end

    # nil for a plain colour or the name of a material.
    def read(text)
      return unless text.is_a?(String) && text.start_with?(PREFIX)

      name, hex, metal, rough, glow, light = text.delete_prefix(PREFIX).split('|')
      Kind.new(name, hex[0, 7], hex[7, 2].hex / 255.0, metal.to_f, rough.to_f, glow.to_f, light || hex[0, 7])
    end

    # SketchUp has no glowing materials. Enscape has, and keeps its settings on the material in this form.
    def enscape(kind)
      <<~XML.chomp.prepend("\uFEFF")
        <?xml version="1.0" encoding="utf-8"?>
        <SketchupMaterial xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" Version="2">
          <Type>GENERIC</Type>
          <DoubleSided>false</DoubleSided>
          <Opacity>#{kind.alpha.round(3)}</Opacity>
          <DiffuseColor>#{kind.hex.upcase}</DiffuseColor>
          <ImageFade>1</ImageFade>
          <EmissiveColor>#{kind.light.upcase}</EmissiveColor>
          <EmissiveStrength>#{kind.glow}</EmissiveStrength>
          <TintColor>#FFFFFF</TintColor>
          <Roughness>#{kind.rough}</Roughness>
          <BumpAmount>0</BumpAmount>
          <Metallic>#{kind.metal}</Metallic>
          <Specular>0.5</Specular>
          <IndexOfRefraction>1.5</IndexOfRefraction>
          <IsSolidGlass>false</IsSolidGlass>
          <BumpMapType>UNDEFINED</BumpMapType>
          <TextureWidth>1</TextureWidth>
          <TextureHeight>1</TextureHeight>
        </SketchupMaterial>
      XML
    end
  end
end
