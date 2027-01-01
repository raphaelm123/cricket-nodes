# frozen_string_literal: true

require 'sketchup'
require 'extensions'

module Cricket
  unless file_loaded?(__FILE__)
    # Older versions have no procedures and cannot even read the rest of Cricket, so they get one message instead.
    fits = Sketchup.version.to_i >= 27 && defined?(Sketchup::Procedure)
    ext = SketchupExtension.new('Cricket', File.join(__dir__, 'cricket', fits ? 'main' : 'too_old'))
    ext.version = '0.10.0'
    ext.creator = 'Cricket'
    ext.copyright = '2026 raphaelm123 and the Cricket contributors, MIT licence'
    ext.description = 'Build shapes from connected nodes, like Grasshopper. Every recipe is a live SketchUp component with its own controls. Needs SketchUp 2027 or newer.'
    Sketchup.register_extension(ext, true)
    file_loaded(__FILE__)
  end
end
