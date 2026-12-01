# encoding: UTF-8
# TRẦN TUẤN NỘI THẤT - BIÊN DẠNG SẢN XUẤT
module TranTuanNoiThat
  module ProductionProfile
    extend self

    PRESETS = {
      'Tròn' => :circle,
      'Bán nguyệt' => :half_round,
      'Bo 1/4' => :quarter_round,
      'Chữ nhật' => :rectangle,
      'Tam giác' => :triangle
    }.freeze

    def library
      raw = TranTuanNoiThat.setting('production_profile_library', '[]').to_s
      data = JSON.parse(raw) rescue []
      data.is_a?(Array) ? data : []
    end

    def activate
      labels = PRESETS.keys + library.map { |p| p['name'].to_s }.reject(&:empty?)
      actions = ['Tạo biên dạng trên cạnh', 'Lưu Face 2D đang chọn vào thư viện']
      chosen = UI.inputbox(
        ['Thao tác', 'Thư viện biên dạng 2D', 'Rộng (mm)', 'Cao (mm)', 'Số đoạn cung', 'Tên Instance', 'Tag/Layer', 'Tên cấu kiện'],
        [actions.first, labels.first, 20.0, 20.0, 24, 'ABF_NAM_AM', 'ABF_HA_NEN', 'MẪU MỚI'],
        [actions.join('|'), labels.join('|'), '', '', '', '', '', ''],
        'BIÊN DẠNG SẢN XUẤT · Thư viện và tạo hình'
      )
      return unless chosen
      action, profile_name, width, height, segments, instance, tag, object_name = chosen
      if action == actions.last
        save_selected_profile
        return
      end
      @profile = resolve_profile(profile_name, width.to_f.mm, height.to_f.mm, segments.to_i)
      raise 'Biên dạng không hợp lệ.' unless @profile && @profile.length >= 3
      @instance_name = instance.to_s.strip.empty? ? 'ABF_NAM_AM' : instance.to_s.strip
      @tag_name = tag.to_s.strip.empty? ? 'ABF_HA_NEN' : tag.to_s.strip
      @object_name = object_name.to_s.strip.empty? ? 'MẪU MỚI' : object_name.to_s.strip
      Sketchup.active_model.select_tool(Tool.new(@profile, @instance_name, @tag_name, @object_name))
    rescue StandardError => e
      UI.messagebox("BIÊN DẠNG SẢN XUẤT: #{e.message}")
    end

    def resolve_profile(name, w, h, segments)
      saved = library.find { |p| p['name'].to_s == name.to_s }
      return saved['points'].map { |p| [p[0].to_f.mm, p[1].to_f.mm] } if saved
      key = PRESETS[name]
      return nil unless key
      w = 20.mm unless w > 0
      h = 20.mm unless h > 0
      n = [[segments, 8].max, 96].min
      case key
      when :circle
        (0...n).map { |i| a = 2.0 * Math::PI * i / n; [Math.cos(a) * w / 2.0, Math.sin(a) * h / 2.0] }
      when :half_round
        (0..n).map { |i| a = Math::PI * i / n; [Math.cos(a) * w / 2.0, Math.sin(a) * h] } + [[-w / 2.0, 0], [w / 2.0, 0]]
      when :quarter_round
        (0..n).map { |i| a = Math::PI * 0.5 * i / n; [w * Math.cos(a), h * Math.sin(a)] } + [[0, 0]]
      when :rectangle
        [[0, 0], [w, 0], [w, h], [0, h]]
      when :triangle
        [[0, 0], [w, 0], [w / 2.0, h]]
      end
    end

    def save_selected_profile
      model = Sketchup.active_model
      face = model.selection.grep(Sketchup::Face).first
      unless face
        UI.messagebox('Hãy chọn một Face 2D làm biên dạng trước.')
        return
      end
      name = UI.inputbox(['Tên biên dạng mới'], ['MẪU MỚI'], 'Lưu biên dạng sản xuất')
      return unless name
      vertices = face.outer_loop.vertices.map { |v| v.position }
      origin = vertices.first
      normal = face.normal
      xaxis = (vertices[1] - origin).normalize
      yaxis = normal.cross(xaxis).normalize
      points = vertices.map do |p|
        d = p - origin
        [d.dot(xaxis).to_mm, d.dot(yaxis).to_mm]
      end
      item = { 'name' => (name[0].to_s.strip.empty? ? 'MẪU MỚI' : name[0].to_s.strip), 'points' => points }
      data = library.reject { |p| p['name'].to_s == item['name'] }
      data << item
      TranTuanNoiThat.save_setting('production_profile_library', JSON.generate(data))
      UI.messagebox("Đã lưu biên dạng: #{item['name']}")
    rescue StandardError => e
      UI.messagebox("Không lưu được biên dạng: #{e.message}")
    end

    class Tool
      def initialize(profile, instance_name, tag_name, object_name)
        @profile = profile
        @instance_name = instance_name
        @tag_name = tag_name
        @object_name = object_name
        @model = Sketchup.active_model
        @mouse = nil
        @edge = nil
        @world_tr = Geom::Transformation.new
        @offset = 0.0
        @manual_offset = false
        @typed = ''
        @preview = []
        @ip = Sketchup::InputPoint.new
      end

      def enableVCB?; true; end
      def activate
        Sketchup.status_text = 'BIÊN DẠNG SẢN XUẤT: Rê lên cạnh → kéo chuột để dịch tiết diện → nhập khoảng cách (mm) → Click đặt · ESC thoát.'
      end
      def deactivate(view); view.invalidate; end
      def resume(view); activate; view.invalidate; end

      def onCancel(reason, view)
        @model.select_tool(nil)
        view.invalidate
      end

      def onMouseMove(flags, x, y, view)
        @mouse = [x, y]
        @manual_offset = false
        pick_edge(view, x, y)
        update_preview(view, x, y)
        view.tooltip = @edge ? "Dịch biên dạng: #{@offset.to_mm.round(2)} mm · Click đặt · ESC thoát" : 'Rê chuột lên cạnh cần tạo biên dạng'
        view.invalidate
      rescue StandardError => e
        @preview = []
        view.tooltip = e.message
        view.invalidate
      end

      def pick_edge(view, x, y)
        ph = view.pick_helper
        ph.do_pick(x, y, 8)
        found = nil
        ph.count.times do |i|
          path = ph.path_at(i)
          next unless path
          edge = path.reverse.find { |e| e.is_a?(Sketchup::Edge) }
          next unless edge && edge.valid?
          found = [edge, ph.transformation_at(i), path]
          break
        end
        @edge, @world_tr, @path = found if found
        @edge = nil unless found
      end

      def edge_frame(view, x, y)
        a = @edge.start.position.transform(@world_tr)
        b = @edge.end.position.transform(@world_tr)
        tangent = (b - a).normalize
        face = @edge.faces.first
        normal = face ? face.normal.transform(@world_tr).normalize : view.camera.direction.reverse
        normal = normal - tangent * normal.dot(tangent)
        normal = view.camera.up - tangent * view.camera.up.dot(tangent) if normal.length < 1e-8
        normal.normalize!
        side = tangent.cross(normal).normalize
        mid = Geom::Point3d.linear_combination(0.5, a, 0.5, b)
        ip = Sketchup::InputPoint.new
        ip.pick(view, x, y)
        cursor = ip.valid? ? ip.position : mid
        delta = cursor - mid
        offset = delta.dot(side)
        [a, b, tangent, side, normal, offset]
      end

      def update_preview(view, x, y)
        @preview = []
        return unless @edge && @edge.valid?
        a, b, tangent, side, normal, cursor_offset = edge_frame(view, x, y)
        @offset = @manual_offset ? @offset : cursor_offset
        tr_inv = @world_tr.inverse
        local_points = @profile.map do |u, v|
          (a + side * @offset + side * u + normal * v).transform(tr_inv)
        end
        local_end = local_points.map { |p| (p.transform(@world_tr) + (b - a)).transform(tr_inv) }
        @preview = [local_points, local_end]
      end

      def draw(view)
        return if @preview.empty?
        a, b = @preview
        view.drawing_color = Sketchup::Color.new(255, 80, 170, 210)
        view.line_width = 2
        a.each_with_index { |p, i| view.draw(GL_LINES, [p, a[(i + 1) % a.length]]) }
        b.each_with_index { |p, i| view.draw(GL_LINES, [p, b[(i + 1) % b.length]]) }
        a.each_with_index { |p, i| view.draw(GL_LINES, [p, b[i]]) }
        if @edge && @edge.valid?
          view.drawing_color = Sketchup::Color.new(255, 210, 70, 30)
          view.draw(GL_LINES, [@edge.start.position.transform(@world_tr), @edge.end.position.transform(@world_tr)])
        end
      end

      def onLButtonDown(flags, x, y, view)
        return unless @edge && @edge.valid?
        update_preview(view, x, y)
        create_geometry
        @preview = []
        view.invalidate
        Sketchup.status_text = 'Đã đặt BIÊN DẠNG SẢN XUẤT. Tiếp tục chọn cạnh khác hoặc ESC.'
      rescue StandardError => e
        UI.messagebox("Không tạo được biên dạng: #{e.message}")
      end

      def onUserText(text, view)
        value = text.to_s.strip.downcase.sub(/\s*mm\z/, '').tr(',', '.')
        raise 'Khoảng cách phải là số hợp lệ.' unless value.match?(/\A-?\d+(?:\.\d+)?\z/)
        @offset = Float(value).mm
        @manual_offset = true
        @typed = ''
        update_preview(view, *@mouse) if @mouse
        view.invalidate
      rescue StandardError => e
        UI.beep
        Sketchup.status_text = e.message
      end

      def create_geometry
        model = Sketchup.active_model
        edge = @edge
        parent_entities = edge.parent
        raise 'Không xác định được Group/Component chứa cạnh.' unless parent_entities.is_a?(Sketchup::Entities)
        a, b, tangent, side, normal, offset = edge_frame_for_commit
        world_points = @profile.map { |u, v| a + side * (offset + u) + normal * v }
        world_end = world_points.map { |p| p + (b - a) }
        inv = @world_tr.inverse
        start_pts = world_points.map { |p| p.transform(inv) }
        end_pts = world_end.map { |p| p.transform(inv) }
        model.start_operation('BIÊN DẠNG SẢN XUẤT', true)
        group = parent_entities.add_group
        ents = group.entities
        start_face = ents.add_face(start_pts)
        raise 'Không tạo được mặt tiết diện đầu.' unless start_face
        end_face = ents.add_face(end_pts)
        start_face.reverse! if start_face.normal.dot(tangent) > 0
        end_face.reverse! if end_face.normal.dot(tangent) < 0
        start_pts.each_index do |i|
          j = (i + 1) % start_pts.length
          face = ents.add_face(start_pts[i], start_pts[j], end_pts[j], end_pts[i])
          face.reverse! if face && face.normal.dot(normal) < 0
        end
        group.name = @instance_name
        group.definition.name = @object_name if group.definition.respond_to?(:name=)
        group.set_attribute('TT_ProductionProfile', 'instance', @instance_name)
        group.set_attribute('TT_ProductionProfile', 'profile_name', @object_name)
        tag = model.layers[@tag_name] || model.layers.add(@tag_name)
        group.layer = tag
        group.set_attribute('TT_ProductionProfile', 'offset_mm', offset.to_mm)
        group.set_attribute('TT_ProductionProfile', 'profile_points_mm', JSON.generate(@profile.map { |p| [p[0].to_mm, p[1].to_mm] }))
        model.commit_operation
        group
      rescue StandardError
        model.abort_operation
        raise
      end

      def edge_frame_for_commit
        a = @edge.start.position.transform(@world_tr)
        b = @edge.end.position.transform(@world_tr)
        tangent = (b - a).normalize
        face = @edge.faces.first
        normal = face ? face.normal.transform(@world_tr).normalize : Geom::Vector3d.new(0, 0, 1)
        normal = normal - tangent * normal.dot(tangent)
        normal = Geom::Vector3d.new(0, 0, 1) if normal.length < 1e-8
        normal.normalize!
        side = tangent.cross(normal).normalize
        [a, b, tangent, side, normal, @offset]
      end
    end
  end
end
