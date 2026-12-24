# frozen_string_literal: true

# Makes the sheet of all nodes for users: docs/Cricket nodes.pdf, with an icon, name and one line for each node, in the order of the menu.
#   ruby tools/node_sheet.rb [out.pdf]
# Needs Edge or Chrome (or CRICKET_BROWSER) to print the page.
require 'json'
require 'tmpdir'
require 'cgi'
require_relative '../cricket/engine'

module Cricket
  module NodeSheet
    ROOT = File.expand_path('..', __dir__)
    BROWSERS = [ENV['CRICKET_BROWSER'], 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', 'C:/Program Files/Microsoft/Edge/Application/msedge.exe',
                'C:/Program Files/Google/Chrome/Application/chrome.exe', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', '/usr/bin/google-chrome'].freeze
    # What each category is for, in a few words.
    ABOUT = {
      'Controls' => 'What you change: sliders, switches, curves, and shapes from your model', 'Maths' => 'Sums, waves, random numbers and choices',
      'Lists' => 'Picking, sorting and combining many things at once', 'Vectors' => 'Points, directions and planes', 'Measure' => 'Sizes, distances, angles and crossings',
      'Curves' => 'Drawing, dividing and changing lines', 'Surfaces' => 'Skins, sails and panels', 'Solids' => 'Bodies, and cutting or joining them',
      'Meshes' => 'Shapes made of small faces', 'Fields' => 'Soft, blended and hollow shapes, and lattices', 'Transform' => 'Moving, copying and bending',
      'Patterns' => 'Cells, tiles, holes and pictures', 'Growth' => 'Trees, swarms and things that build themselves', 'Folding' => 'Folds in paper, card and sheet',
      'Terrain' => 'Ground, water, streets and houses', 'Making' => 'From the model to the workshop', 'Structure' => 'How hard a frame works. For comparing ideas only',
      'Analysis' => 'Sun, shade and the best setting', 'Finish' => 'What SketchUp shows, and its colours'
    }.freeze
    PORTS = [['Flatten', 'All lists become one list'], ['Graft', 'Every item becomes a list of its own'], ['Simplify', 'Takes away layers of lists that hold only one thing'], ['Reverse', 'Last item first']].freeze

    module_function

    def h(s) = CGI.escapeHTML(s.to_s)
    # Up to the end of the first sentence that says what it does.
    def line(doc) = doc.to_s.gsub(/\s+/, ' ').sub(/\ABETA[^.]*\. ?/i, '')[/\A.*?[.?](?=\s+[A-Z]|\z)/] || doc.to_s

    # The tables of the help window, so both always say the same.
    def keys
      text = File.read(File.join(ROOT, 'cricket/ui/panels.js'), encoding: 'UTF-8')[/const KEYS = (\[.*?\n  \]);/m, 1] or raise 'The help in panels.js has moved'
      JSON.parse(text.gsub(/'((?:[^'\\]|\\.)*)'/) { JSON.generate(::Regexp.last_match(1)) })
    end

    def rows(list) = list.map { |k, v| "<tr><th>#{h(k)}</th><td>#{h(v)}</td></tr>" }.join

    def html
      specs = Registry.nodes
      specs = specs.values if specs.is_a?(Hash)
      by = specs.to_h { |n| [n.id, n] }
      body = Menu::LAYOUT.map do |cat, groups|
        parts = groups.map do |title, ids|
          cards = ids.map { |id| n = by.fetch(id); "<div class=n><i data-id='#{id}' data-cat='#{h(cat)}'></i><p><b>#{h(n.name)}</b> #{h(line(n.doc))}</p></div>" }
          # The heading stays with its first node.
          "<div class=keep><h3>#{h(title)}</h3>#{cards.first}</div>#{cards.drop(1).join}"
        end
        "<section id='#{h(cat)}'><h2><i data-cat='#{h(cat)}'></i>#{h(cat)}<small>#{h(ABOUT.fetch(cat))}</small><em>#{groups.values.sum(&:size)}</em></h2><div class=cols>#{parts.join}</div></section>"
      end
      contents = Menu::LAYOUT.map { |cat, g| "<a href='##{h(cat)}'><i data-cat='#{h(cat)}'></i><b>#{h(cat)}</b><em>#{g.values.sum(&:size)}</em><span>#{h(ABOUT.fetch(cat))}</span></a>" }
      js = %w[util icons].map { |f| File.read(File.join(ROOT, "cricket/ui/#{f}.js"), encoding: 'UTF-8') }
      <<~HTML
        <!doctype html><html lang="en"><meta charset="utf-8"><title>Cricket #{VERSION}: all nodes</title><style>#{CSS}</style><body>
        <header><h1>Cricket</h1><p class=lead>All #{specs.size} nodes and what they do</p>
        <p>A recipe is a row of nodes joined by wires. Every node takes something in, does one thing, and passes the result on. The nodes are in the
        same order here as in the menu of the canvas. In the pictures, grey is what goes in and blue is what the node makes.</p></header>
        <div class=contents>#{contents.join}</div>
        <section class=canvas><h2>On the canvas<small>Mouse and keyboard</small></h2><div class=cols>
        #{keys.map { |t, list| "<div class=box><h3>#{h(t)}</h3><table>#{rows(list)}</table></div>" }.join}
        <div class=box><h3>Right-click an input or output</h3><table>#{rows(PORTS)}</table></div></div></section>
        #{body.join}
        <footer>Cricket #{VERSION} for SketchUp 2027. Lengths are in millimetres and angles in degrees. The full list with every input is in docs/NODES.md.</footer>
        <script>#{js.join("\n")}
        document.querySelectorAll('i[data-cat]').forEach((i) => i.replaceWith(i.dataset.id ? CK.nodeIcon(i.dataset.id, i.dataset.cat, 27) : CK.icon(i.dataset.cat, 17)));
        </script></body></html>
      HTML
    end

    CSS = <<~STYLE
      @page { size: A4; margin: 12mm 11mm 13mm; @bottom-right { content: counter(page) " / " counter(pages); font: 7.5pt "Segoe UI", Arial, sans-serif; color: #667; } @bottom-left { content: "Cricket: all nodes"; font: 7.5pt "Segoe UI", Arial, sans-serif; color: #667; } }
      * { box-sizing: border-box; margin: 0; } body { font: 7.6pt/1.32 "Segoe UI", Arial, sans-serif; color: #26313d; }
      h1 { font-size: 30pt; line-height: 1.1; color: #16457e; } .lead { font-size: 14pt; margin: 1mm 0 3mm; } header p { font-size: 9.5pt; max-width: 165mm; } header { margin-bottom: 6mm; }
      svg { flex: none; fill: none; stroke: currentColor; stroke-width: 1.45; stroke-linecap: round; stroke-linejoin: round; }
      .in { color: #7d8894; stroke: #7d8894; } .out { color: #1b5fa8; stroke: #1b5fa8; } .dot, svg text { fill: currentColor; stroke: none; } svg text { font-family: Arial; font-weight: 700; } .soft { fill: currentColor; fill-opacity: .25; stroke: none; }
      .contents { display: grid; grid-template-columns: 1fr 1fr; gap: 1.2mm 8mm; margin-bottom: 7mm; } .contents a { display: flex; gap: 2mm; align-items: center; color: inherit; text-decoration: none; font-size: 8.4pt; } .contents b { flex: none; width: 17mm; } .contents em { flex: none; width: 5mm; text-align: right; font-style: normal; color: #1b5fa8; } .contents span { color: #556270; } .contents svg { color: #1b5fa8; }
      h2 { display: flex; align-items: center; gap: 2mm; font-size: 14pt; color: #16457e; border-bottom: .4mm solid #16457e; padding-bottom: .8mm; margin: 5mm 0 2.5mm; break-after: avoid; } h2 small { font-size: 8.6pt; font-weight: 400; color: #556270; margin-left: 1.5mm; } h2 em { margin-left: auto; font: 400 9pt "Segoe UI", Arial; color: #556270; }
      h3 { font-size: 8.2pt; color: #16457e; margin: 0 0 1.2mm; padding-top: 1mm; break-after: avoid; }
      .cols { columns: 3; column-gap: 6mm; } .n { display: flex; gap: 2mm; margin-bottom: 1.8mm; break-inside: avoid; } .n b { display: block; font-size: 8.2pt; line-height: 1.2; color: #111a24; } .keep, .box { break-inside: avoid; } .box { margin-bottom: 3mm; }
      table { border-collapse: collapse; width: 100%; } th { text-align: left; font-weight: 600; width: 47%; padding: .35mm 2mm .35mm 0; vertical-align: top; } td { padding: .35mm 0; vertical-align: top; }
      footer { margin-top: 6mm; padding-top: 2mm; border-top: .2mm solid #aab; color: #556270; }
    STYLE

    def make(out)
      exe = BROWSERS.find { |b| b && File.exist?(b) } or raise 'No Edge or Chrome found. Set CRICKET_BROWSER'
      Dir.mktmpdir('cricket-sheet') do |dir|
        page = File.join(dir, 'sheet.html')
        File.write(page, html)
        system(exe, '--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=#{dir}/profile", '--no-pdf-header-footer', "--print-to-pdf=#{File.expand_path(out)}", "file:///#{page}",
               out: File::NULL, err: File::NULL)
        sleep 0.5 # the browser still lets go of its profile
      end
      raise 'The browser did not make the PDF' unless File.exist?(out)

      puts "Wrote #{out}"
    end
  end
end

Cricket::NodeSheet.make(ARGV[0] || File.join(Cricket::NodeSheet::ROOT, 'docs/Cricket nodes.pdf')) if $PROGRAM_NAME == __FILE__
