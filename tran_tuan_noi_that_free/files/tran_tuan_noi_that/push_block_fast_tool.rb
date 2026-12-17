# encoding: UTF-8
# 1.9.560: PUSH chọn Face sao chép theo mặt phẳng/diện tích rồi xác minh đủ loop, tránh lọc nhầm Face.
require 'sketchup.rb'

module TranTuanNoiThat
  module PushBlockFast
    class Tool
      GREEN = Sketchup::Color.new(35, 220, 95)
      PREVIEW_DISTANCE = 100.mm

      def activate
        @ip = Sketchup::InputPoint.new
        @face = nil
        @path = nil
        @geometry_info = nil
        @armed = false
        @direction = 1.0
        @distance = PREVIEW_DISTANCE
        Sketchup.status_text = 'PUSH: rê vào mặt trong Group/Component · click chọn mặt · kéo chuột chọn hướng · nhập khoảng cách · Enter thực hiện'
      end

      def deactivate(view)
        view.invalidate
      end

      def onCancel(_reason, view)
        @face = @path = nil
        @geometry_info = nil
        @armed = false
        view.invalidate
        Sketchup.status_text = 'PUSH đã hủy'
      end

      def onMouseMove(_flags, x, y, view)
        if @armed && @face
          choose_direction(x, y, view)
        else
          pick_face(x, y, view)
        end
        view.invalidate
      rescue StandardError => e
        puts "[TT PUSH] #{e.class}: #{e.message}"
      end

      def onLButtonDown(_flags, x, y, view)
        if @armed
          commit
        elsif @face && @path
          @armed = true
          @ip.pick(view, x, y)
          @drag_origin = @ip.valid? ? @ip.position : @face.vertices.first.position.transform(path_transform(@path))
          @start_mouse = [x, y]
          @direction = 1.0
          @distance = 0.0
          Sketchup.status_text = 'PUSH: kéo chuột và bắt điểm (Endpoint/Midpoint/Intersection) để xác định hướng và khoảng cách · Enter thực hiện'
        end
        view.invalidate
      end

      def onUserText(text, view)
        return unless @armed && @face
        raw = text.to_s.strip
        typed = raw.to_l
        @direction = typed < 0 ? -1.0 : 1.0
        @distance = typed.abs
        commit
        view.invalidate
      rescue StandardError => e
        UI.messagebox("Khoảng cách PUSH không hợp lệ: #{e.message}")
      end

      def onKeyDown(key, _repeat, _flags, view)
        if key == 13 && @armed
          commit
          view.invalidate
        elsif key == 27
          onCancel(0, view)
        end
      end

      def draw(view)
        return unless @face && @path
        transform = path_transform(@path)
        world_points = @face.outer_loop.vertices.map { |v| v.position.transform(transform) }
        return if world_points.length < 3

        # Tô xanh toàn bộ mặt rê chuột tới, dùng mesh để giữ đúng lỗ và biên dạng mặt.
        view.drawing_color = Sketchup::Color.new(35, 220, 95, 105)
        draw_face_fill(view, @face, transform, Geom::Vector3d.new(0, 0, 0))

        view.drawing_color = GREEN
        view.line_width = 3
        view.draw(GL_LINE_LOOP, world_points)

        if @armed
          @ip.draw(view) if @ip && @ip.valid?
          normal = world_normal(@face, transform)
          offset = @distance * @direction
          shift = Geom::Vector3d.new(normal.x * offset, normal.y * offset, normal.z * offset)
          preview_points = world_points.map { |point| point.offset(normal, offset) }
          view.drawing_color = Sketchup::Color.new(35, 220, 95, 145)
          draw_face_fill(view, @face, transform, shift)
          view.drawing_color = GREEN
          world_points.each_with_index { |point, index| view.draw(GL_LINES, point, preview_points[index]) }
          view.draw(GL_LINE_LOOP, preview_points)

          # Đường kích thước kiểu CAD: đường đo xanh lá, hai đầu có mũi tên.
          dimension_start = world_points.first
          dimension_end = preview_points.first
          dimension_mid = Geom::Point3d.linear_combination(0.5, dimension_start, 0.5, dimension_end)
          view.drawing_color = GREEN
          view.line_width = 2
          view.draw(GL_LINES, dimension_start, dimension_end)

          # Tạo hai đầu mũi tên trong không gian màn hình để luôn dễ nhìn.
          screen_start = view.screen_coords(dimension_start)
          screen_end = view.screen_coords(dimension_end)
          sx = screen_end.x - screen_start.x
          sy = screen_end.y - screen_start.y
          screen_length = Math.sqrt(sx * sx + sy * sy)
          if screen_length > 1.0
            ux = sx / screen_length
            uy = sy / screen_length
            arrow_size = 9.0
            wing = 4.5
            arrow_points = []
            [[screen_start.x, screen_start.y, ux, uy],
             [screen_end.x, screen_end.y, -ux, -uy]].each do |ax, ay, dx, dy|
              bx = ax + dx * arrow_size
              by = ay + dy * arrow_size
              px = -dy * wing
              py = dx * wing
              arrow_points << Geom::Point3d.new(ax, ay, 0)
              arrow_points << Geom::Point3d.new(bx + px, by + py, 0)
              arrow_points << Geom::Point3d.new(ax, ay, 0)
              arrow_points << Geom::Point3d.new(bx - px, by - py, 0)
            end
            view.draw2d(GL_LINES, arrow_points)
          end

          # Chỉ hiển thị trị số khoảng cách tại trung điểm đường đo.
          label = format_length(offset.abs)
          mid_screen = view.screen_coords(dimension_mid)
          view.draw_text(Geom::Point3d.new(mid_screen.x + 10, mid_screen.y - 18, 0), label)
        else
          view.draw_text(world_points.first, 'PUSH · MẶT ĐANG ĐƯỢC CHỌN')
        end
      rescue StandardError
      end

      def getExtents
        bounds = Geom::BoundingBox.new
        bounds.add(@face.bounds) if @face && @face.valid?
        bounds
      end

      private

      def pick_face(x, y, view)
        helper = view.pick_helper
        helper.do_pick(x, y)
        @face = @path = nil
        helper.count.times do |index|
          candidate_path = helper.path_at(index)
          candidate_face = candidate_path.reverse.find { |entity| entity.is_a?(Sketchup::Face) }
          next unless candidate_face
          @face = candidate_face
          @path = candidate_path
          @geometry_info = analyze_profile(candidate_face)
          info = @geometry_info
          Sketchup.status_text = "PUSH: #{info[:label]} · #{info[:line_count]} cạnh thẳng · #{info[:arc_count]} cung · #{info[:inner_loops]} lỗ · click chọn"
          break
        end
      end

      # Phân loại biên dạng Face từ topology thật của SketchUp, không đoán chỉ bằng bounding box.
      # ArcCurve được nhận diện riêng; SketchUp lưu cung tròn dưới dạng chuỗi Edge thuộc Curve.
      def analyze_profile(face)
        loops = face.loops
        edges = loops.flat_map { |loop| loop.edges }
        arc_edges = edges.select do |edge|
          curve = edge.curve
          curve && curve.is_a?(Sketchup::ArcCurve)
        rescue StandardError
          false
        end
        line_count = edges.length - arc_edges.length
        outer_edges = face.outer_loop.edges
        outer_arcs = outer_edges.any? do |edge|
          edge.curve && edge.curve.is_a?(Sketchup::ArcCurve)
        rescue StandardError
          false
        end
        type =
          if outer_arcs
            :curved_profile
          elsif outer_edges.length == 4
            :four_sided_profile
          else
            :polygon_profile
          end
        label = {
          curved_profile: 'BIÊN DẠNG CÓ CUNG TRÒN',
          four_sided_profile: 'BIÊN DẠNG 4 CẠNH',
          polygon_profile: 'BIÊN DẠNG ĐA GIÁC'
        }[type]
        {
          type: type,
          label: label,
          line_count: line_count,
          arc_count: arc_edges.length,
          inner_loops: [loops.length - 1, 0].max
        }
      rescue StandardError
        { type: :unknown, label: 'BIÊN DẠNG CHƯA PHÂN LOẠI',
          line_count: face.edges.length, arc_count: 0,
          inner_loops: [face.loops.length - 1, 0].max }
      end

      def draw_face_fill(view, face, transform, offset_vector)
        mesh = face.mesh(0)
        triangles = []
        mesh.polygons.each do |polygon|
          indices = polygon.map(&:abs)
          next if indices.length < 3
          first = mesh.point_at(indices[0]).transform(transform).offset(offset_vector)
          (1...(indices.length - 1)).each do |index|
            second = mesh.point_at(indices[index]).transform(transform).offset(offset_vector)
            third = mesh.point_at(indices[index + 1]).transform(transform).offset(offset_vector)
            triangles.concat([first, second, third])
          end
        end
        view.draw(GL_TRIANGLES, triangles) unless triangles.empty?
      end

      def path_transform(path)
        transform = Geom::Transformation.new
        path.each do |entity|
          if entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
            transform = transform * entity.transformation
          end
        end
        transform
      end

      def world_normal(face, transform)
        normal = face.normal.transform(transform)
        normal.length > 0.000001 ? normal.normalize : face.normal
      end

      def choose_direction(x, y, view)
        transform = path_transform(@path)
        normal = world_normal(@face, transform)

        # InputPoint kích hoạt bắt điểm SketchUp: Endpoint, Midpoint,
        # Intersection, On Edge, On Face và các inference hiện hành.
        @ip.pick(view, x, y)
        if @ip.valid?
          snapped = @ip.position
          delta = snapped - @drag_origin
          signed_distance = delta.dot(normal)
          unless signed_distance.abs < 0.001.mm
            @direction = signed_distance < 0 ? -1.0 : 1.0
            @distance = signed_distance.abs
          end
        else
          # Khi con trỏ không bắt được hình học, vẫn cho phép kéo theo hướng pháp tuyến.
          p0 = view.screen_coords(@drag_origin)
          p1 = view.screen_coords(@drag_origin.offset(normal, 100.mm))
          vx = p1.x - p0.x
          vy = p1.y - p0.y
          dx = x - @start_mouse[0]
          dy = y - @start_mouse[1]
          dot = dx * vx + dy * vy
          @direction = dot < 0 ? -1.0 : 1.0 unless dot.abs < 0.5
          projected = (dot.abs / [Math.sqrt(vx * vx + vy * vy), 0.001].max) * 100.mm
          @distance = projected if projected > 0.001.mm
        end

        Sketchup.status_text = "PUSH: bắt điểm SketchUp · #{@direction < 0 ? 'KÉO VÀO' : 'ĐẨY RA'} · #{format_length(@distance)} · Enter thực hiện"
      end

      # Sao chép toàn bộ topology Face sang Group độc lập.
      # Giữ cung ArcCurve thật, các vòng lỗ và hệ tọa độ cục bộ của đối tượng nguồn.
      def commit
        source_face = @face
        path = @path
        return unless source_face && source_face.valid? && @armed

        transform = path_transform(path)
        profile = analyze_profile(source_face)
        signed_world_distance = @distance.abs * @direction
        raise 'Khoảng cách PUSH phải khác 0.' if signed_world_distance.abs < 0.001.mm

        # PushPull thực hiện trong hệ tọa độ cục bộ của Face.
        # Chia theo hệ số biến đổi pháp tuyến để giữ khoảng đẩy theo đơn vị mô hình.
        local_normal = source_face.normal
        transformed_normal = local_normal.transform(transform)
        normal_scale = transformed_normal.length
        raise 'Không xác định được tỷ lệ pháp tuyến của đối tượng nguồn.' if normal_scale < 0.000001
        signed_local_distance = signed_world_distance / normal_scale

        model = Sketchup.active_model
        model.start_operation('TT PUSH - Bảo toàn hình học và đẩy/kéo', true)
        begin
          group = model.entities.add_group
          group.name = 'TT_PUSH_COPY'
          copied_face = copy_face_topology(source_face, group.entities)
          raise 'Không thể sao chép đầy đủ biên dạng Face.' unless copied_face && copied_face.valid?

          # Đặt Group theo đúng chuỗi biến đổi của Group/Component nguồn.
          # Hình học bên trong vẫn ở tọa độ cục bộ, nên ArcCurve không bị bẻ thành polyline.
          group.transformation = transform
          copied_face.material = source_face.material if source_face.material
          copied_face.back_material = source_face.back_material if source_face.back_material

          group.set_attribute('TT_PUSH', 'source_operation', 'TOPOLOGY_COPY_PUSH_PULL')
          group.set_attribute('TT_PUSH', 'source_face_pid', source_face.persistent_id)
          group.set_attribute('TT_PUSH', 'distance_mm', signed_world_distance.to_mm)
          group.set_attribute('TT_PUSH', 'source_path_depth', path.length)
          group.set_attribute('TT_PUSH', 'profile_type', profile[:type].to_s)
          group.set_attribute('TT_PUSH', 'profile_line_count', profile[:line_count])
          group.set_attribute('TT_PUSH', 'profile_arc_count', profile[:arc_count])
          group.set_attribute('TT_PUSH', 'profile_inner_loops', profile[:inner_loops])
          group.set_attribute('TT_PUSH', 'geometry_preserved', true)

          copied_face.pushpull(signed_local_distance)
          group.set_attribute('TT_PUSH', 'completed', true)
          model.selection.clear
          model.selection.add(group)
          model.commit_operation
        rescue StandardError
          model.abort_operation
          raise
        end

        @face = @path = nil
        @geometry_info = nil
        @armed = false
        @distance = 0.0
        Sketchup.status_text = 'PUSH hoàn tất · Đã giữ biên dạng và cung tròn · Group bản sao độc lập · Face nguồn giữ nguyên · ESC thoát'
      rescue StandardError => e
        UI.messagebox("PUSH không thành công: #{e.class}: #{e.message}")
      end

      # Tái tạo các loop bằng Edge và ArcCurve thật.
      # SketchUp tự tạo Face có lỗ khi các loop kín đồng phẳng được dựng đúng topology.
      def copy_face_topology(source_face, entities)
        source_loops = source_face.loops
        raise 'Face nguồn không có đường bao hợp lệ.' if source_loops.empty?

        copied_outer = nil
        source_loops.each_with_index do |source_loop, loop_index|
          loop_edges = []
          processed_arcs = {}

          source_loop.edges.each do |edge|
            curve = edge.curve
            if curve && curve.is_a?(Sketchup::ArcCurve)
              key = curve.object_id
              next if processed_arcs[key]

              # Chỉ chép nguyên cung khi toàn bộ ArcCurve thuộc cùng loop.
              unless (curve.edges - source_loop.edges).empty?
                raise 'ArcCurve bị chia sẻ/cắt bởi topology khác; không thể chép nguyên cung an toàn.'
              end

              created = entities.add_arc(
                curve.center,
                curve.xaxis.normalize,
                curve.normal,
                curve.radius,
                curve.start_angle,
                curve.end_angle,
                curve.count_edges
              )
              loop_edges.concat(created)
              processed_arcs[key] = true
            else
              created = entities.add_line(edge.start.position, edge.end.position)
              loop_edges << created if created && created.valid?
            end
          end

          loop_edges.select! { |item| item && item.valid? }
          raise "Vòng biên #{loop_index + 1}: chỉ tạo được #{loop_edges.length}/#{source_loop.edges.length} cạnh." if loop_edges.empty?

          # Gọi add_face trực tiếp với Edge array. Việc chỉ chờ SketchUp tự
          # sinh Face khi thêm cạnh không ổn định với ArcCurve/loop phức tạp.
          loop_face = entities.add_face(loop_edges)
          unless loop_face && loop_face.valid?
            detail = $! ? $!.message : 'SketchUp không tạo được Face từ Edge array.'
            raise "Không khép được vòng biên #{loop_index + 1}: #{detail}"
          end

          if loop_index.zero?
            copied_outer = loop_face
          else
            # Tạo vòng kín bên trong rồi xóa mặt của nó để giữ lỗ trên Face ngoài.
            loop_face.erase! if loop_face.valid?
          end
        end

        raise 'Không tạo được Face ngoài.' unless copied_outer && copied_outer.valid?

        expected_loops = source_loops.length
        actual_loops = copied_outer.loops.length
        unless actual_loops == expected_loops
          raise "Số vòng biên không khớp: nguồn #{expected_loops}, bản sao #{actual_loops}."
        end

        area_error = (copied_outer.area - source_face.area).abs
        area_tolerance = [source_face.area.abs * 0.0001, 0.000001].max
        if area_error > area_tolerance
          raise "Diện tích Face sao chép không khớp (nguồn: #{source_face.area}, bản sao: #{copied_outer.area})."
        end

        copied_outer
      end

      def format_length(value)
        value.to_l.to_s
      end
    end

    def self.activate
      Sketchup.active_model.select_tool(Tool.new)
    end
  end
end
