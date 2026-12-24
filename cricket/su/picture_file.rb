# frozen_string_literal: true

module Cricket
  # Brings a picture file into a recipe: from the button in Entity Info, or for Claude.
  module PictureFile
    PREFIX = 'cricket_picture_'
    SIDE = 240 # pixels along the longest side. More makes every model file heavier and shows little
    TYPES = 'Pictures|*.png;*.jpg;*.jpeg;*.bmp;*.tif;*.tiff||'

    module_function

    def nodes(graph) = graph.nodes.each_value.select { |n| n.type == 'picture' }

    def choose(definition, id)
      file = UI.openpanel('Choose picture', nil, TYPES) or return
      Host.edit(definition, [{ 'op' => 'picture', 'id' => id, 'file' => file }])
      Editor.show(definition, 'picture') if Editor.visible? && Host.current == definition
    rescue CricketError => e
      UI.messagebox(e.message)
    rescue StandardError => e
      Cricket.log(e)
      UI.messagebox("This picture cannot be read: #{e.message}")
    end

    # => PNG text of a small copy
    def read(path)
      raise CricketError, "There is no file '#{path}'" unless File.file?(path.to_s)

      rep = begin
        Sketchup::ImageRep.new(path)
      rescue StandardError
        raise CricketError, "'#{File.basename(path)}' is not a picture SketchUp can read. Use a PNG or JPG"
      end
      w = rep.width
      h = rep.height
      raise CricketError, "'#{File.basename(path)}' is empty" unless w.positive? && h.positive?

      k = [SIDE / [w, h].max.to_f, 1.0].min
      nw = [(w * k).round, 1].max
      nh = [(h * k).round, 1].max
      n = (1 / k).ceil.clamp(1, 4) # looks at up to 4 x 4 places for each small pixel
      px = Array.new(nw * nh * 3)
      nh.times do |j|
        nw.times do |i|
          r = g = b = 0.0
          n.times do |q|
            n.times do |p|
              c = rep.color_at_uv((i + ((p + 0.5) / n)) / nw, 1 - ((j + ((q + 0.5) / n)) / nh), false)
              a = c.alpha / 255.0
              r += (c.red * a) + (255 * (1 - a))
              g += (c.green * a) + (255 * (1 - a))
              b += (c.blue * a) + (255 * (1 - a))
            end
          end
          o = ((j * nw) + i) * 3
          px[o] = (r / (n * n)).round
          px[o + 1] = (g / (n * n)).round
          px[o + 2] = (b / (n * n)).round
        end
      end
      Picture.encode(nw, nh, px.pack('C*'))
    end
  end
end
