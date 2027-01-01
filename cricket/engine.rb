# frozen_string_literal: true

# Loads the whole engine. Works with plain Ruby and inside SketchUp.
module Cricket
  VERSION = '0.10.0'
  ROOT = __dir__
end
%w[types gallery registry menu coerce matter port_lists graph rounds blocks kept library script script_examples draft finer canvas_commands help states conditions slider_info handles expose evaluator search searching expression report].each { |f| require_relative "core/#{f}" }
Dir[File.join(__dir__, 'geom', '*.rb')].sort.each { |f| require f }
Dir[File.join(__dir__, 'nodes', '*.rb')].sort.each { |f| require f }
