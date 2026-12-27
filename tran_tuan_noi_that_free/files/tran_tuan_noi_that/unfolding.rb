# encoding: UTF-8
# TT UNFOLDING - Giai đoạn 1: cấu hình, quét hình học và báo cáo phân loại.
# Không tự ý tạo đường dao hoặc sửa hình học nguồn.
module TranTuanNoiThat
  module Unfolding
    extend self

    DEFAULTS = {
      'thickness' => 17.0,
      'method' => 'auto',
      'laminate_side' => 'bottom',
      'remaining_skin' => 1.5,
      'kerf_tool_dia' => 6.0,
      'edge_protection_offset' => 6.0,
      'kerf_depth' => 16.0,
      'v_bit_angle' => 90.0,
      'hinge_thickness' => 0.8,
      'angle_tolerance' => 2.0,
      'abf_layer_name' => 'ABF_BOCONG',
      'kerf_structure' => 'subgroup',
      'clean_name_no_abf' => true,
      'name_suffix' => '_BoCong',
      'kerf_tag_name' => 'ABF_RANH_XE_KERF',
      'lock_grain' => true,
      'default_edges' => ['top', 'bottom']
    }.freeze

    def setting(key)
      TranTuanNoiThat.setting("unfolding_#{key}", DEFAULTS[key.to_s])
    end

    def settings
      DEFAULTS.each_with_object({}) { |(key, value), out| out[key] = setting(key) }
    end

    # Compatibility for any old toolbar/menu callback: never open HtmlDialog.
    def show
      activate_immediate
    end

    # Lệnh một chạm: không mở cửa sổ cấu hình; dùng thông số mặc định/đã lưu,
    # kích hoạt nhận diện trực tiếp trên vùng mô hình.
    # Lấy các Face trực tiếp trong đối tượng đã chọn; tránh quét thống kê
    # rồi dừng mà không tạo phôi như luồng cũ.
    def selected_faces(entity)
      case entity
      when Sketchup::Face
        [entity]
      when Sketchup::Group
        entity.entities.grep(Sketchup::Face)
      when Sketchup::ComponentInstance
        entity.definition.entities.grep(Sketchup::Face)
      else
        []
      end
    end

    def activate_immediate
      model = Sketchup.active_model
      selection = model.selection.to_a.select { |entity| entity && entity.valid? }
      target = selection.find { |entity| entity.is_a?(Sketchup::Face) || entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance) }
      if target
        remember_scan_target(target)
        begin
          candidates = selected_faces(target)
          raise 'Đối tượng chọn không có Face trực tiếp. Hãy rà chuột lên mặt tấm trong mô hình.' if candidates.empty?
          seed = candidates.max_by(&:area)
          chain = tangent_chain(seed)
          raise 'Không nhận diện được dải mặt để trải.' if chain.empty?
          result = unfold_faces(
            chain,
            thickness_mm: setting('thickness').to_f,
            k_factor: 0.45,
            skin_leave_mm: setting('remaining_skin').to_f,
            kerf_step_mm: 4.0,
            mode: 'auto',
            source_entity: target,
            material: (target.material if target.respond_to?(:material)),
            base_name: (target.respond_to?(:name) ? (target.name.to_s.empty? && target.is_a?(Sketchup::ComponentInstance) ? target.definition.name : target.name) : nil)
          )
          model.selection.clear
          model.selection.add(result) if result && result.valid?
          return result
        rescue StandardError => error
          Sketchup.status_text = "TRẢI TẤM: #{error.class}: #{error.message}"
          return false
        end
      end
      model.select_tool(HoverTool.new)
      Sketchup.status_text = 'TRẢI TẤM NGAY: Di chuyển chuột lên tấm; vùng nhận diện tự sáng xanh. Click trái để quét · ESC để thoát.'
      true
    rescue StandardError => error
      Sketchup.status_text = "TRẢI TẤM: #{error.class}: #{error.message}"
      false
    end

    def activate_hover
      model = Sketchup.active_model
      model.select_tool(HoverTool.new)
      true
    rescue StandardError => error
      UI.messagebox("Không kích hoạt được rà chuột TT UNFOLDING: #{error.message}")
      false
    end

    def save_settings(data)
      thickness = Float(data['thickness'])
      skin = Float(data['remaining_skin'])
      dia = Float(data['kerf_tool_dia'])
      edge_offset = Float(data['edge_protection_offset'])
      hinge = Float(data['hinge_thickness'])
      angle = Float(data['v_bit_angle'])
      raise 'Độ dày ván phải lớn hơn 0.' unless thickness > 0
      raise 'Thịt chừa phải lớn hơn 0 và nhỏ hơn độ dày ván.' unless skin > 0 && skin < thickness
      raise 'Đường kính dao Kerf phải lớn hơn 0.' unless dia > 0
      raise 'Khoảng lùi rãnh bảo vệ mép phải lớn hơn 0.' unless edge_offset > 0
      raise 'Độ sâu Kerf không được vượt quá độ dày trừ thịt chừa.' if thickness - skin <= 0
      raise 'Độ dày bản lề phải lớn hơn 0 và nhỏ hơn độ dày ván.' unless hinge > 0 && hinge < thickness
      raise 'Góc dao V chỉ nhận 45, 60 hoặc 90 độ.' unless [45.0, 60.0, 90.0].include?(angle)
      raise 'Mặt phủ không hợp lệ.' unless %w[top bottom].include?(data['laminate_side'].to_s)
      raise 'Phương pháp không hợp lệ.' unless %w[auto kerf vgroove surface].include?(data['method'].to_s)

      values = {
        'thickness' => thickness,
        'method' => data['method'].to_s,
        'laminate_side' => data['laminate_side'].to_s,
        'remaining_skin' => skin,
        'kerf_tool_dia' => dia,
        'edge_protection_offset' => edge_offset,
        'kerf_depth' => thickness - skin,
        'v_bit_angle' => angle,
        'hinge_thickness' => hinge,
        'angle_tolerance' => 2.0
      }
      values.each { |key, value| TranTuanNoiThat.save_setting("unfolding_#{key}", value) }
      notify("Đã lưu cấu hình TT UNFOLDING. Chiều sâu Kerf giới hạn: #{format('%.2f', thickness - skin)} mm.", 'ok')
      true
    end

    def notify(message, kind = 'info')
      return unless @dialog
      @dialog.execute_script("window.setNotice(#{message.to_s.to_json}, #{kind.to_s.to_json})")
    rescue StandardError
      puts "[TT UNFOLDING] #{message}"
    end

    def push_settings
      @dialog.execute_script("window.setSettings(#{JSON.generate(settings)})") if @dialog
    end

    # Tính phân bố rãnh theo bán kính đường trung hòa do người dùng cung cấp.
    # Auto dùng giới hạn góc đổi hướng/rãnh; không tự suy đoán bán kính từ mesh.
    def calculate_kerf(data)
      thickness = Float(setting('thickness'))
      skin = Float(setting('remaining_skin'))
      tool_dia = Float(setting('kerf_tool_dia'))
      inner_radius = Float(data['inner_radius'] || data['neutral_radius'])
      k_factor = Float(data['k_factor'] || 0.45)
      sweep = Float(data['sweep_angle'])
      mode = data['pitch_mode'].to_s
      max_step = Float(data['max_angle_step'])
      fixed_pitch = Float(data['fixed_pitch'])

      raise 'Bán kính trong phải lớn hơn 0.' unless inner_radius > 0
      raise 'Hệ số K phải nằm trong khoảng 0.30–0.50.' unless k_factor >= 0.30 && k_factor <= 0.50
      raise 'Góc uốn phải lớn hơn 0 và không vượt quá 360°.' unless sweep > 0 && sweep <= 360
      raise 'Góc đổi hướng mỗi rãnh phải từ 0.1° đến 30°.' unless max_step >= 0.1 && max_step <= 30
      raise 'Bước rãnh cố định phải lớn hơn 0.' unless fixed_pitch > 0
      raise 'Chế độ bước rãnh không hợp lệ.' unless %w[auto fixed].include?(mode)
      raise 'Dao Kerf lớn hơn hoặc bằng chiều dày ván.' unless tool_dia < thickness
      raise 'Chiều sâu Kerf không hợp lệ với thịt chừa.' unless skin > 0 && skin < thickness

      # Trục trung hòa theo SRS v3.0: Rn = Rtrong + K*T.
      radius = inner_radius + (k_factor * thickness)
      radians = sweep * Math::PI / 180.0
      arc_length = radius * radians
      angular_pitch = radius * max_step * Math::PI / 180.0
      max_pitch = mode == 'auto' ? [[angular_pitch, 2.5].max, 8.0].min : fixed_pitch
      # Trừ epsilon để tránh ceil nhảy thêm một đoạn do sai số số thực ở các tỷ lệ nguyên.
      intervals = [(arc_length / max_pitch - 1.0e-9).ceil, 1].max
      groove_count = [intervals - 1, 0].max
      actual_pitch = arc_length / intervals
      warnings = []
      warnings << 'Bước rãnh nhỏ hơn đường kính dao; các rãnh có thể chồng lấn.' if actual_pitch < tool_dia
      warnings << 'Bán kính đường trung hòa được tính từ R trong + K × T theo SRS v3.0.'
      warnings << 'Bước AUTO được giới hạn 2.5–8.0 mm; đây là phân bố sơ bộ, chưa sinh đường chạy dao.' 
      warnings << 'Cần xác nhận bán kính, góc uốn và thử mẫu vật liệu trước khi gia công thật.'
      {
        mode: mode,
        inner_radius_mm: inner_radius.round(3),
        k_factor: k_factor.round(3),
        neutral_radius_mm: radius.round(3),
        sweep_angle_deg: sweep.round(3),
        arc_length_mm: arc_length.round(3),
        groove_count: groove_count,
        pitch_mm: actual_pitch.round(3),
        requested_max_pitch_mm: max_pitch.round(3),
        groove_width_mm: tool_dia.round(3),
        kerf_depth_mm: (thickness - skin).round(3),
        remaining_skin_mm: skin.round(3),
        protected_side: setting('laminate_side').to_s.upcase,
        machining_side: setting('laminate_side').to_s == 'bottom' ? 'TOP' : 'BOTTOM',
        warnings: warnings
      }
    end

    def calculate_vgroove(data)
      thickness = Float(setting('thickness'))
      hinge = Float(setting('hinge_thickness'))
      bit_angle = Float(setting('v_bit_angle'))
      fold_angle = Float(data['fold_angle'])
      raise 'Độ dày bản lề phải nhỏ hơn độ dày ván.' unless hinge > 0 && hinge < thickness
      raise 'Góc dao V chỉ nhận 45, 60 hoặc 90 độ.' unless [45.0, 60.0, 90.0].include?(bit_angle)
      raise 'Góc gập phải lớn hơn 0 và nhỏ hơn 180 độ.' unless fold_angle > 0 && fold_angle < 180
      depth = thickness - hinge
      opening = 2.0 * depth * Math.tan(bit_angle * Math::PI / 360.0)
      {
        thickness_mm: thickness.round(3),
        hinge_mm: hinge.round(3),
        groove_depth_mm: depth.round(3),
        bit_angle_deg: bit_angle,
        fold_angle_deg: fold_angle.round(3),
        theoretical_opening_mm: opening.round(3),
        protected_side: setting('laminate_side').to_s.upcase,
        machining_side: setting('laminate_side').to_s == 'bottom' ? 'TOP' : 'BOTTOM',
        warning: 'Kết quả là hình học lý thuyết của mũi V; cần bù bán kính mũi dao, kiểm tra hướng mặt phủ và xác nhận mẫu trước khi chạy CNC.'
      }
    end

    def create_kerf_preview(data)
      result = calculate_kerf(data)
      width = Float(data['panel_width'])
      length = result[:arc_length_mm]
      raise 'Chiều rộng tấm phải lớn hơn đường kính dao.' unless width > Float(setting('kerf_tool_dia'))
      model = Sketchup.active_model
      model.start_operation('TT UNFOLDING - Preview Kerf 2D', true)
      group = model.entities.add_group
      group.name = 'TT_UNFOLD_KERF_PREVIEW'
      z = (model.bounds.max.z.to_mm + 50.0).mm
      p1 = Geom::Point3d.new(0.mm, 0.mm, z)
      p2 = Geom::Point3d.new(length.mm, 0.mm, z)
      p3 = Geom::Point3d.new(length.mm, width.mm, z)
      p4 = Geom::Point3d.new(0.mm, width.mm, z)
      entities = group.entities
      entities.add_line(p1, p2)
      entities.add_line(p2, p3)
      entities.add_line(p3, p4)
      entities.add_line(p4, p1)
      1.upto(result[:groove_count]) do |index|
        x = (result[:pitch_mm] * index).mm
        entities.add_line(Geom::Point3d.new(x, 0.mm, z), Geom::Point3d.new(x, width.mm, z))
      end
      group.set_attribute('TT_UNFOLDING', 'type', 'KERF_PREVIEW')
      group.set_attribute('TT_UNFOLDING', 'length_mm', length)
      group.set_attribute('TT_UNFOLDING', 'width_mm', width)
      group.set_attribute('TT_UNFOLDING', 'groove_count', result[:groove_count])
      group.set_attribute('TT_UNFOLDING', 'pitch_mm', result[:pitch_mm])
      group.set_attribute('TT_UNFOLDING', 'tool_diameter_mm', result[:groove_width_mm])
      group.set_attribute('TT_UNFOLDING', 'depth_mm', result[:kerf_depth_mm])
      model.commit_operation
      model.selection.clear
      model.selection.add(group)
      "Đã tạo preview 2D tại Z cao hơn mô hình 50 mm: #{length.round(2)} × #{width.round(2)} mm, #{result[:groove_count]} đường rãnh. Đây là đường tâm tham chiếu, chưa bù bán kính dao."
    rescue StandardError
      begin
        model.abort_operation if model
      rescue StandardError
      end
      raise
    end

    def export_kerf_dxf(data)
      result = calculate_kerf(data)
      width = Float(data['panel_width'])
      raise 'Chiều rộng tấm phải lớn hơn đường kính dao.' unless width > Float(setting('kerf_tool_dia'))
      length = result[:arc_length_mm]
      raise 'Chiều dài triển khai không hợp lệ.' unless length > 0
      path = UI.savepanel('Xuất bản trải Kerf DXF', '', 'TT_UNFOLD_KERF.dxf')
      return nil unless path

      depth = result[:kerf_depth_mm]
      layer_depth = format('%.2f', depth).sub('.', '_')
      kerf_layer = "KERF_Z#{layer_depth}"
      lines = []
      lines << dxf_line(0, 0, length, 0, 'CUT_OUT')
      lines << dxf_line(length, 0, length, width, 'CUT_OUT')
      lines << dxf_line(length, width, 0, width, 'CUT_OUT')
      lines << dxf_line(0, width, 0, 0, 'CUT_OUT')
      count = result[:groove_count]
      1.upto(count) do |index|
        x = result[:pitch_mm] * index
        next if x <= 0 || x >= length
        lines << dxf_line(x, 0, x, width, kerf_layer)
      end
      File.open(path, 'wb') do |file|
        file.write("0\nSECTION\n2\nHEADER\n9\n$INSUNITS\n70\n4\n0\nENDSEC\n")
        file.write("0\nSECTION\n2\nTABLES\n0\nTABLE\n2\nLAYER\n70\n2\n")
        file.write("0\nLAYER\n2\nCUT_OUT\n70\n0\n62\n7\n6\nCONTINUOUS\n")
        file.write("0\nLAYER\n2\n#{kerf_layer}\n70\n0\n62\n1\n6\nCONTINUOUS\n")
        file.write("0\nENDTAB\n0\nENDSEC\n0\nSECTION\n2\nENTITIES\n")
        lines.each { |line| file.write(line) }
        file.write("0\nENDSEC\n0\nEOF\n")
      end
      "Đã xuất DXF R12: #{path}. Biên dạng 1:1, #{count} đường tâm rãnh; CAM phải áp dụng dao 6 mm và chiều sâu Z#{depth} mm. Kiểm tra bản vẽ trước gia công."
    end

    def dxf_line(x1, y1, x2, y2, layer)
      "0\nLINE\n8\n#{layer}\n10\n#{format('%.4f', x1)}\n20\n#{format('%.4f', y1)}\n30\n0.0\n11\n#{format('%.4f', x2)}\n21\n#{format('%.4f', y2)}\n31\n0.0\n"
    end

    # Ghi nhớ đối tượng người dùng vừa xác nhận bằng công cụ rà chuột.
    # HtmlDialog có thể làm mất selection tạm thời khi đổi focus giữa cửa sổ.
    def remember_scan_target(entity)
      @last_scan_target = entity if entity && entity.valid?
      true
    rescue StandardError
      false
    end

    # SRS v3.2: tạo phôi phẳng cho dải mặt, hỗ trợ Shell Mode khi khối đặc
    # không có mặt đối diện ở khoảng cách độ dày ván.
    # SRS v3.5 – phôi Solid nguyên vẹn, rãnh Kerf nằm trong Sub-Group riêng.
    def unfold_faces(faces, opts = {})
      model = Sketchup.active_model
      faces = Array(faces).select { |face| face.is_a?(Sketchup::Face) && face.valid? }
      raise 'Không có Face hợp lệ để trải.' if faces.empty?

      thickness = Float(opts[:thickness_mm] || setting('thickness') || 17.5)
      k_factor = Float(opts[:k_factor] || 0.45)
      skin = Float(opts[:skin_leave_mm] || setting('remaining_skin') || 1.5)
      pitch = Float(opts[:kerf_step_mm] || 4.0)
      layer_name = (setting('abf_layer_name') rescue nil).to_s
      groove_structure = (setting('kerf_structure') rescue nil).to_s
      groove_structure = 'subgroup' if groove_structure.empty?
      base_name = (opts[:base_name] || 'TamBoCong').to_s
      base_name = base_name.sub(/\\AABF_/i, '').strip if setting('clean_name_no_abf')
      base_name = 'TamBoCong' if base_name.empty?
      name_suffix = (setting('name_suffix') rescue '_BoCong').to_s
      name_suffix = '_BoCong' if name_suffix.empty?
      groove_tag_name = (setting('kerf_tag_name') rescue 'RANH_XE_KERF').to_s
      groove_tag_name = 'ABF_RANH_XE_KERF' if groove_tag_name.empty?
      groove_tag_name = "ABF_#{groove_tag_name}" unless groove_tag_name.match?(/\AABF_/i)
      raise 'Độ dày vỏ ván phải lớn hơn 0.' unless thickness > 0
      raise 'Hệ số K phải trong khoảng 0.30–0.50.' unless k_factor.between?(0.30, 0.50)
      raise 'Lớp chừa mặt phủ phải nhỏ hơn độ dày ván.' unless skin > 0 && skin < thickness
      raise 'Bước rãnh phải từ 2.5 đến 8 mm.' unless pitch.between?(2.5, 8.0)

      edge_counts = Hash.new(0)
      faces.each { |face| face.edges.each { |edge| edge_counts[edge] += 1 } }
      shared_edges = edge_counts.select { |_edge, count| count > 1 }.keys
      width = shared_edges.map(&:length).max
      width ||= faces.flat_map { |face| face.edges.map(&:length) }.max
      raise 'Không xác định được chiều rộng tấm từ dải mặt.' unless width && width > 1.mm

      curved_faces = faces.select do |face|
        face.edges.any? { |edge| (edge.respond_to?(:soft?) && edge.soft?) || (edge.respond_to?(:smooth?) && edge.smooth?) }
      end
      flat_faces = faces - curved_faces
      flat_len = flat_faces.sum(&:area) / width
      start_flat_len = flat_faces.first ? flat_faces.first.area / width : 0.0
      raw_curve_len = curved_faces.sum(&:area) / width
      is_shell = opts[:mode].to_s == 'shell' || raw_curve_len <= 0.0 || thickness > 50.0
      actual_t = thickness

      if !is_shell
        test_face = flat_faces.max_by(&:area)
        if test_face
          origin = test_face.bounds.center.offset(test_face.normal.reverse, 0.1.mm)
          hit = model.raytest([origin, test_face.normal.reverse], true)
          if hit && hit[0].distance(origin) > 0 && hit[0].distance(origin) <= 50.mm
            actual_t = hit[0].distance(origin).to_mm
          else
            is_shell = true
          end
        else
          is_shell = true
        end
      end

      curved_len = raw_curve_len
      bend_angle = 0.0
      if curved_faces.length > 1 && raw_curve_len > 0
        bend_angle = curved_faces.first.normal.angle_between(curved_faces.last.normal)
        if bend_angle > 1.0e-6
          measured_radius = raw_curve_len / bend_angle
          neutral_radius = is_shell ? measured_radius - (1.0 - k_factor) * actual_t : measured_radius + k_factor * actual_t
          raise 'Bán kính trục trung hòa không hợp lệ; kiểm tra lại mặt trong và độ dày vỏ.' unless neutral_radius > 0
          curved_len = neutral_radius * bend_angle
        end
      end

      total_length = flat_len + curved_len
      raise 'Chiều dài trải tính được không hợp lệ.' unless total_length > 1.mm
      raise 'Chiều rộng trải tính được không hợp lệ.' unless width > 1.mm
      edge_offset = Float(setting('edge_protection_offset') || setting('kerf_tool_dia'))
      edge_offset = Float(setting('kerf_tool_dia')) if edge_offset <= 0
      raise 'Chiều rộng tấm không đủ cho hai rãnh bảo vệ mép.' unless width > 2.0 * edge_offset.mm

      bbox = Geom::BoundingBox.new
      faces.each { |face| bbox.add(face.bounds) }
      offset = Geom::Vector3d.new(0, bbox.max.y - bbox.min.y + 100.mm, 0)
      source_entity = opts[:source_entity]
      source_material = opts[:material]
      source_material ||= source_entity.material if source_entity && source_entity.respond_to?(:material)
      source_material ||= faces.map { |face| face.material || face.back_material }.compact.first
      # Ưu tiên tên đối tượng gốc; ComponentInstance thường có instance.name rỗng,
      # vì vậy dự phòng definition.name và thuộc tính ABF/TT.
      source_name = (opts[:base_name] || opts[:source_name]).to_s.strip
      if source_name.empty? && source_entity
        source_name = source_entity.name.to_s.strip if source_entity.respond_to?(:name)
        if source_name.empty? && source_entity.is_a?(Sketchup::ComponentInstance)
          source_name = source_entity.definition.name.to_s.strip
        end
        source_name = source_entity.get_attribute('ABF', 'part_name', '').to_s.strip if source_name.empty?
        source_name = source_entity.get_attribute('TT_UNFOLDING', 'part_name', '').to_s.strip if source_name.empty?
      end
      source_name = base_name if source_name.empty?
      source_name = source_name.sub(/\AABF_/i, '').strip if setting('clean_name_no_abf')
      source_name = 'TamBoCong' if source_name.empty?
      source_name = source_name.sub(/_BoCong\z/i, '')

      model.start_operation('TRẢI TẤM BO CONG – ABF v3.8', true)
      begin
        groove_tag = model.layers[groove_tag_name] || model.layers.add(groove_tag_name)
        edge_protection_tag = model.layers['ABF_RANH_BAO_VE_MEP'] || model.layers.add('ABF_RANH_BAO_VE_MEP')

        group = model.entities.add_group
        group.name = "#{source_name}#{name_suffix}"
        group.definition.name = group.name
        group.material = source_material if source_material

        ents = group.entities
        rect_pts = [
          Geom::Point3d.new(0, 0, 0),
          Geom::Point3d.new(total_length, 0, 0),
          Geom::Point3d.new(total_length, width, 0),
          Geom::Point3d.new(0, width, 0)
        ]
        base = ents.add_face(rect_pts)
        raise 'Không dựng được mặt phôi phẳng.' unless base
        base.reverse! if base.normal.z < 0
        base.pushpull(actual_t.mm)
        # Đặt vật liệu lên các mặt phôi để các hệ thống đọc vật liệu theo Face cũng nhận được.
        ents.grep(Sketchup::Face).each do |face|
          face.material = source_material if source_material
          face.back_material = source_material if source_material
        end

        # In tên chi tiết trực tiếp trên mặt trên của phôi; không gắn Tag ABF_ cho Group chữ.
        label_height = [[width.to_mm * 0.035, 8.0].max, 18.0].min.mm
        label_group = ents.add_group
        label_group.name = 'TEN_CHI_TIET_MAT_TREN'
        label_entities = label_group.entities
        label_ok = label_entities.add_3d_text(
          source_name,
          TextAlignCenter,
          'Arial',
          true,
          false,
          label_height,
          0.0,
          actual_t.mm + 0.05.mm,
          true,
          0.0
        )
        if label_ok
          label_bounds = label_group.bounds
          label_center = label_bounds.center
          label_target = Geom::Point3d.new(total_length / 2.0, width / 2.0, actual_t.mm + 0.05.mm)
          label_group.transform!(Geom::Transformation.translation(label_target - label_center))
          label_group.set_attribute('TT_UNFOLDING', 'label_type', 'PART_NAME_ON_TOP_FACE')
          label_group.set_attribute('TT_UNFOLDING', 'part_name', source_name)
        else
          label_group.erase! if label_group.valid?
          label_group = nil
        end

        kerf_depth = actual_t - skin
        kerf_start = [[start_flat_len, 0.0].max, total_length].min
        kerf_end = [[start_flat_len + curved_len, kerf_start].max, total_length].min
        kerf_count = 0
        [edge_offset.mm, width - edge_offset.mm].each do |y_pos|
          edge_line = ents.add_line([0, y_pos, actual_t.mm], [total_length, y_pos, actual_t.mm])
          edge_line.layer = edge_protection_tag
          edge_line.set_attribute('ABF', 'toolpath_type', 'EDGE_PROTECTION_GROOVE')
          edge_line.set_attribute('ABF', 'edge_offset_mm', edge_offset)
          edge_line.set_attribute('ABF', 'tool_diameter_mm', setting('kerf_tool_dia').to_f)
        end
        kerf_grp = nil
        if groove_structure == 'subgroup'
          kerf_grp = ents.add_group
          kerf_grp.name = 'RANH_XE_KERF'
          kerf_grp.layer = model.layers[0] if model.layers[0]
        end
        kerf_entities = kerf_grp ? kerf_grp.entities : ents
        x_pos = kerf_start + pitch.mm
        while x_pos < kerf_end - 0.1.mm
          groove_line = kerf_entities.add_line([x_pos, 0, actual_t.mm], [x_pos, width, actual_t.mm])
          groove_line.layer = groove_tag
          groove_line.set_attribute('ABF', 'toolpath_type', 'KERF_GROOVE')
          groove_line.set_attribute('ABF', 'kerf_depth_mm', kerf_depth.round(3))
          groove_line.set_attribute('ABF', 'kerf_pitch_mm', pitch)
          kerf_count += 1
          x_pos += pitch.mm
        end
        # Chỉ các Line rãnh được gắn Tag/thuộc tính ABF; Group chứa rãnh không gắn ABF.

        # Đặt phôi trải ngay tại góc gốc của khối tham chiếu, không đẩy lệch ra ngoài.
        group.transform!(Geom::Transformation.new([bbox.min.x + offset.x, bbox.min.y + offset.y, bbox.min.z + offset.z]))
        group.set_attribute('TT_UNFOLDING', 'part_type', 'UNFOLDED_CURVED_PANEL')
        group.set_attribute('TT_UNFOLDING', 'part_name', group.name)
        group.set_attribute('TT_UNFOLDING', 'top_face_label', source_name)
        group.set_attribute('TT_UNFOLDING', 'top_face_label_created', !!(label_group && label_group.valid?))
        group.set_attribute('TT_UNFOLDING', 'source_part_name', source_name)
        group.set_attribute('TT_UNFOLDING', 'mode', is_shell ? 'SOLID_SHELL' : 'BOARD')
        group.set_attribute('TT_UNFOLDING', 'workflow_version', '3.8')
        group.set_attribute('TT_UNFOLDING', 'solid_check', group.manifold? ? 'MANIFOLD' : 'NOT_MANIFOLD')
        group.set_attribute('TT_UNFOLDING', 'thickness_mm', actual_t.round(3))
        group.set_attribute('TT_UNFOLDING', 'unfolded_length_mm', total_length.to_mm.round(3))
        group.set_attribute('TT_UNFOLDING', 'width_mm', width.to_mm.round(3))
        group.set_attribute('TT_UNFOLDING', 'k_factor', k_factor)
        group.set_attribute('TT_UNFOLDING', 'kerf_depth_mm', kerf_depth.round(3))
        group.set_attribute('TT_UNFOLDING', 'kerf_pitch_mm', pitch)
        group.set_attribute('TT_UNFOLDING', 'kerf_count', kerf_count)
        group.set_attribute('TT_UNFOLDING', 'edge_protection_groove_count', 2)
        group.set_attribute('TT_UNFOLDING', 'edge_protection_offset_mm', edge_offset)
        group.set_attribute('TT_UNFOLDING', 'bend_angle_deg', bend_angle * 180.0 / Math::PI)

        abf = group.attribute_dictionary('ABF', true)
        abf['part_type'] = 'UNFOLDED_CURVED_PANEL'
        abf['part_name'] = group.name.sub(/\\AABF_/i, '')
        abf['source_part_name'] = source_name
        abf['source_entity_persistent_id'] = source_entity.persistent_id if source_entity && source_entity.respond_to?(:persistent_id)
        abf['clean_name_no_abf'] = true
        abf['source_material_name'] = source_material ? source_material.name : ''
        abf['thickness'] = actual_t.round(2)
        abf['unfolded_length_mm'] = total_length.to_mm.round(2)
        abf['width_mm'] = width.to_mm.round(2)
        abf['grain'] = 1
        abf['grain_direction'] = 1
        abf['lock_grain'] = true
        abf['edge_top'] = '1mm'
        abf['edge_bottom'] = '1mm'
        abf['edge_left'] = ''
        abf['edge_right'] = ''
        abf['abf_layer'] = ''
        abf['kerf_tag'] = groove_tag_name
        abf['kerf_structure'] = groove_structure
        abf['kerf_tag'] = groove_tag_name
        abf['edge_protection_tag'] = 'ABF_RANH_BAO_VE_MEP'
        abf['edge_protection_offset_mm'] = edge_offset
        abf['edge_protection_groove_count'] = 2
        abf['note'] = "Trải tấm bo cong / Kerf sâu #{kerf_depth.round(2)}mm"

        model.commit_operation
        model.selection.clear
        model.selection.add(group)
        Sketchup.status_text = "ĐÃ TRẢI TẤM: #{total_length.to_mm.round(1)} × #{width.to_mm.round(1)} × #{actual_t.round(1)} mm · #{kerf_count} đường rãnh gán Tag #{groove_tag_name}"
        group
      rescue StandardError
        model.abort_operation
        raise
      end
    end

    def scan_selection
      model = Sketchup.active_model
      selection = model.selection.to_a.select { |entity| entity && entity.valid? }
      if selection.empty? && @last_scan_target && @last_scan_target.valid?
        selection = [@last_scan_target]
      end
      if selection.empty?
        raise 'Chưa có đối tượng để quét. Hãy bấm “RÀ CHUỘT NHẬN DIỆN”, rê lên tấm cần trải, click trái để xác nhận, rồi quay lại bấm “QUÉT HÌNH HỌC”.'
      end

      state = {
        faces: 0, edges: 0, groups: 0, components: 0,
        curved_faces: 0, planar_faces: 0, bounds: nil,
        warnings: [], selected: selection.length
      }
      normals = []
      points = []
      selection.each do |entity|
        scan_entity(entity, Geom::Transformation.new, state, normals, points)
      end
      raise 'Không tìm thấy Face trong đối tượng đã chọn.' if state[:faces] == 0

      tolerance = Float(setting('angle_tolerance') || 2.0)
      curved = 0
      normals.each do |entry|
        curved += 1 if entry[:curved]
      end
      state[:curved_faces] = curved
      state[:planar_faces] = state[:faces] - curved
      state[:bounds] = bounds_summary(points)
      state[:method_suggestion] = if curved == 0
        'flat'
      elsif curved.to_f / state[:faces] < 0.65
        'hybrid_review'
      else
        'surface_review'
      end
      state[:settings] = settings
      state[:kerf_depth_limit] = (Float(setting('thickness')) - Float(setting('remaining_skin'))).round(3)
      state[:kerf_tool_dia] = Float(setting('kerf_tool_dia'))
      state[:warnings] << 'Đây là thống kê lưới mặt phẳng của SketchUp; chưa xác nhận mặt trụ/cung giải tích.' if curved > 0
      state[:warnings] << 'Cần xác định mặt phủ thực tế trên mô hình trước khi phát sinh đường dao.' 
      state[:warnings] << 'Giai đoạn này chỉ quét và phân loại sơ bộ; chưa tạo đường Kerf/V-Groove hoặc xuất DXF.'
      state
    end

    def scan_entity(entity, transform, state, normals, points)
      case entity
      when Sketchup::Face
        state[:faces] += 1
        entity.edges.each { |edge| state[:edges] += 1 }
        normal = entity.normal
        begin
          normal = normal.transform(transform)
        rescue StandardError
          # Keep local normal for reporting if this SketchUp build cannot transform it.
        end
        adjacent_change = entity.edges.any? do |edge|
          edge.faces.any? do |other|
            next false if other == entity
            other_normal = other.normal
            begin
              other_normal = other_normal.transform(transform)
            rescue StandardError
            end
            begin
              angle = normal.angle_between(other_normal)
              angle > (Float(setting('angle_tolerance')) * Math::PI / 180.0)
            rescue StandardError
              false
            end
          end
        end
        normals << { curved: adjacent_change }
        entity.vertices.each do |vertex|
          points << vertex.position.transform(transform)
        end
      when Sketchup::Group
        state[:groups] += 1
        child_transform = transform * entity.transformation
        entity.entities.each { |child| scan_entity(child, child_transform, state, normals, points) }
      when Sketchup::ComponentInstance
        state[:components] += 1
        child_transform = transform * entity.transformation
        entity.definition.entities.each { |child| scan_entity(child, child_transform, state, normals, points) }
      end
    end

    def bounds_summary(points)
      return nil if points.empty?
      xs = points.map(&:x); ys = points.map(&:y); zs = points.map(&:z)
      {
        x: ((xs.max - xs.min).to_mm).round(2),
        y: ((ys.max - ys.min).to_mm).round(2),
        z: ((zs.max - zs.min).to_mm).round(2)
      }
    end

    # Công cụ rà chuột thời gian thực: nhận diện Face và Group/Component cha
    # bằng PickHelper, không sửa hình học nguồn.
    # ABF contact-face unfold: khi Face được đánh dấu TT_ABF, cho phép
    # nối qua các mặt kề có góc gập đến 90 độ để không bỏ rơi mặt gia công
    # ở phía bên kia đường tiếp diện. Với tấm thường vẫn giữ ngưỡng 25 độ.
    def tangent_chain(seed_face, instance_path = [])
      return [] unless seed_face && seed_face.valid?
      abf_contact = seed_face.get_attribute('TT_ABF', 'has_contact_profile', false) == true
      angle_limit = abf_contact ? 90.0 : 25.0
      queue = [seed_face]
      visited = {}
      result = []
      until queue.empty?
        face = queue.shift
        next unless face && face.valid?
        pid = face.persistent_id
        next if visited[pid]
        visited[pid] = true
        result << face
        face.edges.each do |edge|
          next unless edge && edge.valid?
          edge.faces.each do |neighbor|
            next if neighbor == face || visited[neighbor.persistent_id]
            soft = (edge.respond_to?(:soft?) && edge.soft?) ||
                   (edge.respond_to?(:smooth?) && edge.smooth?)
            angle = face.normal.angle_between(neighbor.normal) * 180.0 / Math::PI
            queue << neighbor if soft || angle <= angle_limit
          rescue StandardError
            next
          end
        end
      end
      result
    end

    class HoverTool
      def initialize
        @face = nil
        @instance = nil
        @path_transform = Geom::Transformation.new
        @chain = []
        @polygons = []
        @shift_only = false
      end

      def activate
        Sketchup.status_text = 'TRẢI TẤM: Rà chuột nhận diện dải mặt bo cong · SHIFT: chỉ mặt dưới trỏ · Click: xác nhận · ESC: thoát'
      end

      def deactivate(view)
        view.invalidate if view
        Sketchup.status_text = ''
      end

      def onMouseMove(flags, x, y, view)
        @shift_only = (flags & CONSTRAIN_MODIFIER_MASK) != 0
        helper = view.pick_helper
        helper.do_pick(x, y)
        @face = nil
        @instance = nil
        @chain = []
        @polygons = []
        if helper.count > 0
          path = helper.path_at(0)
          if path && !path.empty?
            @face = path.reverse.find { |entity| entity.is_a?(Sketchup::Face) && entity.valid? }
            @instance = path.find { |entity| entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance) }
            @path_transform = helper.transformation_at(0) || Geom::Transformation.new
            if @face
              @chain = @shift_only ? [@face] : TranTuanNoiThat::Unfolding.tangent_chain(@face)
              @polygons = @chain.map do |face|
                face.vertices.map { |vertex| vertex.position.transform(@path_transform) }
              end
            end
          end
        end
        Sketchup.status_text = if @face
          "TRẢI TẤM 3D | Nhận diện #{@chain.length} mặt liên kết#{@shift_only ? ' (Shift: tách mặt)' : ''} | Click trái: xác nhận"
        else
          'TRẢI TẤM 3D: Rà chuột lên tấm ván'
        end
        view.invalidate
      rescue StandardError => error
        @face = nil
        @instance = nil
        @chain = []
        @polygons = []
        puts "[TT Unfolding BFS] #{error.class}: #{error.message}"
      end

      def draw(view)
        return if @polygons.empty?
        view.drawing_color = Sketchup::Color.new(25, 105, 220, 65)
        @polygons.each { |points| view.draw(GL_POLYGON, points) if points.length >= 3 }
        view.drawing_color = Sketchup::Color.new(20, 90, 210)
        view.line_width = 2
        @polygons.each { |points| view.draw(GL_LINE_LOOP, points) if points.length >= 3 }
      rescue StandardError => error
        puts "[TT Unfolding Draw] #{error.class}: #{error.message}"
      end

      def onLButtonDown(_flags, _x, _y, view)
        unless @face && @face.valid? && !@chain.empty?
          UI.beep
          return
        end
        model = Sketchup.active_model
        target = @instance || @face
        model.selection.clear
        model.selection.add(target)
        TranTuanNoiThat::Unfolding.remember_scan_target(target)
        target.set_attribute('TT_UNFOLDING', 'selected_face_count', @chain.length)
        target.set_attribute('TT_UNFOLDING', 'face_persistent_ids', @chain.map(&:persistent_id).join(','))
        target.set_attribute('TT_UNFOLDING', 'workflow_version', '3.6')
        TranTuanNoiThat::Unfolding.unfold_faces(
          @chain,
          thickness_mm: TranTuanNoiThat::Unfolding.setting('thickness').to_f,
          k_factor: 0.45,
          skin_leave_mm: TranTuanNoiThat::Unfolding.setting('remaining_skin').to_f,
          kerf_step_mm: 4.0,
          mode: 'auto',
          material: @instance&.material,
          source_entity: @instance,
          base_name: (@instance && !@instance.name.to_s.empty? ? @instance.name : (@instance.is_a?(Sketchup::ComponentInstance) ? @instance.definition.name : nil))
        )
        view.invalidate
      rescue StandardError => error
        Sketchup.status_text = "TRẢI TẤM: Không thể xác nhận dải mặt: #{error.message}"
      end

      # SketchUp forwards TAB as virtual-key 9. Defer HtmlDialog creation
      # until the tool callback returns so focus changes do not swallow the dialog.
      def onKeyDown(key, _repeat, _flags, view)
        tab_key = (key.to_i == 9)
        if tab_key
          Sketchup.status_text = 'TRẢI TẤM: Đang mở bảng cài đặt...'
          UI.start_timer(0, false) { TranTuanNoiThat::Unfolding.open_settings }
        elsif key.to_i == 27
          Sketchup.active_model.select_tool(nil)
        end
        view.invalidate
      rescue StandardError => error
        puts "[TT Unfolding TAB] #{error.class}: #{error.message}"
        Sketchup.status_text = "TRẢI TẤM: Lỗi phím TAB - #{error.message}"
      end

      def onKeyUp(key, _repeat, _flags, view)
        if key.to_i == 9
          UI.start_timer(0, false) { TranTuanNoiThat::Unfolding.open_settings }
        end
        view.invalidate
      rescue StandardError => error
        puts "[TT Unfolding TAB UP] #{error.class}: #{error.message}"
      end
    end

    def open_settings
      if @dialog && @dialog.visible?
        @dialog.bring_to_front
        push_settings
        return @dialog
      end
      options = {
        dialog_title: 'TRẦN TUẤN – CÀI ĐẶT TRẢI TẤM',
        preferences_key: 'TranTuanNoiThat.Unfolding.Settings',
        scrollable: true,
        resizable: true,
        width: 620,
        height: 760,
        style: UI::HtmlDialog::STYLE_DIALOG
      }
      @dialog = UI::HtmlDialog.new(options)
      @dialog.set_html(dialog_html)
      @dialog.add_action_callback('ready') { |_ctx| push_settings }
      @dialog.add_action_callback('open_settings') { |_ctx| open_settings }
      @dialog.add_action_callback('save_settings') do |_ctx, payload|
        begin
          save_settings(JSON.parse(payload.to_s))
          push_settings
        rescue StandardError => error
          notify(error.message, 'error')
        end
      end
      @dialog.add_action_callback('activate_hover') { |_ctx| activate_hover }
      @dialog.add_action_callback('scan') do |_ctx|
        begin
          result = scan_selection
          @dialog.execute_script("window.showScanResult(#{JSON.generate(result)})")
        rescue StandardError => error
          notify(error.message, 'error')
        end
      end
      @dialog.add_action_callback('calculate_kerf') do |_ctx, payload|
        begin
          result = calculate_kerf(JSON.parse(payload.to_s))
          @dialog.execute_script("window.showKerfResult(#{JSON.generate(result)})")
        rescue StandardError => error
          notify(error.message, 'error')
        end
      end
      @dialog.add_action_callback('create_kerf_preview') do |_ctx, payload|
        begin
          notify(create_kerf_preview(JSON.parse(payload.to_s)), 'ok')
        rescue StandardError => error
          notify(error.message, 'error')
        end
      end
      @dialog.add_action_callback('export_kerf_dxf') do |_ctx, payload|
        begin
          notify(export_kerf_dxf(JSON.parse(payload.to_s)), 'ok')
        rescue StandardError => error
          notify(error.message, 'error')
        end
      end
      @dialog.add_action_callback('calculate_vgroove') do |_ctx, payload|
        begin
          result = calculate_vgroove(JSON.parse(payload.to_s))
          @dialog.execute_script("window.showVGrooveResult(#{JSON.generate(result)})")
        rescue StandardError => error
          notify(error.message, 'error')
        end
      end
      @dialog.set_on_closed { @dialog = nil }
      @dialog.show
      @dialog
    rescue StandardError => error
      UI.messagebox("Không mở được cài đặt Trải Tấm: #{error.message}")
      nil
    end

    def dialog_html
      <<~HTML
        <!doctype html><html lang="vi"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <style>
        *{box-sizing:border-box}body{margin:0;padding:18px;background:#f3f4f6;color:#222831;font:14px Segoe UI,Arial,sans-serif}
        h1{font-size:19px;margin:0 0 4px}p.sub{color:#69727e;margin:0 0 16px}
        .grid{display:grid;grid-template-columns:1fr 1fr;gap:12px}.field{background:#fff;border:1px solid #dce1e7;border-radius:9px;padding:11px}
        label{display:block;font-size:12px;color:#626d79;margin-bottom:6px}input,select{width:100%;padding:9px;border:1px solid #cbd2da;border-radius:6px;background:#fff;font-size:14px}
        .full{grid-column:1/-1}.actions{display:flex;gap:9px;margin-top:14px;flex-wrap:wrap}
        button{border:0;border-radius:7px;padding:10px 15px;background:#263746;color:#fff;font-weight:600;cursor:pointer}button.secondary{background:#e3e8ed;color:#263746}
        #notice{margin-top:12px;padding:10px;border-radius:7px;display:none}#notice.ok{display:block;background:#e6f4eb;color:#17633a}#notice.error{display:block;background:#fdebea;color:#9b2722}
        #result{margin-top:14px;background:#fff;border:1px solid #dce1e7;border-radius:9px;padding:13px;display:none}
        .stats{display:grid;grid-template-columns:repeat(3,1fr);gap:8px}.stat{background:#f1f4f7;padding:10px;border-radius:7px}.stat b{display:block;font-size:20px}
        ul{padding-left:20px;color:#596471}.tag{display:inline-block;background:#e8eef5;padding:5px 8px;border-radius:5px;margin:3px}
        </style></head><body>
        <h1>TRẢI TẤM</h1><p class="sub">Tự nhận diện dải bo cong – Kerf Bending / V-Groove</p>
        <div class="grid">
          <div class="field"><label>Độ dày ván (mm)</label><input id="thickness" type="number" min="0.1" step="0.1"></div>
          <div class="field"><label>Phương pháp</label><select id="method"><option value="auto">AUTO – Tự nhận diện</option><option value="kerf">Kerf Bending</option><option value="vgroove">V-Groove</option><option value="surface">Surface Unfold</option></select></div>
          <div class="field"><label>Mặt phủ bảo vệ</label><select id="laminate_side"><option value="bottom">BOTTOM – Mặt dưới</option><option value="top">TOP – Mặt trên</option></select></div>
          <div class="field"><label>Thịt chừa Kerf (mm)</label><input id="remaining_skin" type="number" min="0.1" step="0.1"></div>
          <div class="field"><label>Đường kính dao Kerf (mm)</label><input id="kerf_tool_dia" type="number" min="0.1" step="0.1"></div>
          <div class="field"><label>Khoảng lùi rãnh bảo vệ mỗi mép (mm)</label><input id="edge_protection_offset" type="number" min="0.1" step="0.1"></div>
          <div class="field"><label>Góc dao V</label><select id="v_bit_angle"><option>90</option><option>60</option><option>45</option></select></div>
          <div class="field"><label>Độ dày bản lề V (mm)</label><input id="hinge_thickness" type="number" min="0.1" step="0.1"></div>
          <div class="field"><label>Giới hạn thịt chừa Kerf (mm)</label><input id="kerf_depth" disabled></div>
          <div class="field full"><label>Thông số đang áp dụng</label><span class="tag">Mặt phủ BOTTOM</span><span class="tag">Rãnh từ mặt TOP</span><span class="tag">Kerf tối đa T - Skin</span></div>
        </div>
        <div class="field full" style="margin-top:12px"><strong>TÍNH PHÂN BỐ RÃNH KERF</strong><p class="sub">Nhập bán kính trong R, độ dày T và hệ số K. Bán kính trung hòa Rn = R + K×T; AUTO giới hạn bước rãnh 2.5–8 mm. Chức năng này tính phân bố sơ bộ, chưa tạo đường dao.</p>
          <div class="grid">
            <div class="field"><label>Bán kính trong R (mm)</label><input id="inner_radius" type="number" min="0.1" step="0.1" value="100"></div>
            <div class="field"><label>Hệ số trục trung hòa K</label><input id="k_factor" type="number" min="0.30" max="0.50" step="0.01" value="0.45"></div>
            <div class="field"><label>Góc uốn (độ)</label><input id="sweep_angle" type="number" min="0.1" max="360" step="0.1" value="90"></div>
            <div class="field"><label>Chế độ bước rãnh</label><select id="pitch_mode"><option value="auto">AUTO – theo góc đổi hướng</option><option value="fixed">FIXED – bước tối đa cố định</option></select></div>
            <div class="field"><label>Góc đổi hướng tối đa mỗi rãnh (độ)</label><input id="max_angle_step" type="number" min="0.1" max="30" step="0.1" value="5"></div>
            <div class="field"><label>Bước rãnh cố định (mm)</label><input id="fixed_pitch" type="number" min="0.1" step="0.1" value="10"></div>
            <div class="field"><label>Chiều rộng tấm trải (mm)</label><input id="panel_width" type="number" min="1" step="1" value="300"></div>
          </div>
          <div class="actions"><button onclick="calculateKerf()">Tính bước và số rãnh</button><button class="secondary" onclick="createKerfPreview()">Tạo preview 2D</button><button class="secondary" onclick="exportKerfDxf()">Xuất DXF Kerf R12</button></div>
        </div>
        <div class="field full" style="margin-top:12px"><strong>TÍNH HÌNH HỌC V-GROOVE</strong>
          <div class="grid">
            <div class="field"><label>Góc gập mong muốn (độ)</label><input id="fold_angle" type="number" min="1" max="179" step="1" value="90"></div>
          </div>
          <div class="actions"><button onclick="calculateVGroove()">Tính rãnh V</button></div>
        </div>
        <div id="vgroove_result" class="field full" style="display:none;margin-top:12px"></div>
        <div class="actions"><button onclick="window.sketchup.activate_hover()">BẬT RÀ CHUỘT 3D</button><button onclick="save()">Lưu cấu hình</button><button class="secondary" onclick="scan()">Quét đối tượng đang chọn</button></div>
        <div id="notice"></div><div id="result"></div><div id="kerf_result" class="field full" style="display:none;margin-top:12px"></div>
        <script>
        const ids=['thickness','method','laminate_side','remaining_skin','kerf_tool_dia','edge_protection_offset','v_bit_angle','hinge_thickness'];
        function setSettings(s){ids.forEach(k=>{document.getElementById(k).value=s[k]});document.getElementById('kerf_depth').value=(Number(s.thickness)-Number(s.remaining_skin)).toFixed(2);}
        function save(){let d={};ids.forEach(k=>d[k]=document.getElementById(k).value);window.sketchup.save_settings(JSON.stringify(d));}
        function scan(){window.sketchup.scan();}
        function calculateKerf(){let d={};['inner_radius','k_factor','sweep_angle','pitch_mode','max_angle_step','fixed_pitch'].forEach(k=>d[k]=document.getElementById(k).value);window.sketchup.calculate_kerf(JSON.stringify(d));}
        function createKerfPreview(){let d={};['inner_radius','k_factor','sweep_angle','pitch_mode','max_angle_step','fixed_pitch','panel_width'].forEach(k=>d[k]=document.getElementById(k).value);window.sketchup.create_kerf_preview(JSON.stringify(d));}
        function exportKerfDxf(){let d={};['inner_radius','k_factor','sweep_angle','pitch_mode','max_angle_step','fixed_pitch','panel_width'].forEach(k=>d[k]=document.getElementById(k).value);window.sketchup.export_kerf_dxf(JSON.stringify(d));}
        function calculateVGroove(){window.sketchup.calculate_vgroove(JSON.stringify({fold_angle:document.getElementById('fold_angle').value}));}
        function showVGrooveResult(r){let el=document.getElementById('vgroove_result');el.style.display='block';el.innerHTML='<h3>Kết quả V-Groove lý thuyết</h3><p>Chiều sâu: <b>'+r.groove_depth_mm+' mm</b> · Bề rộng miệng rãnh: <b>'+r.theoretical_opening_mm+' mm</b></p><p>Dao V '+r.bit_angle_deg+'° · Góc gập '+r.fold_angle_deg+'° · Gia công mặt '+r.machining_side+'</p><p>'+r.warning+'</p>';}
        function showKerfResult(r){let el=document.getElementById('kerf_result');el.style.display='block';el.innerHTML='<h3>Kết quả tính Kerf sơ bộ</h3><div class="stats"><div class="stat"><b>'+r.groove_count+'</b>Số rãnh</div><div class="stat"><b>'+r.pitch_mm+'</b>Bước rãnh (mm)</div><div class="stat"><b>'+r.arc_length_mm+'</b>Chiều dài cung (mm)</div></div><p>Dao '+r.groove_width_mm+' mm · Chiều sâu '+r.kerf_depth_mm+' mm · Mặt gia công '+r.machining_side+' · Mặt phủ '+r.protected_side+'</p><ul>'+r.warnings.map(x=>'<li>'+x+'</li>').join('')+'</ul>';}
        function setNotice(msg,kind){let n=document.getElementById('notice');n.className=kind;n.textContent=msg;}
        function showScanResult(r){let el=document.getElementById('result');el.style.display='block';let b=r.bounds||{};el.innerHTML='<h3>Kết quả quét hình học</h3><div class="stats"><div class="stat"><b>'+r.faces+'</b>Faces</div><div class="stat"><b>'+r.curved_faces+'</b>Mặt lưới cong</div><div class="stat"><b>'+r.groups+'</b>Groups</div></div><p>Kích thước bao: X '+(b.x??0)+' × Y '+(b.y??0)+' × Z '+(b.z??0)+' mm</p><p>Gợi ý AUTO: <strong>'+r.method_suggestion+'</strong></p><p>Kerf depth giới hạn: '+r.kerf_depth_limit+' mm · Dao: '+r.kerf_tool_dia+' mm</p><ul>'+r.warnings.map(x=>'<li>'+x+'</li>').join('')+'</ul>';}
        window.addEventListener('keydown',function(event){
          if(event.key==='Tab' || event.keyCode===9){
            event.preventDefault();
            if(window.sketchup && window.sketchup.open_settings){window.sketchup.open_settings();}
          }
        },true);
        window.addEventListener('DOMContentLoaded',()=>window.sketchup.ready());
        </script></body></html>
      HTML
    end
  end
end

# 1.9.524: trigger fresh FREE RBZ package for Solid Shell Unfold SRS v3.2.
