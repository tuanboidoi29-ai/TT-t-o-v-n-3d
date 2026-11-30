# encoding: UTF-8
require 'sketchup.rb'
module TranTuanNoiThat
  module BoardCheckTool
    extend self
    def activate; Sketchup.active_model.select_tool(Tool.new); end
    class Tool
      EDGES=[[0,1],[1,2],[2,3],[3,0],[4,5],[5,6],[6,7],[7,4],[0,4],[1,5],[2,6],[3,7]].freeze
      def activate
        @instance=@transform=@dimensions=nil
        Sketchup.status_text='KIỂM TRA TẤM: Di chuột lên từng tấm để xem ngang × rộng × dày và instance · ESC để thoát.'
      end
      def onMouseMove(_flags,x,y,view)
        helper=view.pick_helper
        helper.do_pick(x,y)
        found=nil
        helper.count.times do |index|
          path=helper.path_at(index)
          next unless path && !path.empty?
          instance=path.reverse.find{|item|leaf_board?(item)}
          next unless instance
          found=path[0..path.rindex(instance)]
          break
        end
        if found
          @instance=found.last
          @transform=path_transform(found)
          @dimensions=instance_dimensions(@instance,@transform)
          Sketchup.status_text=status_text
        else
          @instance=@transform=@dimensions=nil
          Sketchup.status_text='KIỂM TRA TẤM: Di chuột lên một Group/Component dạng tấm.'
        end
        view.invalidate
      rescue StandardError=>error
        Sketchup.status_text="KIỂM TRA TẤM: #{error.message}"
      end
      def container?(entity);entity.is_a?(Sketchup::Group)||entity.is_a?(Sketchup::ComponentInstance);end
      def leaf_board?(entity)
        return false unless container?(entity)&&entity.valid?
        children=entity.definition.entities
        children.any?{|child|child.is_a?(Sketchup::Face)||child.is_a?(Sketchup::Edge)} &&
          !children.any?{|child|container?(child)&&child.valid?}
      end
      def path_transform(path)
        path.inject(Geom::Transformation.new){|tr,entity|entity.respond_to?(:transformation) ? tr*entity.transformation : tr}
      end
      def instance_dimensions(instance,transform)
        bounds=instance.definition.bounds
        [bounds.width*transform.xaxis.length,bounds.height*transform.yaxis.length,bounds.depth*transform.zaxis.length].map{|v|v.to_mm.abs.round(2)}.sort.reverse
      end
      def status_text
        a,b,c=@dimensions
        name=@instance.name.to_s
        name=@instance.definition.name.to_s if name.empty?&&@instance.respond_to?(:definition)
        name='(Chưa đặt tên)' if name.empty?
        "KIỂM TRA TẤM | Instance: #{name} | Ngang: #{a} mm | Rộng: #{b} mm | Dày: #{c} mm"
      end
      def draw(view)
        return unless @instance && @instance.valid? && @transform && @dimensions
        bounds = @instance.definition.bounds
        corners = (0..7).map { |i| bounds.corner(i).transform(@transform) }
        view.drawing_color = Sketchup::Color.new(255, 175, 85, 85)
        faces = [[0,1,2,3],[4,7,6,5],[0,4,5,1],[1,5,6,2],[2,6,7,3],[3,7,4,0]]
        faces.each { |ids| view.draw(GL_QUADS, ids.map { |i| corners[i] }) }
        view.drawing_color = Sketchup::Color.new(235, 135, 45)
        view.line_width = 2
        EDGES.each { |a,b| view.draw(GL_LINES, [corners[a], corners[b]]) }
        a,b,c = @dimensions
        name = @instance.name.to_s
        name = @instance.definition.name.to_s if name.empty? && @instance.respond_to?(:definition)
        name = '(Chưa đặt tên)' if name.empty?
        x = 16
        y = 20
        line = 20
        view.drawing_color = Sketchup::Color.new(20, 35, 55)
        view.draw_text(Geom::Point3d.new(x,y,0), "INSTANCE: #{name}", size: 13, bold: true)
        view.draw_text(Geom::Point3d.new(x,y+line,0), "NGANG: #{a} mm", size: 13)
        view.draw_text(Geom::Point3d.new(x,y+line*2,0), "RỘNG: #{b} mm", size: 13)
        view.draw_text(Geom::Point3d.new(x,y+line*3,0), "DÀY: #{c} mm", size: 13)
      rescue StandardError
        nil
      end

      def onKeyDown(key,_repeat,_flags,view)
        if key==VK_ESCAPE
          Sketchup.status_text='Đã thoát KIỂM TRA TẤM.'
          Sketchup.active_model.select_tool(nil)
        end
        view.invalidate
      end
      def onCancel(_reason,view)
        Sketchup.status_text='Đã thoát KIỂM TRA TẤM.'
        view.invalidate
      end
    end
  end
end
