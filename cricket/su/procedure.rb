# frozen_string_literal: true

module Cricket
  # The one SketchUp procedure behind every Cricket component. It must be registered
  # before a model opens, or SketchUp cannot reconnect the components saved in it.
  class RecipeProcedure < Sketchup::Procedure
    ID = 'cricket.recipe'
    STATE = 'cricket_state_'
    PRESS = 'cricket_press_'
    SHOWN = 12 # saved settings with a button of their own; the canvas lists them all

    def initialize = super(id: ID, description: 'Cricket recipe', version: 1)

    # SketchUp does not say which component this is for; it is the selected one.
    def declare_params_and_ui(args)
      d = Host.selected_definition(args[:model])
      ui = {}
      if d
        g = Host.graph(d)
        g.published.each do |n|
          ui[key(n)] = if POINT_EDITORS.include?(n.type) then curve_button(n)
                       elsif n.type == 'button' then { widgetType: 'button', label: n.title }
                       else widget(n)
                       end
        end
        PictureFile.nodes(g).first(4).each { |n| ui[PictureFile::PREFIX + n.id] = { widgetType: 'button', label: "#{n.title}: choose picture" } }
        TableChooser.nodes(g).first(4).each { |n| ui[TableChooser::PREFIX + n.id] = { widgetType: 'button', label: "#{n.title}: choose table" } }
        CutFiles.nodes(g).first(4).each { |n| ui[CutFiles::PREFIX + n.id] = { widgetType: 'button', label: "#{n.title}: save DXF" } }
        LayoutSheets.nodes(g).first(4).each { |n| ui[LayoutSheets::PREFIX + n.id] = { widgetType: 'button', label: "#{n.title}: save" } }
        PackWindow.exports(g).first(4).each { |n| ui[PackWindow::PREFIX + n.id] = { widgetType: 'button', label: "#{n.title}: save everything" } }
        g.states.first(SHOWN).each_with_index { |s, i| ui["#{STATE}#{i}"] = { widgetType: 'button', label: "Use: #{s['name']}" } }
        ui['cricket_handles'] = { widgetType: 'button', label: 'Handles in the model', description: 'Drag the sizes in the model itself' } if Handles.sliders(g).any?
        ui['cricket_save'] = { widgetType: 'button', label: 'Save settings' } if g.published.any?
        ui['cricket_draft'] = { widgetType: 'button', label: g.draft ? 'Show full detail' : 'Draft (light and quick)' }
        ui['cricket_bake'] = { widgetType: 'button', label: 'Bake a plain copy' }
        ui['cricket_open'] = { widgetType: 'button', label: 'Open in Cricket' }
      end
      JSON.generate(ui)
    rescue StandardError => e
      Cricket.log(e)
      '{}'
    end

    # The nodes that have something in Entity Info, as declare_params_and_ui makes it.
    def in_info(g)
      buttons = [PictureFile.nodes(g), TableChooser.nodes(g), CutFiles.nodes(g), LayoutSheets.nodes(g), PackWindow.exports(g)]
      g.published + buttons.flat_map { |l| l.first(4) }
    end

    # What a control or the button of a node is called in Entity Info.
    def key(node)
      case node.type
      when *POINT_EDITORS then CurveWindow::PREFIX
      when 'button' then PRESS
      when 'picture' then PictureFile::PREFIX
      when 'table_file' then TableChooser::PREFIX
      when CutFiles::TYPE then CutFiles::PREFIX
      when LayoutSheets::TYPE then LayoutSheets::PREFIX
      when 'export' then PackWindow::PREFIX
      else ''
      end + node.id
    end

    # SketchUp asks this when it has made the controls and after every change of one. Without an answer all are shown.
    def get_widget_states(args)
      d = Host.selected_definition(args[:model]) or return {}
      return {} unless Host.conditions?(d)

      g = Host.apply_values(Host.graph(d), args[:parameters] || {})
      ruled = Conditions.ruled(g) & in_info(g)
      ruled.to_h { |n| [key(n), { visible: !Conditions.hidden?(g, n) }] }
    rescue StandardError => e
      Cricket.log(e)
      {}
    end

    def curve_button(node) = { widgetType: 'button', label: "#{node.title}: edit curve" }

    def widget(node)
      label = node.title
      w = case node.type
          when 'slider' then SliderInfo.widget(node)
          when 'toggle' then { widgetType: 'checkbox', label: label }
          when 'choice' then { widgetType: 'select', label: label, options: node.inputs.fetch('options', node.spec.inputs[:options].default).map { |o| [o.to_s, o.to_s] } }
          when 'slider_2d' then { widgetType: 'text', valueType: 'string', label: "#{label} (across, up)" }
          else { widgetType: 'text', valueType: 'string', label: label }
          end
      w[:description] = node.note if node.note
      w
    end

    def validate(_args) = true

    def run(args)
      # Nothing of Ruby called this: somebody changes a control in Entity Info.
      return true if caller.empty? && later?(args[:model], args[:definition])

      Host.rebuild(args[:model], args[:definition], args[:parameters])
    rescue StandardError => e
      Cricket.log(e)
      [{ title: 'Cricket', description: e.message }]
    end

    def later?(m, d) = (!NativeSolids.busy? && SliderHistory.hold?(m, d)) || Held.wait?(m, d, Host.state(d).took)

    def on_button_clicked(args)
      d = args[:definition]
      id = args[:button_id].to_s
      UI.start_timer(0, false) { Editor.open(d) } if id == 'cricket_open'
      UI.start_timer(0, false) { CurveWindow.open(d, id.delete_prefix(CurveWindow::PREFIX)) } if id.start_with?(CurveWindow::PREFIX)
      UI.start_timer(0, false) { Host.press(d, id.delete_prefix(PRESS)) } if id.start_with?(PRESS)
      UI.start_timer(0, false) { SavedSettings.use(d, id.delete_prefix(STATE).to_i) } if id.start_with?(STATE)
      UI.start_timer(0, false) { PictureFile.choose(d, id.delete_prefix(PictureFile::PREFIX)) } if id.start_with?(PictureFile::PREFIX)
      UI.start_timer(0, false) { TableChooser.choose(d, id.delete_prefix(TableChooser::PREFIX)) } if id.start_with?(TableChooser::PREFIX)
      UI.start_timer(0, false) { CutFiles.save(d, id.delete_prefix(CutFiles::PREFIX)) } if id.start_with?(CutFiles::PREFIX)
      UI.start_timer(0, false) { LayoutSheets.ask(d, id.delete_prefix(LayoutSheets::PREFIX)) } if id.start_with?(LayoutSheets::PREFIX)
      UI.start_timer(0, false) { PackWindow.save_node(d, id.delete_prefix(PackWindow::PREFIX)) } if id.start_with?(PackWindow::PREFIX)
      UI.start_timer(0, false) { HandleTool.toggle(d) } if id == 'cricket_handles'
      UI.start_timer(0, false) { SavedSettings.ask(d) } if id == 'cricket_save'
      UI.start_timer(0, false) { SavedSettings.draft(d) } if id == 'cricket_draft'
      UI.start_timer(0, false) { Bake.ask(d) } if id == 'cricket_bake'
      nil
    end
  end
end
