# encoding: UTF-8
# RẢI ĐỐI TƯỢNG THEO ĐƯỜNG DẪN – SketchUp 2022
# Hỗ trợ Line/Edge trực tiếp và cạnh trong Group/Component; không bắt buộc Group.
require 'sketchup.rb'

module TranTuanNoiThat
  module PathArray
    class Tool
      def initialize(source)
        @source = source
        # Chốt tỷ lệ gốc của đối tượng được chọn; mọi bản sao dùng đúng tỷ lệ này.
        source_transform = @source.transformation
        @source_scale = [source_transform.xaxis.length, source_transform.yaxis.length, source_transform.zaxis.length]
        @source_definition_bounds = @source.definition.bounds
        @ip = Sketchup::InputPoint.new
        @edges = []
        @transform = Geom::Transformation.new
        @count = 2
        @spacing = nil
        @height = 0.0
        @height_mode = false
        @mouse_y = nil
        @height_start_y = nil
        @height_base = 0.0
        @locked = false
        @show_snaps = false
        @path_selected = false
        @cached_points = nil
        @cached_length = nil
        @cached_cumulative = nil
      end

      def activate
        Sketchup.status_text = 'RẢI THEO ĐƯỜNG DẪN: click 1 lần lên đường dẫn để chọn toàn bộ · rê trái/phải chỉnh số lượng · ENTER tạo (không cần TAB) · nhập khoảng cách nếu muốn'
      end

      def onMouseMove(_flags, x, y, view)
        @last_mouse_x = x
        if !@path_selected
          # Chỉ nhận đường dẫn khi người dùng click, không tự khóa nhầm khi rê chuột.
        elsif @height_mode
          @mouse_y = y
          @height = @height_base + ((@height_start_y || y) - y) * 1.mm
          @ip.pick(view, x, y) if @show_snaps
        elsif !@locked
          delta = x - (@start_x || x)
          @count = [[2 + (delta / 35.0).round, 2].max, 500].min
          @ip.pick(view, x, y) if @show_snaps
        else
          @ip.pick(view, x, y) if @show_snaps
        end
        view.invalidate
      rescue StandardError => e
        puts "[TT PathArray move] #{e.class}: #{e.message}"
      end

      def onLButtonDown(_flags, x, y, view)
        unless @path_selected
          pick_path(x, y, view)
          if @edges.any?
            @path_selected = true
            @count = default_count_for_path
            @start_x = x
            Sketchup.status_text = "Đã nhận #{@edges.length} đoạn của đường dẫn · rê chuột chỉnh số lượng · ENTER tạo"
          end
        else
          commit
        end
        view.invalidate
      end

      def onKeyDown(key, _repeat, _flags, view)
        case key
        when 9
          @height_mode = !@height_mode
          if @height_mode
            @locked = true
            @height_start_y = @mouse_y || @start_y || 0
            @height_base = @height.to_f
            Sketchup.status_text = 'ĐÃ BẬT ĐƯỜNG BIÊN ĐỘ CAO · rê chuột lên/xuống để nâng/hạ theo trục Z · TAB thoát'
          else
            @locked = false
            @height_base = @height.to_f
            @start_x = @last_mouse_x || @start_x
            Sketchup.status_text = "Đã ẩn đường biên · giữ nguyên cao độ #{@height.to_l} · rê trái/phải chỉnh số lượng"
          end
        when 16
          @show_snaps = true
        when 13
          commit if @path_selected && @edges.any?
        when 27
          Sketchup.active_model.select_tool(nil)
        end
        view.invalidate
      end

      def onKeyUp(key, _repeat, _flags, view)
        @show_snaps = false if key == 16
        view.invalidate
      end

      def onUserText(text, view)
        value = text.to_s.strip.to_l
        raise 'Khoảng cách phải lớn hơn 0.' unless value > 0
        @spacing = value
        @count = [[(path_length / value).floor + 1, 2].max, 500].min
        Sketchup.status_text = "Khoảng cách #{@spacing.to_l} · #{@count} đối tượng dự kiến · ENTER tạo"
        view.invalidate
      rescue StandardError => e
        UI.messagebox("Khoảng cách rải không hợp lệ: #{e.message}")
      end

      def draw(view)
        return if @edges.empty?
        pts = ordered_world_points
        return if pts.length < 2
        view.drawing_color = Sketchup::Color.new(30, 130, 235)
        view.line_width = 2
        view.draw(GL_LINE_STRIP, pts)
        if @height_mode
          elevated = pts.map { |p| Geom::Point3d.new(p.x, p.y, p.z + @height.to_f) }
          view.drawing_color = Sketchup::Color.new(235, 145, 35)
          view.line_width = 2
          view.draw(GL_LINE_STRIP, elevated)
          boundary_lines = []
          stride = [[pts.length / 24, 1].max, 1].max
          pts.each_with_index do |p, i|
            next unless (i % stride).zero? || i == pts.length - 1
            boundary_lines << p
            boundary_lines << elevated[i]
          end
          view.drawing_color = Sketchup::Color.new(235, 145, 35)
          view.line_width = 1
          view.draw(GL_LINES, boundary_lines) unless boundary_lines.empty?
          view.draw_text(elevated.first, "ĐỘ CAO Z: #{@height.to_l} · TAB thoát")
        end
        count = effective_count
        # Preview hiển thị TẤT CẢ vị trí sẽ tạo, không lấy mẫu thưa.
        # Cùng một hàm placement_pairs được dùng lại khi commit để bảo đảm
        # vị trí và tiếp tuyến của Group cuối trùng khớp preview.
        placements = placement_pairs(placement_distances(count))
        markers = placements
        markers.each { |point, tangent| draw_preview_instance(view, point, tangent) }
        view.drawing_color = Sketchup::Color.new(40, 180, 95)
        view.draw_points(markers.map(&:first), 8, 2, Sketchup::Color.new(40, 180, 95))
        if @show_snaps && @ip.valid?
          @ip.draw(view)
          view.drawing_color = Sketchup::Color.new(255, 150, 20)
          view.draw_points([@ip.position], 11, 2, Sketchup::Color.new(255, 150, 20))
        end
        view.draw_text(pts.first, "ĐƯỜNG DẪN: #{@edges.length} đoạn · RẢI: #{count} đối tượng · ENTER tạo")
      rescue StandardError
      end

      def getExtents
        box = Geom::BoundingBox.new
        ordered_world_points.each { |p| box.add(p) } unless @edges.empty?
        box
      end

      private

      def pick_path(x, y, view)
        helper = view.pick_helper
        helper.do_pick(x, y)
        helper.count.times do |i|
          path = helper.path_at(i)
          edge = path.reverse.find { |e| e.is_a?(Sketchup::Edge) }
          next unless edge
          @transform = path_transform(path)
          begin
            @edges = collect_chain(edge)
          invalidate_path_cache
          ordered_world_points
          rescue ArgumentError => error
            @edges = []
            UI.messagebox("Không thể nhận diện đường dẫn: #{error.message}")
          end
          break
        end
      end

      def path_transform(path)
        t = Geom::Transformation.new
        path.each do |entity|
          t = t * entity.transformation if entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
        end
        t
      end

      # Thu thập toàn bộ thành phần đường nối với cạnh được chọn, sau đó
      # sắp xếp thành một chuỗi liên tục. Hỗ trợ đoạn thẳng, ArcCurve,
      # nhiều cung/đoạn nối tiếp và đường kín; không chỉ lấy các cạnh cùng Curve.
      def collect_chain(seed)
        path_id = seed.get_attribute('TT_PATH', 'path_id')
        connected = []

        # Ưu tiên lấy nguyên Curve của cạnh được nhấp. Không phụ thuộc
        # vertex.edges nên tránh chỉ thu được một phần khi Curve bị chia nhỏ.
        begin
          curve = seed.curve
          connected.concat(curve.edges.to_a) if curve && curve.valid?
        rescue StandardError
        end

        # Đường do TT tạo có path_id. Quét toàn bộ cạnh cùng ngữ cảnh
        # để gom đủ các đoạn kể cả khi SketchUp tách Curve thành nhiều phần.
        if path_id && seed.parent
          begin
            seed.parent.grep(Sketchup::Edge).each do |candidate|
              next unless candidate.valid?
              connected << candidate if candidate.get_attribute('TT_PATH', 'path_id') == path_id
            end
          rescue StandardError
          end
        end

        # Với cạnh thủ công hoặc thiếu metadata: mở rộng qua các đỉnh nối.
        if connected.empty? || !path_id
          queue = connected.empty? ? [seed] : connected.dup
          seen = {}
          queue.each { |edge| seen[edge] = true }
          until queue.empty?
            edge = queue.shift
            connected << edge
            [edge.start, edge.end].each do |vertex|
              vertex.edges.each do |candidate|
                next if seen[candidate]
                if path_id && candidate.get_attribute('TT_PATH', 'path_id') != path_id
                  next
                end
                seen[candidate] = true
                queue << candidate
              end
            end
          end
        end

        connected = connected.select { |edge| edge && edge.valid? }.uniq
        raise ArgumentError, 'Không tìm thấy các cạnh của đường dẫn. Hãy nhấp trực tiếp lên nét đường dẫn.' if connected.empty?

        adjacency = Hash.new { |hash, key| hash[key] = [] }
        connected.each do |edge|
          adjacency[edge.start] << edge
          adjacency[edge.end] << edge
        end

        branches = adjacency.select { |_vertex, edges| edges.length > 2 }
        unless branches.empty?
          raise ArgumentError, 'Đường dẫn có nhánh giao nhau. Hãy chọn một đường liên tục không phân nhánh.'
        end

        endpoints = adjacency.select { |_vertex, edges| edges.length == 1 }.keys
        closed = endpoints.empty?
        start_vertex = closed ? seed.start : endpoints.first

        ordered = []
        used = {}
        current = start_vertex
        loop do
          candidates = adjacency[current].reject { |edge| used[edge] }
          break if candidates.empty?
          edge = candidates.first
          used[edge] = true
          following = edge.start == current ? edge.end : edge.start
          ordered << [current.position, following.position]
          current = following
          break if closed && current == start_vertex
        end

        unless ordered.length == connected.length
          raise ArgumentError, "Chỉ sắp xếp được #{ordered.length}/#{connected.length} cạnh. Đường dẫn đang bị đứt đoạn hoặc gồm nhiều Curve rời."
        end
        ordered
      end

      # Xây dựng polyline lấy mẫu mịn từ chuỗi cạnh đã sắp xếp.
      # Đây là hình học tính toán/preview; tuyệt đối không sửa đường dẫn gốc.
      # Nội suy Catmull-Rom chỉ làm mềm vùng chuyển hướng, vẫn giữ nguyên
      # các đầu mút và hỗ trợ đường kín.
      def ordered_world_points
        return @cached_points if @cached_points
        return [] if @edges.empty?
        raw = []
        @edges.each do |segment|
          a = segment[0].transform(@transform)
          b = segment[1].transform(@transform)
          raw << a if raw.empty? || raw.last.distance(a) > 0.001.mm
          raw << b
        end
        if raw.length < 3
          @cached_points = raw
          return @cached_points
        end

        closed = raw.first.distance(raw.last) <= 0.001.mm
        control = closed ? raw[0...-1] : raw
        if control.length < 3
          @cached_points = raw
          return @cached_points
        end

        result = []
        count = control.length
        (0...(closed ? count : count - 1)).each do |i|
          p1 = control[i]
          p2 = control[(i + 1) % count]
          p0 = closed ? control[(i - 1) % count] : control[[i - 1, 0].max]
          p3 = closed ? control[(i + 2) % count] : control[[i + 2, count - 1].min]

          # Lấy mẫu dày hơn để tiếp tuyến và vị trí rải bám sát biên dạng.
          steps = [[(p1.distance(p2) / 2.mm).ceil, 24].max, 256].min
          (0...steps).each do |step|
            t = step.to_f / steps
            point = catmull_rom_point(p0, p1, p2, p3, t)
            result << point if result.empty? || result.last.distance(point) > 0.001.mm
          end
        end
        result << control.first if closed
        result << control.last unless closed || result.last.distance(control.first) <= 0.001.mm
        @cached_points = result
      end

      def catmull_rom_point(p0, p1, p2, p3, t)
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
        Geom::Point3d.new(coords[0], coords[1], coords[2])
      end

      def invalidate_path_cache
        @cached_points = nil
        @cached_length = nil
        @cached_cumulative = nil
      end

      def path_samples
        pts = ordered_world_points
        return [] if pts.length < 2
        unless @cached_cumulative
          cumulative = [0.0]
          pts.each_cons(2) { |a, b| cumulative << cumulative[-1] + a.distance(b) }
          @cached_cumulative = cumulative
          @cached_length = cumulative[-1]
        end
        pts.each_with_index.map { |point, index| [@cached_cumulative[index], point] }
      end

      def path_length
        path_samples if @cached_length.nil?
        @cached_length || 0.0
      end

      def closed_path?
        pts = ordered_world_points
        pts.length > 2 && pts.first.distance(pts.last) <= 0.001.mm
      end

      # Mặc định tự phân bố đủ đối tượng theo chiều dài đường dẫn,
      # dựa trên chiều dài đối tượng mẫu theo trục local X.
      def default_count_for_path
        bounds = @source.definition.bounds
        object_length = bounds.max.x - bounds.min.x
        object_length = [object_length, 1.mm].max
        [[(path_length / object_length).floor + 1, 2].max, 500].min
      end

      def effective_count
        return @count unless @spacing && @spacing > 0
        base = (path_length / @spacing).floor
        [[closed_path? ? base : base + 1, 2].max, 500].min
      end

      def placement_distances(count)
        length = path_length
        return [] if length <= 0
        if closed_path?
          # Đường kín chia đều theo chu vi, không đặt trùng tại điểm đầu/cuối.
          (0...count).map { |i| i * length / count.to_f }
        else
          gap = @spacing || (count > 1 ? length / (count - 1).to_f : length)
          (0...count).map { |i| [i * gap, length].min }
        end
      end

      # Bộ tính vị trí duy nhất cho cả preview và tạo Group thật.
      # Không làm tròn/tách mẫu ở bất kỳ giai đoạn nào.
      def placement_pairs(distances)
        distances.map { |distance| point_and_tangent(distance) }.compact
      end

      # Nội suy vị trí theo chiều dài tích lũy và lấy tiếp tuyến trung tâm
      # để hướng đối tượng ổn định hơn tại các đoạn cong.
      def point_and_tangent(distance)
        pts = ordered_world_points
        return nil if pts.length < 2
        total = path_length
        return nil if total <= 0.0
        d = [[distance.to_f, 0.0].max, total].min
        cumulative = 0.0
        index = nil
        fraction = 0.0
        pts.each_cons(2).with_index do |(a, b), i|
          segment_length = a.distance(b)
          if d <= cumulative + segment_length || i == pts.length - 2
            index = i
            fraction = segment_length > 0.0 ? (d - cumulative) / segment_length : 0.0
            break
          end
          cumulative += segment_length
        end
        a, b = pts[index], pts[index + 1]
        point = Geom::Point3d.new(
          a.x + (b.x - a.x) * fraction,
          a.y + (b.y - a.y) * fraction,
          a.z + (b.z - a.z) * fraction + @height.to_f
        )
        before = pts[[index - 1, 0].max]
        after = pts[[index + 2, pts.length - 1].min]
        tx, ty, tz = after.x - before.x, after.y - before.y, after.z - before.z
        magnitude = Math.sqrt(tx * tx + ty * ty + tz * tz)
        if magnitude < 0.0001
          tx, ty, tz = b.x - a.x, b.y - a.y, b.z - a.z
          magnitude = Math.sqrt(tx * tx + ty * ty + tz * tz)
        end
        return nil if magnitude < 0.000001
        [point, [tx / magnitude, ty / magnitude, tz / magnitude]]
      end

      # Dựng ma trận từ số thực để tránh lỗi chuyển đổi Vector3d.
      # Trục local X của đối tượng mẫu luôn bám theo tiếp tuyến đường dẫn.
      # Dùng Vector3d thực sự cho API SketchUp, không truyền Array vào phép vector.
      def placement_transform(point, tangent)
        tx, ty, tz = tangent
        xaxis = Geom::Vector3d.new(tx.to_f, ty.to_f, tz.to_f)
        raise 'Tiếp tuyến đường dẫn không hợp lệ.' if xaxis.length < 0.000001
        xaxis.normalize!

        up = Geom::Vector3d.new(0, 0, 1)
        up = Geom::Vector3d.new(0, 1, 0) if xaxis.dot(up).abs > 0.999
        yaxis = up.cross(xaxis)
        raise 'Không dựng được trục ngang cho đối tượng rải.' if yaxis.length < 0.000001
        yaxis.normalize!
        zaxis = xaxis.cross(yaxis)
        zaxis.normalize!

        # Không scale theo khoảng cách rải hay độ cong. Giữ nguyên kích thước
        # theo ba trục local của Group/Component mẫu đã chọn.
        sx, sy, sz = @source_scale
        scaled_x = Geom::Vector3d.new(xaxis.x * sx, xaxis.y * sx, xaxis.z * sx)
        scaled_y = Geom::Vector3d.new(yaxis.x * sy, yaxis.y * sy, yaxis.z * sy)
        scaled_z = Geom::Vector3d.new(zaxis.x * sz, zaxis.y * sz, zaxis.z * sz)

        # Điểm bám là tâm mặt đáy của hình học mẫu. Đặt tâm đáy
        # đúng lên điểm đường dẫn để đối tượng không bị treo lệch do
        # gốc Definition nằm ở góc hoặc nằm ngoài khối.
        bounds = @source_definition_bounds
        anchor = Geom::Point3d.new(
          (bounds.min.x + bounds.max.x) * 0.5,
          (bounds.min.y + bounds.max.y) * 0.5,
          bounds.min.z
        )
        axes_transform = Geom::Transformation.axes(point, scaled_x, scaled_y, scaled_z)
        axes_transform * Geom::Transformation.translation(
          Geom::Vector3d.new(-anchor.x, -anchor.y, -anchor.z)
        )
      end

      # Preview dùng trực tiếp hình học thật trong Definition của Group/Component
      # mẫu; không dựng khung BoundingBox thay cho hình dạng đối tượng.
      def draw_preview_instance(view, point, tangent)
        transform = placement_transform(point, tangent)
        draw_preview_definition(view, @source.definition, transform, 0)
      rescue StandardError => e
        puts "[TT PathArray preview] #{e.class}: #{e.message}"
      end

      def draw_preview_definition(view, definition, transform, depth)
        return if depth > 12
        entities = definition.respond_to?(:entities) ? definition.entities : nil
        return unless entities

        faces = entities.grep(Sketchup::Face)
        unless faces.empty?
          triangles = []
          faces.each do |face|
            mesh = face.mesh(0)
            mesh.polygons.each do |polygon|
              indexes = polygon.map(&:abs)
              next if indexes.length < 3
              origin = mesh.point_at(indexes[0]).transform(transform)
              (1...(indexes.length - 1)).each do |i|
                triangles << origin
                triangles << mesh.point_at(indexes[i]).transform(transform)
                triangles << mesh.point_at(indexes[i + 1]).transform(transform)
              end
            end
          end
          unless triangles.empty?
            view.drawing_color = Sketchup::Color.new(125, 205, 155, 95)
            view.draw(GL_TRIANGLES, triangles)
          end
        end

        edge_points = []
        entities.grep(Sketchup::Edge).each do |edge|
          next unless edge.valid?
          edge_points << edge.start.position.transform(transform)
          edge_points << edge.end.position.transform(transform)
        end
        unless edge_points.empty?
          view.drawing_color = Sketchup::Color.new(35, 145, 95)
          view.line_width = 2
          view.draw(GL_LINES, edge_points)
        end

        entities.each do |entity|
          next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
          child_transform = transform * entity.transformation
          draw_preview_definition(view, entity.definition, child_transform, depth + 1)
        end
      end

      def commit
        raise 'Chưa chọn đường dẫn. Hãy click một lần lên đường dẫn trước.' unless @path_selected && !@edges.empty?
        count = effective_count
        model = Sketchup.active_model
        model.start_operation('TT – Rải đối tượng theo đường dẫn', true)
        begin
          entities = model.active_entities
          placements = placement_pairs(placement_distances(count))
          # Tạo một Tag dùng chung để quản lý toàn bộ bộ rải.
          tag_name = 'TT_RAI_THEO_DUONG_DAN'
          tag = model.layers[tag_name] || model.layers.add(tag_name)

          # Mỗi đối tượng là một Group độc lập trực tiếp trong ngữ cảnh hiện hành.
          # Không tạo Group cha và không lồng các Group kết quả vào nhau.
          created = 0
          result_groups = []
          placements.each do |point, tangent|
            created += 1

            item_group = entities.add_group
            item_group.name = "Group #{created}"
            item_group.layer = tag
            item_group.set_attribute('TT_PATH_ARRAY', 'index', created)
            item_group.set_attribute('TT_PATH_ARRAY', 'instance_type', 'component_instance')
            item_group.set_attribute('TT_PATH_ARRAY', 'source_scale_x', @source_scale[0])
            item_group.set_attribute('TT_PATH_ARRAY', 'source_scale_y', @source_scale[1])
            item_group.set_attribute('TT_PATH_ARRAY', 'source_scale_z', @source_scale[2])
            item_group.set_attribute('TT_PATH_ARRAY', 'source_size_x', (@source_definition_bounds.max.x - @source_definition_bounds.min.x) * @source_scale[0])
            item_group.set_attribute('TT_PATH_ARRAY', 'source_size_y', (@source_definition_bounds.max.y - @source_definition_bounds.min.y) * @source_scale[1])
            item_group.set_attribute('TT_PATH_ARRAY', 'source_size_z', (@source_definition_bounds.max.z - @source_definition_bounds.min.z) * @source_scale[2])

            instance = item_group.entities.add_instance(
              @source.definition,
              placement_transform(point, tangent)
            )
            instance.layer = tag if instance && instance.valid?
            instance.name = "Instance #{created}" if instance && instance.valid?
            result_groups << item_group
          end

          raise 'Không tạo được đối tượng nào theo đường dẫn.' if created.zero?
                    model.commit_operation
          model.selection.clear
          result_groups.each { |group| model.selection.add(group) if group.valid? }
          Sketchup.status_text = "Đã rải #{created} đối tượng · mỗi đối tượng là một Group độc lập, không có Group cha"
          model.select_tool(nil)
        rescue StandardError
          model.abort_operation
          raise
        end
      rescue StandardError => e
        UI.messagebox("RẢI THEO ĐƯỜNG DẪN: #{e.class}: #{e.message}")
      end
    end

    def self.activate
      model = Sketchup.active_model
      source = model.selection.find { |e| e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) }
      unless source && source.valid?
        UI.messagebox('Hãy chọn một Group/Component làm đối tượng mẫu trước khi chạy RẢI THEO ĐƯỜNG DẪN.')
        return false
      end
      model.select_tool(Tool.new(source))
      true
    end
  end
end
