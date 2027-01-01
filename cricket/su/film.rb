# frozen_string_literal: true

module Cricket
  # Runs a slider from its lowest to its highest value and saves a picture of the view at each step.
  module Film
    MOST = 300
    WIDTH = 1600

    module_function

    def ask(d, id, frames)
      n = Host.graph(d).fetch(id)
      raise CricketError, 'Only a number slider can play' unless n.type == 'slider'

      folder = UI.select_directory(title: "Pictures of #{n.title}: choose a folder") or return
      save(d, id, frames, folder)
    end

    # => number of pictures. Each picture is rolled back before the next one starts.
    def save(d, id, frames, folder)
      n = Host.graph(d).fetch(id)
      raise CricketError, 'Only a number slider can play' unless n.type == 'slider'

      from, to, step = %w[min max step].map { |k| n.inputs.fetch(k, n.spec.inputs[k.to_sym].default).to_f }
      values = Film.values(from, to, step, frames)
      model = d.model
      view = model.active_view
      name = n.title.gsub(/[^\w -]/, '').strip
      name = 'Frame' if name.empty?
      raise CricketError, 'There are pictures with these names in that folder already. Choose an empty one' if (1..values.size).any? { |i| File.exist?(File.join(folder, format('%s %03d.png', name, i))) }

      begin
        values.each_with_index do |v, i|
          graph = Host.graph(d)
          Host.set_control(graph, id, v)
          Host.frame(d, graph) do
            view.refresh
            file = File.join(folder, format('%s %03d.png', name, i + 1))
            height = (WIDTH * view.vpheight / view.vpwidth.to_f).round
            written = view.write_image(filename: file, width: WIDTH, height: height, antialias: true)
            raise CricketError, "Could not save picture #{i + 1}" unless written && File.size?(file)
          end
          Sketchup.status_text = "Cricket: picture #{i + 1} of #{values.size}"
        end
      ensure
        Sketchup.status_text = ''
        view.refresh if model.valid? && model == Sketchup.active_model
      end
      values.size
    end

    # Even steps from one end to the other, without showing the same value twice.
    def values(from, to, step, frames)
      n = frames.to_i.clamp(2, MOST)
      list = Array.new(n) do |i|
        v = from + ((to - from) * i / (n - 1.0))
        v = from + (((v - from) / step).round * step) if step.positive?
        v = v.clamp(*[from, to].minmax).round(6)
        v == v.round ? v.round : v
      end
      list.uniq
    end
  end
end
