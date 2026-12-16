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
      @path_edges = model.selection.to_a.grep(Sketchup::Edge).select(&:valid?)
      if @path_edges.empty?
        UI.messagebox("Hãy chọn trước các cạnh/đường cong liên tục làm biên dạng dẫn, sau đó chạy công cụ.")
        return false
      end
      @path_edges = order_edges(@path_edges)
      unless connected_path?(@path_edges)
        UI.messagebox('Các cạnh được chọn chưa tạo thành một đường dẫn liên tục.')
        return false
      end
      model.select_tool(self)
      @params = { 'shape' => 'square', 'width' => '20', 'height' => '20', 'radius' => '10' }
      @preview_group = nil
      @dialog = nil
      show_dialog
      true
    rescue StandardError => e
      puts "[TT TietDien] #{e.class}: #{e.message}"
      UI.messagebox("Không thể mở Tạo Tiết Diện: #{e.message}")
      false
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
      update_preview(@params.to_json)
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
      <div id="round" style="display:none"><label>Bán kính (mm)</label><input id="radius" type="number" min="0.1" step="0.1" value="10" oninput="send()"></div>
      <div class="preview"><svg viewBox="0 0 100 100" id="shapeview"><rect x="18" y="18" width="64" height="64" fill="#8bb8df" stroke="#245f9e" stroke-width="3"/></svg><div><b id="shapeName">Tiết diện vuông</b><div class="muted">Xem trước cập nhật theo thông số</div><div class="muted">Tag: ABF_TD<br>Instance: ABF_td</div></div></div>
      <div class="muted">Đường dẫn: các cạnh/đường cong đã chọn. Nhấn TAB trong vùng làm việc để mở lại bảng.</div>
      <div class="actions"><button onclick="sketchup.cancel()">Hủy</button><button class="primary" onclick="sketchup.create()">TẠO TIẾT DIỆN</button></div>
      <script>
      function fields(){let c=shape.value==='circle';rect.style.display=c?'none':'block';round.style.display=c?'block':'none';shapeName.textContent=c?'Tiết diện hình tròn':'Tiết diện vuông / chữ nhật';shapeview.innerHTML=c?'<circle cx="50" cy="50" r="32" fill="#8bb8df" stroke="#245f9e" stroke-width="3"/>':'<rect x="18" y="18" width="64" height="64" fill="#8bb8df" stroke="#245f9e" stroke-width="3"/>';}
      function send(){sketchup.update(JSON.stringify({shape:shape.value,width:width.value,height:height.value,radius:radius.value}));}
      fields();</script></body></html>
      HTML
    end

    def update_preview(json)
      data = JSON.parse(json.to_s)
      @params = data
      erase_preview
      model = Sketchup.active_model
      group = model.active_entities.add_group
      @preview_group = group
      build_sweep(group, data)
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

    def build_sweep(group, data)
      edges = @path_edges.select(&:valid?)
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
      group = model.active_entities.add_group
      build_sweep(group, @params)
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
      Sketchup.status_text = 'Đã tạo tiết diện theo đường dẫn · Tag ABF_TD · Instance ABF_td.'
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
