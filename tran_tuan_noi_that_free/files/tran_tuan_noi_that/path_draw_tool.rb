# encoding: UTF-8
# VẼ ĐƯỜNG DẪN – SketchUp 2022
require 'sketchup.rb'

module TranTuanNoiThat
  module PathDraw
    class Tool
      def activate
        @points = []
        @ip = Sketchup::InputPoint.new
        @soft = true
        Sketchup.status_text = 'VẼ ĐƯỜNG DẪN: click liên tiếp để thêm điểm · tự động làm mịn + Weld Edges · ENTER hoàn tất · ESC hủy'
      end

      def onMouseMove(_flags, x, y, view)
        @ip.pick(view, x, y)
        @cursor = @ip.position if @ip.valid?
        view.invalidate
      end

      def onLButtonDown(_flags, _x, _y, view)
        return unless @ip && @ip.valid?
        point = @ip.position
        @points << point unless @points.any? { |p| p.distance(point) < 0.1.mm }
        Sketchup.status_text = "VẼ ĐƯỜNG DẪN: #{@points.length} điểm · tự động làm mịn + Weld Edges · ENTER hoàn tất"
        view.invalidate
      end

      def onKeyDown(key, _repeat, _flags, view)
        case key
        when 13
          finish
        when 27
          Sketchup.active_model.select_tool(nil)
        end
      end

      def draw(view)
        @ip.draw(view) if @ip && @ip.valid?
        pts = preview_points
        return if pts.length < 2
        view.drawing_color = Sketchup::Color.new(30, 130, 235)
        view.line_width = 3
        view.draw(GL_LINE_STRIP, pts)
        view.drawing_color = Sketchup::Color.new(255, 150, 30)
        view.draw_points(@points, 9, 2, Sketchup::Color.new(255, 150, 30)) unless @points.empty?
      rescue StandardError
      end

      def getExtents
        box = Geom::BoundingBox.new
        (@points || []).each { |p| box.add(p) }
        box.add(@cursor) if @cursor
        box
      end

      private

      def preview_points
        pts = (@points || []).dup
        pts << @cursor if @cursor && (pts.empty? || pts.last.distance(@cursor) > 0.1.mm)
        return pts unless @soft && pts.length >= 3
        smooth_chain(pts, 8)
      end

      def smooth_chain(points, _steps = nil)
        clean = []
        points.each do |point|
          clean << point if clean.empty? || clean.last.distance(point) > 0.1.mm
        end
        return clean if clean.length < 3

        # Làm mượt hình dáng điều khiển trước khi nội suy:
        # Chaikin 2 vòng giảm góc gãy nhưng giữ nguyên hai đầu đường dẫn.
        2.times do
          refined = [clean.first]
          clean.each_cons(2) do |p1, p2|
            q = Geom::Point3d.new(
              0.75 * p1.x + 0.25 * p2.x,
              0.75 * p1.y + 0.25 * p2.y,
              0.75 * p1.z + 0.25 * p2.z
            )
            r = Geom::Point3d.new(
              0.25 * p1.x + 0.75 * p2.x,
              0.25 * p1.y + 0.75 * p2.y,
              0.25 * p1.z + 0.75 * p2.z
            )
            refined << q << r
          end
          refined << clean.last
          clean = refined
        end

        result = []
        (0...(clean.length - 1)).each do |i|
          p0 = clean[[i - 1, 0].max]
          p1 = clean[i]
          p2 = clean[i + 1]
          p3 = clean[[i + 2, clean.length - 1].min]
          # Mật độ cao: bước tối đa khoảng 0.5 mm, đủ mịn khi zoom gần.
          steps = [[(p1.distance(p2) / 0.5.mm).ceil, 48].max, 512].min
          steps.times do |j|
            t = j.to_f / steps
            t2 = t * t
            t3 = t2 * t
            coords = [:x, :y, :z].map do |axis|
              0.5 * (
                2.0 * p1.public_send(axis) +
                (-p0.public_send(axis) + p2.public_send(axis)) * t +
                (2.0 * p0.public_send(axis) - 5.0 * p1.public_send(axis) +
                 4.0 * p2.public_send(axis) - p3.public_send(axis)) * t2 +
                (-p0.public_send(axis) + 3.0 * p1.public_send(axis) -
                 3.0 * p2.public_send(axis) + p3.public_send(axis)) * t3
              )
            end
            sample = Geom::Point3d.new(coords[0], coords[1], coords[2])
            result << sample if result.empty? || result.last.distance(sample) > 0.02.mm
          end
        end
        result << clean.last if result.empty? || result.last.distance(clean.last) > 0.02.mm
        result
      end

      def finish
        raise 'Cần ít nhất 2 điểm để tạo đường dẫn.' if @points.length < 2
        model = Sketchup.active_model
        model.start_operation('TT – Vẽ đường dẫn', true)
        begin
          entities = model.active_entities
          # Luôn làm mịn tự động trước khi tạo Curve; đường 2 điểm vẫn là đoạn thẳng.
          points = @points.length >= 3 ? smooth_chain(@points) : @points
          raise 'Không đủ điểm sau khi làm mịn đường dẫn.' if points.length < 2
          path_id = "TT_PATH_#{Time.now.to_f}_#{points.length}"
          path_edges = entities.add_curve(points)
          raise 'Không tạo được các cạnh đường dẫn.' if path_edges.nil? || path_edges.empty?

          # add_curve tạo một Curve liên tục (tương đương Weld Edges).
          # Kiểm tra tất cả cạnh cùng thuộc Curve, sau đó bật Soft/Smooth.
          welded_curve = path_edges.first.curve
          unless welded_curve && path_edges.all? { |edge| edge.curve == welded_curve }
            raise 'Weld Edges không thành công: các cạnh chưa thuộc cùng một Curve.'
          end

          path_edges.each do |edge|
            edge.soft = true
            edge.smooth = true
            edge.set_attribute('TT_PATH', 'path_id', path_id)
            edge.set_attribute('TT_PATH', 'soft', true)
            edge.set_attribute('TT_PATH', 'welded', true)
            edge.set_attribute('TT_PATH', 'sample_count', path_edges.length)
            edge.set_attribute('TT_PATH', 'source_points', @points.map { |p| [p.x, p.y, p.z] })
          end
          model.commit_operation
          model.selection.clear
          # Không chọn xanh toàn bộ cạnh sau khi tạo; selection highlight làm
          # người dùng tưởng các cạnh Soft/Smooth vẫn còn góc gãy.
          Sketchup.status_text = "Đã làm mịn + Weld Edges · #{path_edges.length} đoạn mẫu (bước tối đa khoảng 0,5 mm)"
          model.select_tool(nil)
        rescue StandardError
          model.abort_operation
          raise
        end
      rescue StandardError => e
        UI.messagebox("VẼ ĐƯỜNG DẪN: #{e.class}: #{e.message}")
      end
    end

    def self.activate
      Sketchup.active_model.select_tool(Tool.new)
    end
  end
end
