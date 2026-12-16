# encoding: UTF-8
require 'sketchup.rb'

module TranTuanNoiThat
  module TietDienTheoBienDang
    extend self
    NAME = 'TẠO TIẾT DIỆN THEO BIÊN DẠNG'.freeze
    TAG_NAME = 'ABF_TD'.freeze
    INSTANCE_NAME = 'ABF_td'.freeze

    def activate
      model = Sketchup.active_model
      @target_instance = model.selection.to_a.find { |item| item.is_a?(Sketchup::Group) || item.is_a?(Sketchup::ComponentInstance) }
      unless @target_instance && @target_instance.valid?
        UI.messagebox('Hãy chọn một khối Group/Component trước, sau đó chạy công cụ.')
        return false
      end
      @target_entities = @target_instance.is_a?(Sketchup::Group) ? @target_instance.entities : @target_instance.definition.entities
      @path_edges = []
      @selected_face = nil
      @selected_offset_points = nil
      @offset_points = nil
      @params = { 'shape' => 'square', 'width' => '20', 'height' => '20', 'radius' => '10', 'offset' => '50' }
      @preview_group = nil
      @dialog = nil
      model.select_tool(self)
      show_dialog
      Sketchup.status_text = 'Click trực tiếp vào mặt của Group để chọn biên dạng dẫn · TAB mở/ẩn bảng.'
      true
    rescue StandardError => e
      puts "[TT TietDien] #{e.class}: #{e.message}"
      UI.messagebox("Không thể mở Tạo Tiết Diện: #{e.message}")
      false
    end

    def onMouseMove(_flags, x, y, view)
      @selected_offset_points = nil
      return unless @target_instance && @target_instance.valid?
      helper = view.pick_helper
      helper.do_pick(x, y)
      face = nil
      edge = nil
      helper.count.times do |index|
        path = helper.path_at(index)
        next unless path && path.include?(@target_instance)
        candidate_face = path.reverse.find { |item| item.is_a?(Sketchup::Face) }
        candidate_edge = path.reverse.find { |item| item.is_a?(Sketchup::Edge) }
        next unless candidate_face && candidate_edge && candidate_face.valid? && candidate_edge.valid?
        next unless candidate_face.parent == @target_entities && candidate_edge.parent == @target_entities
        next unless candidate_face.outer_loop.edges.include?(candidate_edge)
        face, edge = candidate_face, candidate_edge
        break
      end
      unless face && edge
        @hover_face = @hover_edge = @offset_points = nil
        erase_preview
        view.invalidate
        return
      end
      @hover_face, @hover_edge = face, edge
      @offset_points = offset_edge_points(face, edge, @params['offset'])
      @selected_face = face
      update_preview(@params.to_json)
      Sketchup.status_text = "Đang xem trước cách mép #{Float(@params['offset'])} mm vào trong · Click cạnh để xác nhận."
      view.invalidate
    rescue StandardError => e
      puts "[TT TietDien hover] #{e.class}: #{e.message}"
    end

    def onLButtonDown(_flags, x, y, view)
      onMouseMove(0, x, y, view)
      unless @hover_face && @hover_edge && @offset_points
        Sketchup.status_text = 'Rê chuột lên cạnh của mặt Group để xem trước khoảng cách vào trong.'
        return
      end
      @selected_face = @hover_face
      @selected_edge = @hover_edge
      @selected_offset_points = @offset_points.map { |point| point.clone }
      Sketchup.status_text = 'Đã chọn cạnh và khoảng lùi vào trong. Chỉnh thông số hoặc bấm TẠO TIẾT DIỆN.'
      view.invalidate
    rescue StandardError => e
      puts "[TT TietDien pick] #{e.class}: #{e.message}"
      Sketchup.status_text = "Không chọn được cạnh: #{e.message}"
    end

    def offset_edge_points(face, edge, value)
      distance = positive(value, 'Khoảng cách cách mép')
      a = edge.start.position
      b = edge.end.position
      vector = b - a
      raise 'Cạnh có chiều dài bằng 0.' if vector.length < 0.001
      vector.normalize!
      inward = face.normal.cross(vector)
      raise 'Không xác định được hướng vào trong của mặt.' if inward.length < 0.001
      inward.normalize!
      midpoint = Geom::Point3d.linear_combination(0.5, a, 0.5, b)
      toward_center = face.bounds.center - midpoint
      toward_center = toward_center - vector.clone.tap { |v| v.length = toward_center.dot(vector) }
      inward.reverse! if inward.dot(toward_center) < 0
      [a.offset(inward, distance), b.offset(inward, distance)]
    end
    def order_loop_edges(edges, vertices)
      ordered = []
      vertices.each_cons(2) do |a, b|
        edge = edges.find { |item| (item.start == a && item.end == b) || (item.start == b && item.end == a) }
        ordered << edge if edge
      end
      a, b = vertices.last, vertices.first
      edge = edges.find { |item| (item.start == a && item.end == b) || (item.start == b && item.end == a) }
      ordered << edge if edge
      ordered
    end
    def order_edges(edges)
      remaining = edges.dup
      ordered = [remaining.shift]
      until remaining.empty?
        tail = ordered.last.vertices.find { |v| v != ordered.last.start } rescue nil
        tail ||= ordered.last.end
        index = remaining.index { |edge| edge.start == tail || edge.end == tail }
        break unless index
        edge = remaining.delete_at(index)
        ordered << edge
      end
      ordered
    end

    def connected_path?(edges)
      return false if edges.empty?
      edges.each_cons(2).all? { |a, b| (a.start == b.start || a.start == b.end || a.end == b.start || a.end == b.end) }
    end

    def show_dialog
      return @dialog.bring_to_front if @dialog && @dialog.visible?
      @dialog = UI::HtmlDialog.new(
        dialog_title: NAME, preferences_key: 'TT_TietDienTheoBienDang',
        width: 330, height: 410, resizable: true, scrollable: true,
        style: UI::HtmlDialog::STYLE_DIALOG
      )
      @dialog.add_action_callback('update') { |_ctx, json| update_preview(json) }
      @dialog.add_action_callback('create') { |_ctx| create_final }
      @dialog.add_action_callback('cancel') { |_ctx| cancel }
      @dialog.set_on_closed { erase_preview; @dialog = nil }
      @dialog.set_html(dialog_html)
      @dialog.show
      update_preview(@params.to_json) if @selected_face
    end

    def dialog_html
      <<~HTML
      <!doctype html><html lang="vi"><meta charset="utf-8"><style>
      body{font:13px Segoe UI,Arial;margin:14px;color:#252a30}h3{margin:0 0 12px}
      label{display:block;margin:11px 0 4px;font-weight:600}select,input{width:100%;padding:8px;border:1px solid #cbd1d8;border-radius:5px;box-sizing:border-box}
      .preview{margin:14px 0;padding:12px;border:1px solid #d8dde3;border-radius:7px;display:flex;align-items:center;gap:14px}
      svg{width:74px;height:74px}.muted{color:#68727d;font-size:12px}.actions{display:flex;gap:8px;margin-top:16px}
      button{padding:9px 12px;border:0;border-radius:5px;cursor:pointer;background:#e8ebef}button.primary{background:#245f9e;color:white;flex:1}
      </style><body><h3>TẠO TIẾT DIỆN</h3>
      <label>Hình tiết diện</label><select id="shape" onchange="fields();send()"><option value="square">Hình vuông / chữ nhật</option><option value="circle">Hình tròn</option></select>
      <div id="rect"><label>Chiều dài (mm)</label><input id="width" type="number" min="0.1" step="0.1" value="20" oninput="send()">
      <label>Chiều rộng (mm)</label><input id="height" type="number" min="0.1" step="0.1" value="20" oninput="send()"></div>
      <div id="round" style="display:none"><label>Bán kính (mm)</label><input id="radius" type="number" min="0.1" step="0.1" value="10" oninput="send()"></div>\n      <label>Khoảng cách từ cạnh vào trong (mm)</label><input id="offset" type="number" min="0" step="0.1" value="50" oninput="send()">
      <div class="preview"><svg viewBox="0 0 100 100" id="shapeview"><rect x="18" y="18" width="64" height="64" fill="#8bb8df" stroke="#245f9e" stroke-width="3"/></svg><div><b id="shapeName">Tiết diện vuông</b><div class="muted">Xem trước cập nhật theo thông số</div><div class="muted">Tag: ABF_TD<br>Instance: ABF_td</div></div></div>
      <div class="muted">Chọn Group, rê chuột lên cạnh của mặt: đường xem trước sẽ lùi vào trong theo khoảng cách nhập. Click cạnh để xác nhận. TAB mở/ẩn bảng.</div>
      <div class="actions"><button onclick="sketchup.cancel()">Hủy</button><button class="primary" onclick="sketchup.create()">TẠO TIẾT DIỆN</button></div>
      <script>
      function fields(){let c=shape.value==='circle';rect.style.display=c?'none':'block';round.style.display=c?'block':'none';shapeName.textContent=c?'Tiết diện hình tròn':'Tiết diện vuông / chữ nhật';shapeview.innerHTML=c?'<circle cx="50" cy="50" r="32" fill="#8bb8df" stroke="#245f9e" stroke-width="3"/>':'<rect x="18" y="18" width="64" height="64" fill="#8bb8df" stroke="#245f9e" stroke-width="3"/>';}
      function send(){sketchup.update(JSON.stringify({shape:shape.value,width:width.value,height:height.value,radius:radius.value,offset:offset.value}));}
      fields();</script></body></html>
      HTML
    end

    def update_preview(json)
      data = JSON.parse(json.to_s)
      @params = data
      if @hover_face && @hover_edge && @hover_face.valid? && @hover_edge.valid?
        @offset_points = offset_edge_points(@hover_face, @hover_edge, data['offset'])
      elsif @selected_face && @selected_edge && @selected_face.valid? && @selected_edge.valid?
        @selected_offset_points = offset_edge_points(@selected_face, @selected_edge, data['offset'])
      end
      erase_preview
      model = Sketchup.active_model
      raise 'Hãy click chọn mặt trên Group trước.' unless @selected_face && @selected_face.valid?
      group = @target_entities.add_group
      @preview_group = group
      points = @selected_offset_points || @offset_points
      raise 'Rê chuột lên cạnh và click để chọn đường dẫn trước.' unless points && points.length == 2
      preview_edges = group.entities.add_line(points[0], points[1])
      build_sweep(group, data, [preview_edges])
      mat = model.materials['TT_TD_PREVIEW'] || model.materials.add('TT_TD_PREVIEW')
      mat.color = Sketchup::Color.new(80, 155, 220)
      mat.alpha = 0.42
      group.entities.grep(Sketchup::Face).each { |face| face.material = mat; face.back_material = mat }
      group.name = 'TT_TD_PREVIEW'
      group.hidden = false
      model.active_view.invalidate
      true
    rescue StandardError => e
      puts "[TT TietDien preview] #{e.class}: #{e.message}"
      false
    end

    def build_sweep(group, data, source_edges = nil)
      edges = (source_edges || @path_edges).select(&:valid?)
      raise 'Không còn đường dẫn hợp lệ.' if edges.empty?
      first = edges.first
      origin = first.start.position
      direction = first.end.position - origin
      raise 'Đường dẫn có cạnh đầu bằng 0.' if direction.length < 0.001
      direction.normalize!
      helper = direction.parallel?([0,0,1]) ? Geom::Vector3d.new(1,0,0) : Geom::Vector3d.new(0,0,1)
      xaxis = direction.cross(helper)
      xaxis.normalize!
      yaxis = direction.cross(xaxis)
      yaxis.normalize!
      points = section_points(origin, xaxis, yaxis, data)
      face = group.entities.add_face(points)
      raise 'Không tạo được mặt tiết diện.' unless face && face.valid?
      face.reverse! if face.normal.dot(direction) < 0
      face.followme(edges)
      raise 'Không tạo được khối theo đường dẫn.' if group.entities.grep(Sketchup::Face).empty?
      group
    end

    def section_points(origin, xaxis, yaxis, data)
      if data['shape'].to_s == 'circle'
        radius = positive(data['radius'], 'Bán kính')
        (0...48).map do |i|
          a = 2.0 * Math::PI * i / 48
          origin.offset(xaxis, Math.cos(a) * radius).offset(yaxis, Math.sin(a) * radius)
        end
      else
        w = positive(data['width'], 'Chiều dài') / 2.0
        h = positive(data['height'], 'Chiều rộng') / 2.0
        [origin.offset(xaxis, -w).offset(yaxis, -h),
         origin.offset(xaxis, w).offset(yaxis, -h),
         origin.offset(xaxis, w).offset(yaxis, h),
         origin.offset(xaxis, -w).offset(yaxis, h)]
      end
    end

    def positive(value, label)
      n = Float(value.to_s.tr(',', '.'))
      raise "#{label} phải lớn hơn 0." unless n > 0 && n.finite?
      n.mm
    end

    def create_final
      model = Sketchup.active_model
      erase_preview
      model.start_operation(NAME, true)
      raise 'Hãy click chọn mặt trên Group trước.' unless @selected_face && @selected_face.valid?
      group = @target_entities.add_group
      points = @selected_offset_points
      raise 'Hãy rê chuột lên cạnh và click để xác nhận đường dẫn.' unless points && points.length == 2
      path_edge = group.entities.add_line(points[0], points[1])
      build_sweep(group, @params, [path_edge])
      tag = model.layers[TAG_NAME] || model.layers.add(TAG_NAME)
      group.layer = tag
      group.name = INSTANCE_NAME
      group.set_attribute('TT_TietDien', 'instance', INSTANCE_NAME)
      model.selection.clear
      model.selection.add(group)
      model.commit_operation
      @dialog.close if @dialog
      @dialog = nil
      model.select_tool(nil)
      Sketchup.status_text = 'Đã tạo tiết diện trên Group · Tag ABF_TD · Instance ABF_td.'
      true
    rescue StandardError => e
      model.abort_operation rescue nil
      UI.messagebox("Tạo tiết diện thất bại: #{e.message}")
      false
    end

    def erase_preview
      if @preview_group && @preview_group.valid?
        @preview_group.erase!
      end
      @preview_group = nil
    rescue StandardError
      @preview_group = nil
    end

    def cancel
      erase_preview
      @dialog.close if @dialog
      @dialog = nil
      Sketchup.active_model.select_tool(nil)
      Sketchup.active_model.active_view.invalidate
    end

    def onKeyDown(key, _repeat, _flags, _view)
      return unless key == VK_TAB
      if @dialog && @dialog.visible?
        @dialog.close
        @dialog = nil
      else
        show_dialog
      end
    end

    def deactivate(view)
      erase_preview
      view.invalidate if view
    end
  end
end
