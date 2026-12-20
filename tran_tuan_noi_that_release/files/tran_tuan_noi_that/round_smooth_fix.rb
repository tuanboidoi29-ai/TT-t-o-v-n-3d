# encoding: UTF-8
# TRẦN TUẤN - Bo Cong Khối V2.2.7
# FIX:
# - Giữ HIỆN đúng 2 đường biên đầu tiên và cuối cùng của mỗi cung bo.
# - Hai biên của cung MỚI được nhận bằng topology mặt thật, không phụ thuộc tọa độ.
# - Chỉ làm mịn/ẩn các đường chia nằm GIỮA cung.
# - Khi bo tiếp góc 2/3/4, các đường biên cung cũ đã đánh dấu vẫn được giữ hiện.
# - Nếu không xác định đủ 2 biên mới thì Abort để tránh tạo cung lỗi.

module TranTuanNoiThat
  module Round
    remove_const(:VERSION) if const_defined?(:VERSION, false)
    VERSION = '2.2.9'.freeze

    BOUNDARY_DICT = 'TRẦN TUẤN BO CONG'.freeze unless const_defined?(:BOUNDARY_DICT, false)
    BOUNDARY_KEY  = 'duong_bien_cung'.freeze unless const_defined?(:BOUNDARY_KEY, false)

    class Tool
      # Make Unique đúng đường dẫn được click, từ instance ngoài vào trong.
      def onLButtonDown(_flags, x, y, view)
        @last_view, @last_x, @last_y = view, x, y
        @ip.pick(view, x, y)
        @candidate = candidate_from_ip || nearby(view, x, y)
        return UI.beep unless @candidate && @candidate[:valid]
        apply_round(@candidate, view, x, y)
        @candidate = nil
        view.invalidate
      rescue StandardError => error
        puts "[TT Round click V#{Round::VERSION}] #{error.class}: #{error.message}"
        UI.messagebox("Không thể xác định đối tượng để bo:\n#{error.message}")
      end

      def picked_instance_entities(view, x, y)
        @ip.pick(view, x, y)
        instance_path = @ip.instance_path if @ip.valid?
        if instance_path
          begin
            list = instance_path.to_a
            return list if list && !list.empty?
          rescue StandardError
            # Fall through to PickHelper; InstancePath copies can be stale.
          end
        end

        ph = view.pick_helper
        ph.do_pick(x, y, Round::SNAP)
        paths = (0...ph.count).map { |i| ph.path_at(i) }.compact
        target = @ip.face || @ip.edge
        chosen = paths.find { |path| target && path.include?(target) }
        chosen ||= paths.max_by(&:length)
        raise 'Không lấy được đường dẫn Group/Component tại điểm chọn.' unless chosen && !chosen.empty?
        chosen
      end

      def make_unique_pick_path(view, x, y)
        # Re-pick after each Make Unique: never reuse stale nested instance refs.
        20.times do
          path = picked_instance_entities(view, x, y)
          instances = path.select do |entity|
            entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
          end
          shared = instances.find do |instance|
            definition = instance.definition
            definition && definition.instances.length > 1
          end
          break unless shared
          shared.make_unique
        end

        @ip.pick(view, x, y)
        candidate = candidate_from_ip || nearby(view, x, y)
        raise 'Không bắt lại được mặt/đỉnh sau Make Unique. Thao tác đã được hủy.' unless candidate && candidate[:valid]
        candidate
      end

      # Preview: hiện đúng 2 đường biên đầu/cuối của cung.
      def draw(view)
        return unless @candidate

        color = @candidate[:valid] ? Round::ORANGE : Round::RED
        view.drawing_color = color
        view.line_width = 4

        if @candidate[:arc] && @candidate[:back_arc]
          view.draw(GL_LINE_STRIP, @candidate[:arc])
          view.draw(GL_LINE_STRIP, @candidate[:back_arc])

          if @candidate[:arc].length >= 2 && @candidate[:back_arc].length >= 2
            boundary_lines = [
              @candidate[:arc].first, @candidate[:back_arc].first,
              @candidate[:arc].last,  @candidate[:back_arc].last
            ]
            view.line_width = 5
            view.draw(GL_LINES, boundary_lines)
          end
        end

        view.draw_points([@candidate[:vertex]], 10, 3, color) if @candidate[:vertex]
      rescue StandardError => error
        puts "[TT Round draw V#{Round::VERSION}] #{error.class}: #{error.message}"
      end

      private

      # Sau khi khối đã có cung, Face dưới con trỏ có thể là một mặt segment cong.
      # Chỉ nhận Face có thể xuyên qua khối theo một vector song song ổn định.
      # Chọn đúng mặt phẳng đầu khối: ưu tiên mặt có góc thật sự chứa được bán kính hiện tại.
      # Tránh bắt nhầm mặt bên khi con trỏ nằm sát đỉnh chung nhiều mặt.
      def pick_face(vertex, direct_face, tr)
        candidates = vertex.faces.select { |f| f.valid? && f.loops.length == 1 }
        return nil if candidates.empty?

        viable = candidates.select { |face| prism_depth(face, vertex) }
        return nil if viable.empty?

        fitting = viable.select { |face| corner_fits_radius?(face, vertex) }
        return nil if fitting.empty?

        if direct_face && direct_face.valid? && fitting.include?(direct_face)
          return direct_face
        end

        camera = Sketchup.active_model.active_view.camera.direction
        fitting.max_by do |face|
          n = face.normal.transform(tr)
          n.normalize! if n.length > 0.001
          [n.dot(camera).abs, face.outer_loop.edges.length]
        end
      rescue StandardError => error
        puts "[TT Round pick_face V#{Round::VERSION}] #{error.class}: #{error.message}"
        nil
      end

      # Tính góc trong tại đỉnh và kiểm tra khoảng lùi tiếp tuyến theo bán kính.
      def corner_fits_radius?(face, vertex)
        vertices = face.outer_loop.vertices
        index = vertices.index(vertex)
        return false unless index

        a = vertices[(index - 1) % vertices.length].position - vertex.position
        b = vertices[(index + 1) % vertices.length].position - vertex.position
        return false if a.length < 0.001 || b.length < 0.001

        a.normalize!
        b.normalize!
        dot = [[a.dot(b), -1.0].max, 1.0].min
        angle = Math.acos(dot)
        return false if angle <= 0.02 || angle >= Math::PI - 0.02

        tangent = @mode == :convex ? @radius / Math.tan(angle * 0.5) : @radius
        tangent.finite? && tangent > 0.0 &&
          tangent < [vertices[(index - 1) % vertices.length].position.distance(vertex.position),
                     vertices[(index + 1) % vertices.length].position.distance(vertex.position)].min - 0.01.mm
      rescue StandardError
        false
      end

      # Cho phép bo liên tiếp trên khối đã có nhiều segment cong.
      def prism_reason(entities, face)
        return 'Mặt có lỗ chưa được hỗ trợ.' unless face.loops.length == 1
        # Giữ nguyên các Group/Component con; chỉ tái dựng Face/Edge trong
        # Entities chứa mặt được chọn, không xóa các instance con.
        edges = entities.grep(Sketchup::Edge)
        return 'Khối đang có cạnh hở.' if edges.empty? || edges.any? { |e| !e.valid? || e.faces.length != 2 }
        nil
      end

      def apply_round(data, view = nil, x = nil, y = nil)
        model = Sketchup.active_model
        model.start_operation("TRẦN TUẤN - BO CONG V#{Round::VERSION}", true)

        begin
          # Make Unique và bo cùng một operation để Ctrl+Z chỉ hoàn tác một lần.
          data = make_unique_pick_path(view, x, y) if view && !x.nil? && !y.nil?
          entities = data[:entities]
          unless entities.grep(Sketchup::Face).length == data[:face_count] &&
                 entities.grep(Sketchup::Edge).length == data[:edge_count]
            raise 'Hình học đã đổi sau preview. Hãy rê chuột bắt lại góc.'
          end

          # Cung cũ: giữ lại metadata/điểm biên trước khi dựng lại topology.
          old_boundary_specs = capture_boundary_specs(entities)

          profile = data[:profile]
          back = profile.map { |p| p.offset(data[:depth]) }
          range = data[:arc_range]
          raise 'Không xác định được vùng cung bo.' unless range

          entities.erase_entities(entities.grep(Sketchup::Face) + entities.grep(Sketchup::Edge))

          front = entities.add_face(profile)
          raise 'Không tạo lại được mặt đầu.' unless front && front.valid?
          front.reverse! if front.normal.dot(data[:normal]) < 0
          front.material = data[:front_mat] if data[:front_mat]
          front.back_material = data[:front_back_mat] if data[:front_back_mat]

          rear = entities.add_face(back.reverse)
          raise 'Không tạo lại được mặt đối diện.' unless rear && rear.valid?
          rear.reverse! if rear.normal.dot(data[:normal]) > 0
          rear.material = data[:rear_mat] if data[:rear_mat]
          rear.back_material = data[:rear_back_mat] if data[:rear_back_mat]

          side_faces = Array.new(profile.length)
          curved_faces = []
          profile.length.times do |i|
            j = (i + 1) % profile.length
            side = entities.add_face(profile[i], profile[j], back[j], back[i])
            raise "Không tạo được mặt hông #{i + 1}." unless side && side.valid?
            side.material = data[:side_mat] if data[:side_mat]
            side.back_material = data[:side_back_mat] if data[:side_back_mat]
            side_faces[i] = side
            curved_faces << side if i >= range.begin && i < range.end
          end

          # Hai đường biên MỚI lấy trực tiếp theo topology:
          # mặt phẳng trước cung <-> segment cong đầu,
          # segment cong cuối <-> mặt phẳng sau cung.
          current_boundaries = topology_boundary_edges(side_faces, range)
          unless current_boundaries.length == 2
            raise 'Không xác định đủ 2 đường biên đầu/cuối của cung. Đã hủy thao tác để tránh mất biên.'
          end

          # Cung cũ vẫn khôi phục từ metadata V2.2.6.
          old_boundaries = resolve_boundary_edges(entities, old_boundary_specs)
          protected_edges = (old_boundaries + current_boundaries).compact.select(&:valid?).uniq

          # Đánh dấu/cứng hóa TRƯỚC bước smooth để không bị lọt vào bộ lọc làm mịn.
          protected_edges.each { |edge| harden_boundary_edge(edge) }

          # Chỉ ẩn seam nội bộ giữa các mặt segment cong.
          hide_curve_internal_seams(curved_faces)

          # Giữ mịn các cung cũ sau khi topology được dựng lại,
          # nhưng TUYỆT ĐỐI không làm mịn các đường biên đã bảo vệ.
          smooth_all_curved_seams(entities, protected_edges)

          # Ép lần cuối 2 biên đầu/cuối thành cạnh thật nhìn thấy.
          protected_edges.each { |edge| harden_boundary_edge(edge) }

          current_boundaries.each do |edge|
            unless edge.valid? && !edge.hidden? && !edge.soft? && !edge.smooth?
              raise 'Đường biên cung bị làm mềm ngoài dự kiến. Đã hủy thao tác.'
            end
          end

          open_count = entities.grep(Sketchup::Edge).count { |e| e.valid? && e.faces.length != 2 }
          raise "Khối sau bo chưa kín (#{open_count} cạnh hở)." if open_count > 0

          model.commit_operation
          status('đã bo xong · 2 biên đầu/cuối HIỆN · các đường giữa đã LÀM MỊN')
        rescue StandardError => error
          model.abort_operation
          UI.messagebox("Không thể bo cong V#{Round::VERSION}:\n#{error.message}")
        end
      end

      # Tìm đúng 2 cạnh phân ranh dựa vào quan hệ kề nhau của mặt.
      def topology_boundary_edges(side_faces, range)
        return [] unless range && side_faces && !side_faces.empty?
        first_index = range.begin
        last_index = range.end - 1
        return [] if first_index < 0 || last_index < first_index
        return [] unless side_faces[first_index] && side_faces[last_index]

        previous_index = (first_index - 1) % side_faces.length
        next_index = range.end % side_faces.length

        first_edge = common_valid_edge(side_faces[previous_index], side_faces[first_index])
        last_edge = common_valid_edge(side_faces[last_index], side_faces[next_index])
        [first_edge, last_edge].compact.uniq
      rescue StandardError => error
        puts "[TT Round topology V#{Round::VERSION}] #{error.class}: #{error.message}"
        []
      end

      def common_valid_edge(face_a, face_b)
        return nil unless face_a && face_b && face_a.valid? && face_b.valid?
        (face_a.edges & face_b.edges).find do |edge|
          edge.valid? && edge.faces.include?(face_a) && edge.faces.include?(face_b)
        end
      rescue StandardError
        nil
      end

      # Lưu lại vị trí các biên cung đã được đánh dấu trước khi dựng lại topology.
      def capture_boundary_specs(entities)
        entities.grep(Sketchup::Edge).each_with_object([]) do |edge, specs|
          next unless edge.valid?
          next unless edge.get_attribute(Round::BOUNDARY_DICT, Round::BOUNDARY_KEY, false)
          specs << [clone_point(edge.start.position), clone_point(edge.end.position)]
        end
      rescue StandardError
        []
      end

      def resolve_boundary_edges(entities, specs)
        edges = entities.grep(Sketchup::Edge).select(&:valid?)
        found = []

        specs.each do |a, b|
          edge = edges.find do |candidate|
            p1 = candidate.start.position
            p2 = candidate.end.position
            (round_close?(p1, a) && round_close?(p2, b)) ||
              (round_close?(p1, b) && round_close?(p2, a))
          end
          found << edge if edge && !found.include?(edge)
        end

        found
      rescue StandardError
        []
      end

      # Chỉ seam nằm giữa hai segment cong liền nhau mới được ẩn.
      def hide_curve_internal_seams(curved_faces)
        return if curved_faces.nil? || curved_faces.length < 2

        curved_faces.each_cons(2) do |face_a, face_b|
          next unless face_a && face_b && face_a.valid? && face_b.valid?
          edge = common_valid_edge(face_a, face_b)
          soften_edge(edge)
        end
      end

      # Làm mịn toàn khối để các cung cũ không hiện seam trở lại sau lần bo mới.
      # Cạnh có metadata boundary hoặc nằm trong protected_edges luôn bị bỏ qua.
      def smooth_all_curved_seams(entities, protected_edges = [])
        max_angle = 50.0 * Math::PI / 180.0

        entities.grep(Sketchup::Edge).each do |edge|
          next unless edge.valid? && edge.faces.length == 2
          next if protected_edges.include?(edge)
          next if edge.get_attribute(Round::BOUNDARY_DICT, Round::BOUNDARY_KEY, false)

          f1, f2 = edge.faces
          next unless f1.valid? && f2.valid?

          n1 = f1.normal.clone
          n2 = f2.normal.clone
          next if n1.length < 0.001 || n2.length < 0.001
          n1.normalize!
          n2.normalize!

          angle = n1.angle_between(n2)
          angle = [angle, Math::PI - angle].min
          next if angle > max_angle

          soften_edge(edge)
        end
      end

      def harden_boundary_edge(edge)
        return unless edge && edge.valid?
        edge.soft = false
        edge.smooth = false
        edge.hidden = false
        edge.set_attribute(Round::BOUNDARY_DICT, Round::BOUNDARY_KEY, true)
      rescue StandardError => error
        puts "[TT Round boundary] #{error.class}: #{error.message}"
      end

      def soften_edge(edge)
        return unless edge && edge.valid?
        edge.soft = true
        edge.smooth = true
        edge.hidden = true
      end

      def clone_point(point)
        Geom::Point3d.new(point.x, point.y, point.z)
      end

      def round_close?(a, b)
        a.distance(b) <= 0.01.mm
      rescue StandardError
        false
      end
    end
  end
end
