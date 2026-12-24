# encoding: UTF-8
require 'sketchup.rb'
module TranTuanNoiThat
  module EdgeBandingTool
    DICT = 'TT_EDGE_BANDING'.freeze
    @board_thickness = 17.5
    @band_thickness = 1.0
    @color = 'Trắng'
    @rgb = [245,245,245]
    @remove = false
    class << self
      attr_accessor :board_thickness, :band_thickness, :color, :rgb, :remove
      def activate
        r = UI.inputbox(['Độ dày tấm (mm):','Màu nẹp:','Độ dày nẹp (mm):','Chế độ:'], [@board_thickness.to_s,@color,@band_thickness.to_s,@remove ? 'Bỏ dán cạnh' : 'Gán nẹp'], ['', 'Trắng|Đen|Xám|Nâu|Vàng|Đỏ|Xanh', '', 'Gán nẹp|Bỏ dán cạnh'], 'DÁN CẠNH')
        return unless r
        @board_thickness = r[0].to_f; @color = r[1]; @band_thickness = r[2].to_f; @remove = (r[3] == 'Bỏ dán cạnh')
        palette = {'Trắng'=>[245,245,245], 'Đen'=>[25,25,25], 'Xám'=>[130,130,130], 'Nâu'=>[130,82,48], 'Vàng'=>[230,190,40], 'Đỏ'=>[190,45,45], 'Xanh'=>[45,100,190]}
        @rgb = palette[@color] || palette['Trắng']
        Sketchup.active_model.select_tool(Tool.new)
      end
      def candidates(entities, out = [])
        entities.each do |e|
          if e.is_a?(Sketchup::Edge) && e.valid? && e.faces.length == 1
            bb = e.faces.first.bounds
            dims = [bb.width.to_mm.abs, bb.height.to_mm.abs, bb.depth.to_mm.abs].sort
            ok = (dims[0] <= 1.0 && (dims[1] - @board_thickness).abs <= 1.5) || (dims[1] <= 1.0 && (dims[0] - @board_thickness).abs <= 1.5)
            out << e if ok
          elsif e.is_a?(Sketchup::Group)
            candidates(e.entities, out)
          elsif e.is_a?(Sketchup::ComponentInstance)
            candidates(e.definition.entities, out)
          end
        end
        out
      end
      def report
        data = Hash.new { |h,k| h[k] = [0.0,0] }
        walk = lambda do |es|
          es.each do |e|
            if e.is_a?(Sketchup::Edge) && e.get_attribute(DICT,'enabled',false)
              k = e.get_attribute(DICT,'color','?'); data[k][0] += e.length.to_f; data[k][1] += 1
            elsif e.is_a?(Sketchup::Group); walk.call(e.entities)
            elsif e.is_a?(Sketchup::ComponentInstance); walk.call(e.definition.entities)
            end
          end
        end
        walk.call(Sketchup.active_model.entities)
        text = data.map { |k,v| k + ': ' + (v[0] / 1.m).round(3).to_s + ' m · ' + v[1].to_s + ' cạnh' }.join("\n")
        UI.messagebox(text.empty? ? 'Chưa có cạnh dán nẹp.' : 'THỐNG KÊ DÁN CẠNH\n' + text)
      end
    end
    class Tool
      def activate
        @ip = Sketchup::InputPoint.new; @edges = EdgeBandingTool.candidates(Sketchup.active_model.entities)
        Sketchup.status_text = 'DÁN CẠNH: rê chuột và click cạnh hở trên mặt cạnh đúng độ dày tấm · TAB thông số · ESC chọn lại · R thống kê'
      end
      def onMouseMove(_f,x,y,view)
        @ip.pick(view,x,y); @hover = @ip.edge; @hover = nil unless @hover && @edges.include?(@hover); view.invalidate
      end
      def onLButtonDown(_f,x,y,view)
        @ip.pick(view,x,y); edge = @ip.edge; return unless edge && @edges.include?(edge)
        model = Sketchup.active_model; model.start_operation('Dán cạnh',true)
        if EdgeBandingTool.remove
          edge.delete_attribute(EdgeBandingTool::DICT); edge.material = nil
        else
          name = 'TT_NEP_' + EdgeBandingTool.color
          material = model.materials[name] || model.materials.add(name)
          material.color = Sketchup::Color.new(*EdgeBandingTool.rgb); edge.material = material
          edge.set_attribute(EdgeBandingTool::DICT,'enabled',true); edge.set_attribute(EdgeBandingTool::DICT,'color',EdgeBandingTool.color)
          edge.set_attribute(EdgeBandingTool::DICT,'thickness_mm',EdgeBandingTool.band_thickness)
        end
        model.commit_operation; view.invalidate
      rescue StandardError => error
        model.abort_operation if model && model.operation?; UI.messagebox('DÁN CẠNH: ' + error.message)
      end
      def onKeyDown(key,_repeat,_flags,view)
        if key == 9; EdgeBandingTool.activate
        elsif key == 27; @hover = nil; @edges = EdgeBandingTool.candidates(Sketchup.active_model.entities)
        elsif key == 82; EdgeBandingTool.report
        end
        view.invalidate
      end
      def draw(view)
        return unless @hover && @hover.valid?
        view.drawing_color = Sketchup::Color.new(0,220,255); view.line_width = 5
        view.draw(GL_LINES,@hover.start.position,@hover.end.position)
      end
    end
  end
end
