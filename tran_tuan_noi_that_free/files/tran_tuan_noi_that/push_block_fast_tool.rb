# encoding: UTF-8
require 'sketchup.rb'

module TranTuanNoiThat
  module PushBlockFast
    class Tool
      GREEN = Sketchup::Color.new(40, 220, 90)
      def activate
        @ip = Sketchup::InputPoint.new
        @hover_face = nil
        @hover_path = nil
        @dragging = false
        @distance = 0.0
        @status = 'Rê chuột lên mặt cần đẩy/kéo · Click bắt đầu · rê chuột hoặc nhập khoảng cách · Click/Enter xác nhận · ESC hủy'
        Sketchup.status_text = @status
      end
      def deactivate(view)
        view.invalidate
      end
      def onCancel(_reason, view)
        @dragging = false
        @hover_face = nil
        @hover_path = nil
        view.invalidate
      end
      def onMouseMove(_flags, x, y, view)
        @ip.pick(view, x, y)
        if @dragging && @hover_face
          update_distance(view, x, y)
        else
          ph = view.pick_helper
          ph.do_pick(x, y)
          face = nil
          path = nil
          ph.count.times do |i|
            pth = ph.path_at(i)
            candidate = pth.reverse.find { |e| e.is_a?(Sketchup::Face) }
            if candidate
              face = candidate
              path = pth
              break
            end
          end
          @hover_face = face
          @hover_path = path
          @distance = 0.0
        end
        view.invalidate
      rescue StandardError => e
        puts "[TT ĐẨY KHỐI NHANH] #{e.class}: #{e.message}"
      end
      def onLButtonDown(_flags, x, y, view)
        if @dragging
          commit
        elsif @hover_face && @hover_path
          @dragging = true
          @start_mouse = [x, y]
          @distance = 0.0
          Sketchup.status_text = 'Rê chuột để đẩy/kéo · nhập khoảng cách rồi Enter · Click xác nhận'
        end
        view.invalidate
      end
      def onLButtonUp(_flags, _x, _y, view)
        view.invalidate
      end
      def onUserText(text, view)
        return unless @dragging && @hover_face
        value = text.to_l
        @distance = value.to_f
        commit
        view.invalidate
      rescue StandardError => e
        UI.messagebox("Khoảng cách không hợp lệ: #{e.message}")
      end
      def onKeyDown(key, _repeat, _flags, view)
        if key == 13 && @dragging
          commit
          view.invalidate
        elsif key == 27
          onCancel(0, view)
        end
      end
      def draw(view)
        return unless @hover_face && @hover_path
        tr = path_transform(@hover_path)
        pts = @hover_face.outer_loop.vertices.map { |v| v.position.transform(tr) }
        return if pts.length < 3
        view.drawing_color = GREEN
        view.line_width = 2
        view.draw(GL_LINE_LOOP, pts)
        if @dragging && @distance.abs > 0.001
          normal = world_normal(@hover_face, tr)
          shifted = pts.map { |p| p.offset(normal, @distance) }
          view.drawing_color = Sketchup::Color.new(40, 220, 90, 70)
          view.draw(GL_POLYGON, shifted)
          view.drawing_color = GREEN
          pts.each_with_index { |p, i| view.draw(GL_LINES, p, shifted[i]) }
          view.draw(GL_LINE_LOOP, shifted)
        end
        view.draw_text(pts.first, "ĐẨY/KÉO: #{format_length(@distance)}")
      rescue StandardError
      end
      def getExtents
        bb = Geom::BoundingBox.new
        bb.add(@hover_face.bounds) if @hover_face && @hover_face.valid?
        bb
      end
      private
      def path_transform(path)
        tr = Geom::Transformation.new
        path.each { |e| tr = tr * e.transformation if e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) }
        tr
      end
      def world_normal(face, tr)
        n = face.normal.transform(tr)
        n.length > 0 ? n.normalize : face.normal
      end
      def update_distance(view, x, y)
        tr = path_transform(@hover_path)
        normal = world_normal(@hover_face, tr)
        ray = view.pickray(x, y)
        plane = [@hover_face.vertices.first.position.transform(tr), normal]
        hit = Geom.intersect_line_plane(ray, plane)
        return unless hit
        origin = @hover_face.vertices.first.position.transform(tr)
        @distance = (hit - origin).dot(normal)
        Sketchup.status_text = "ĐẨY/KÉO: #{format_length(@distance)} · Click/Enter xác nhận"
      end
      def commit
        face = @hover_face
        path = @hover_path
        return unless face && face.valid?
        instances = path[0...-1].select { |e| e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) }
        tr = path_transform(path)
        normal_world = world_normal(face, tr)
        local_normal_world = face.normal.transform(tr)
        scale = local_normal_world.length
        local_distance = scale > 0.000001 ? @distance * scale : @distance
        model = Sketchup.active_model
        old_path = model.active_path
        model.start_operation('Đẩy Khối Nhanh', true)
        begin
          model.active_path = instances unless instances.empty?
          face.pushpull(local_distance)
          model.commit_operation
        rescue StandardError
          model.abort_operation
          raise
        ensure
          model.active_path = old_path
        end
        @dragging = false
        @hover_face = nil
        @hover_path = nil
        Sketchup.status_text = 'Đã đẩy/kéo mặt. Chọn mặt khác hoặc ESC.'
      rescue StandardError => e
        UI.messagebox("Không thể đẩy/kéo mặt: #{e.class}: #{e.message}")
      end
      def format_length(value)
        "#{value.to_l.to_s}"
      end
    end
    def self.activate
      Sketchup.active_model.select_tool(Tool.new)
    end
  end
end
