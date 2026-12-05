# encoding: UTF-8
require 'sketchup.rb'
require 'json'
require 'csv'

module TranTuanNoiThat
  module CNCWorkflow
    extend self

    DICT = 'TT_CNC_WORKFLOW'.freeze
    EDGE_DICT = 'TT_CNC_EDGE'.freeze
    SCHEMA_VERSION = 1

    DEFAULTS = {
      'board_thickness_mm' => 17.5,
      'sheet_width_mm' => 1220.0,
      'sheet_height_mm' => 2440.0,
      'margin_mm' => 12.0,
      'tool_diameter_mm' => 6.0,
      'safe_z_mm' => 35.0,
      'onion_skin_mm' => 0.4,
      'edge_thickness_mm' => 1.0,
      'edge_material' => 'ABS',
      'edge_color' => 'MATCH_BOARD',
      'edge_deduction' => true,
      'edge_deduction_threshold_mm' => 0.5,
      'edge_waste_mm' => 40.0
    }.freeze

    TOOLS = [
      ['smart_unfold', 'TRẢI TẤM 3D', 'unfold_cnc.svg'],
      ['edge_banding', 'DÁN CẠNH ABF', 'edge_banding_cnc.svg'],
      ['quick_import', 'NHẬP DXF / ABF', 'quick_import.svg'],
      ['auto_nesting', 'AUTO NESTING', 'auto_nesting.svg'],
      ['simulation', 'MÔ PHỎNG 3D', 'simulation.svg'],
      ['export_cnc', 'XUẤT CNC', 'export_cnc.svg']
    ].freeze

    def model
      Sketchup.active_model
    end

    def settings
      stored = model.get_attribute(DICT, 'settings', {})
      DEFAULTS.merge(stored.is_a?(Hash) ? stored : {})
    rescue StandardError
      DEFAULTS.dup
    end

    def save_settings(values)
      raise ArgumentError, 'Cấu hình phải là Hash.' unless values.is_a?(Hash)
      merged = settings.merge(values)
      validate_settings!(merged)
      model.set_attribute(DICT, 'settings', merged)
      merged
    end

    def validate_settings!(s)
      %w[board_thickness_mm sheet_width_mm sheet_height_mm tool_diameter_mm safe_z_mm].each do |key|
        value = Float(s[key])
        raise ArgumentError, "#{key} phải lớn hơn 0." unless value > 0
      end
      margin = Float(s['margin_mm'])
      raise ArgumentError, 'Lề ván không được âm.' if margin < 0
      raise ArgumentError, 'Lề ván vượt quá khổ tấm.' if margin * 2 >= [Float(s['sheet_width_mm']), Float(s['sheet_height_mm'])].min
      skin = Float(s['onion_skin_mm'])
      raise ArgumentError, 'Onion Skin phải lớn hơn hoặc bằng 0.' if skin < 0
      true
    end

    def parts
      value = model.get_attribute(DICT, 'parts', [])
      value.is_a?(Array) ? value : []
    rescue StandardError
      []
    end

    def add_part(data)
      raise ArgumentError, 'Dữ liệu chi tiết phải là Hash.' unless data.is_a?(Hash)
      item = {
        'id' => (data['id'] || "TT-#{Time.now.to_i}-#{rand(1000..9999)}").to_s,
        'schema_version' => SCHEMA_VERSION,
        'source' => data['source'] || 'sketchup',
        'name' => data['name'].to_s,
        'material' => data['material'].to_s,
        'color_code' => data['color_code'].to_s,
        'thickness_mm' => Float(data['thickness_mm']),
        'length_mm' => Float(data['length_mm']),
        'width_mm' => Float(data['width_mm']),
        'grain_direction' => data['grain_direction'] || 'X',
        'geometry' => data['geometry'] || {},
        'operations' => data['operations'] || [],
        'edge_banding' => data['edge_banding'] || [],
        'nesting' => data['nesting'] || {},
        'labels' => data['labels'] || {}
      }
      validate_part!(item)
      list = parts
      list.reject! { |p| p['id'] == item['id'] }
      list << item
      model.set_attribute(DICT, 'parts', list)
      item
    end

    def validate_part!(p)
      %w[thickness_mm length_mm width_mm].each do |key|
        raise ArgumentError, "#{key} không hợp lệ." unless p[key].to_f > 0
      end
      raise ArgumentError, 'Thiếu tên chi tiết.' if p['name'].to_s.strip.empty?
      true
    end

    def export_parts_json
      JSON.pretty_generate({ 'schema_version' => SCHEMA_VERSION, 'units' => 'mm', 'parts' => parts })
    end

    def export_parts_csv
      CSV.generate do |csv|
        csv << %w[id name material color_code thickness_mm length_mm width_mm grain_direction]
        parts.each do |p|
          csv << %w[id name material color_code thickness_mm length_mm width_mm grain_direction].map { |k| p[k] }
        end
      end
    end

    def open(tool_key = 'dashboard')
      if tool_key == 'smart_unfold' && defined?(TranTuanNoiThat::Unfolding)
        Unfolding.show
        return true
      end
      if tool_key == 'edge_banding'
        activate_edge_tool
        return true
      end
      show_dashboard(tool_key)
    end

    def activate_edge_tool
      Sketchup.status_text = 'TT CNC ABF: Click cạnh để gán chỉ · ESC thoát'
      model.select_tool(EdgeTool.new(settings))
      true
    rescue StandardError => error
      UI.messagebox("Không thể bật Dán cạnh ABF: #{error.message}")
      false
    end

    class EdgeTool
      def initialize(settings)
        @settings = settings
        @edge = nil
        @points = nil
      end

      def activate
        Sketchup.status_text = 'TT CNC ABF: Rà cạnh và click để gán chỉ · ESC thoát'
      end

      def deactivate(view)
        view.invalidate if view
        Sketchup.status_text = ''
      end

      def onMouseMove(_flags, x, y, view)
        helper = view.pick_helper
        helper.do_pick(x, y)
        path = helper.path_at(0) if helper.count > 0
        @edge = path && path.reverse.find { |entity| entity.is_a?(Sketchup::Edge) && entity.valid? }
        @points = nil
        if @edge
          tr = helper.transformation_at(0) || Geom::Transformation.new
          @points = [@edge.start.position.transform(tr), @edge.end.position.transform(tr)]
          Sketchup.status_text = "TT CNC ABF: Cạnh #{format('%.1f', @edge.length.to_mm)} mm · Click để gán #{@settings['edge_material']} #{@settings['edge_thickness_mm']} mm"
        else
          Sketchup.status_text = 'TT CNC ABF: Rà chuột lên cạnh cần dán'
        end
        view.invalidate
      rescue StandardError => error
        @edge = nil
        @points = nil
        puts "[TT CNC Edge hover] #{error.class}: #{error.message}"
      end

      def draw(view)
        return unless @edge && @edge.valid? && @points
        view.drawing_color = Sketchup::Color.new(0, 170, 120)
        view.line_width = 5
        view.draw(GL_LINES, @points)
      rescue StandardError => error
        puts "[TT CNC Edge draw] #{error.class}: #{error.message}"
      end

      def onLButtonDown(_flags, _x, _y, view)
        unless @edge && @edge.valid?
          UI.beep
          return
        end
        m = Sketchup.active_model
        m.start_operation('TT CNC - Gán chỉ ABF', true)
        begin
          @edge.set_attribute(TranTuanNoiThat::CNCWorkflow::EDGE_DICT, 'material', @settings['edge_material'])
          @edge.set_attribute(TranTuanNoiThat::CNCWorkflow::EDGE_DICT, 'thickness_mm', @settings['edge_thickness_mm'].to_f)
          @edge.set_attribute(TranTuanNoiThat::CNCWorkflow::EDGE_DICT, 'color_code', @settings['edge_color'])
          @edge.set_attribute(TranTuanNoiThat::CNCWorkflow::EDGE_DICT, 'locked', false)
          m.commit_operation
          Sketchup.status_text = 'TT CNC ABF: Đã gán chỉ. Tiếp tục chọn cạnh hoặc ESC.'
        rescue StandardError
          m.abort_operation
          raise
        end
        view.invalidate
      rescue StandardError => error
        UI.messagebox("Gán chỉ ABF thất bại: #{error.class}: #{error.message}")
      end

      def onKeyDown(key, _repeat, _flags, view)
        Sketchup.active_model.select_tool(nil) if key == 27
        view.invalidate
      end
    end

    def show_dashboard(tool_key = 'dashboard')
      dialog = @dialog
      if dialog && dialog.visible?
        dialog.execute_script("selectTool(#{tool_key.to_json})")
        dialog.bring_to_front
        return true
      end
      dialog = UI::HtmlDialog.new(
        dialog_title: 'TRẦN TUẤN – CNC WORKFLOW',
        preferences_key: 'TT_CNC_Workflow',
        scrollable: true, resizable: true, width: 980, height: 720,
        style: UI::HtmlDialog::STYLE_DIALOG
      )
      @dialog = dialog
      dialog.set_html(dialog_html)
      dialog.add_action_callback('save_settings') do |_ctx, json|
        begin
          parsed = JSON.parse(json)
          save_settings(parsed)
          dialog.execute_script("notice('Đã lưu cấu hình CNC.','ok')")
        rescue StandardError => error
          dialog.execute_script("notice(#{error.message.to_json},'error')")
        end
      end
      dialog.add_action_callback('activate_edge') { |_ctx| activate_edge_tool }
      dialog.add_action_callback('open_unfold') { |_ctx| Unfolding.show if defined?(TranTuanNoiThat::Unfolding) }
      dialog.add_action_callback('export_json') do |_ctx|
        path = UI.savepanel('Xuất dữ liệu chi tiết CNC', nil, 'TT_CNC_Parts.json')
        File.write(path, export_parts_json, mode: 'w:UTF-8') if path
      end
      dialog.add_action_callback('export_csv') do |_ctx|
        path = UI.savepanel('Xuất bảng chi tiết CNC', nil, 'TT_CNC_Parts.csv')
        File.write(path, export_parts_csv, mode: 'w:UTF-8') if path
      end
      dialog.add_action_callback('refresh') do |_ctx|
        dialog.execute_script("showParts(#{parts.to_json})")
      end
      dialog.show
      dialog.execute_script("selectTool(#{tool_key.to_json}); showParts(#{parts.to_json})")
      true
    rescue StandardError => error
      UI.messagebox("Không mở được CNC Workflow: #{error.class}: #{error.message}")
      false
    end

    def dialog_html
      s = settings
      <<~HTML
        <!doctype html><html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>
        *{box-sizing:border-box}body{margin:0;background:#f3f5f7;color:#202a34;font:14px Segoe UI,Arial;padding:18px}
        header{display:flex;align-items:center;justify-content:space-between;margin-bottom:14px}h1{font-size:20px;margin:0}
        .nav{display:grid;grid-template-columns:repeat(6,1fr);gap:7px;margin-bottom:14px}
        .nav button{min-height:76px;border:1px solid #d5dce3;border-radius:9px;background:#fff;color:#263746;font-weight:600}
        .nav button.active{border:2px solid #2176ae;background:#eaf4fb}.ico{font-size:23px;display:block;margin-bottom:5px}
        .panel{background:#fff;border:1px solid #dce2e8;border-radius:10px;padding:15px;margin-bottom:12px}
        .grid{display:grid;grid-template-columns:repeat(3,1fr);gap:10px}label{display:block;color:#65717d;font-size:12px;margin-bottom:5px}
        input,select{width:100%;padding:9px;border:1px solid #cbd4dc;border-radius:6px;background:#fff}
        button.action{border:0;background:#263746;color:white;border-radius:7px;padding:10px 14px;cursor:pointer;margin:5px 5px 0 0}
        button.secondary{background:#e6ebef;color:#263746}#notice{padding:9px;margin:10px 0;border-radius:6px;display:none}#notice.ok{display:block;background:#e4f5ea;color:#17633a}#notice.error{display:block;background:#fdebea;color:#982d28}
        table{width:100%;border-collapse:collapse}td,th{text-align:left;padding:8px;border-bottom:1px solid #e5e9ed;font-size:12px}
        .muted{color:#687581}.hidden{display:none}.warning{background:#fff5df;border:1px solid #f0d49b;padding:10px;border-radius:7px}
        @media(max-width:760px){.nav{grid-template-columns:repeat(3,1fr)}.grid{grid-template-columns:repeat(2,1fr)}}
        </style></head><body>
        <header><h1>TRẦN TUẤN · CNC WORKFLOW</h1><span class="muted">Unified Part Schema v#{SCHEMA_VERSION}</span></header>
        <div class="nav">
          <button id="nav-smart_unfold" onclick="selectTool('smart_unfold')"><span class="ico">▱</span>TRẢI TẤM</button>
          <button id="nav-edge_banding" onclick="selectTool('edge_banding')"><span class="ico">▤</span>DÁN CẠNH</button>
          <button id="nav-quick_import" onclick="selectTool('quick_import')"><span class="ico">⇩</span>NHẬP DXF/ABF</button>
          <button id="nav-auto_nesting" onclick="selectTool('auto_nesting')"><span class="ico">▦</span>NESTING</button>
          <button id="nav-simulation" onclick="selectTool('simulation')"><span class="ico">▷</span>MÔ PHỎNG</button>
          <button id="nav-export_cnc" onclick="selectTool('export_cnc')"><span class="ico">⇧</span>XUẤT CNC</button>
        </div>
        <div id="notice"></div>
        <section id="panel-smart_unfold" class="panel hidden"><h2>Smart Unfold</h2><p>Đang liên kết công cụ trải tấm 3D hiện có. Dùng nút dưới để mở bộ rà chuột và cấu hình Kerf/V-Groove.</p><button class="action" onclick="sketchup.open_unfold()">Mở TT UNFOLDING</button></section>
        <section id="panel-edge_banding" class="panel hidden"><h2>Edge Banding – Dán cạnh ABF</h2><div class="grid">
          <div><label>Vật liệu chỉ</label><select id="edge_material"><option>ABS</option><option>PVC</option><option>Acrylic</option><option>Veneer</option></select></div>
          <div><label>Độ dày chỉ (mm)</label><select id="edge_thickness_mm"><option>0.4</option><option>0.8</option><option selected>1.0</option><option>1.3</option><option>2.0</option></select></div>
          <div><label>Mã màu</label><input id="edge_color" value="MATCH_BOARD"></div>
        </div><p class="muted">Rà cạnh trên mô hình rồi click để gán thuộc tính ABF. Cạnh có thuộc tính Kerf/V-Groove sẽ được khóa ở bước tích hợp tiếp theo.</p><button class="action" onclick="saveEdge()">Lưu cấu hình</button><button class="action" onclick="sketchup.activate_edge()">Bắt đầu chọn cạnh</button></section>
        <section id="panel-quick_import" class="panel hidden"><h2>Quick Import</h2><div class="warning">Bản này chưa có bộ đọc DXF đầy đủ và ánh xạ layer/Z. Không dùng dữ liệu import ở trạng thái này để phát hành đường dao.</div></section>
        <section id="panel-auto_nesting" class="panel hidden"><h2>Auto Nesting</h2><div class="warning">Chưa có bộ nesting đa biên dạng và kiểm tra chồng lấn hoàn chỉnh. Không phát hành sơ đồ cắt tự động ở trạng thái này.</div></section>
        <section id="panel-simulation" class="panel hidden"><h2>3D Simulation</h2><div class="warning">Chờ dữ liệu toolpath đã được xác thực từ Nesting/Import. Chưa có mô phỏng va chạm thực.</div></section>
        <section id="panel-export_cnc" class="panel hidden"><h2>Export CNC</h2><div class="warning">Chưa cho phép xuất G-Code từ dữ liệu chưa qua xác minh Post-Processor và giới hạn máy.</div><button class="action secondary" onclick="sketchup.export_json()">Xuất dữ liệu JSON</button><button class="action secondary" onclick="sketchup.export_csv()">Xuất CSV danh sách</button></section>
        <section class="panel"><h3>Cấu hình xưởng</h3><div class="grid">
          <div><label>Khổ ván X (mm)</label><input id="sheet_width_mm" type="number" value="#{s['sheet_width_mm']}"></div>
          <div><label>Khổ ván Y (mm)</label><input id="sheet_height_mm" type="number" value="#{s['sheet_height_mm']}"></div>
          <div><label>Lề (mm)</label><input id="margin_mm" type="number" value="#{s['margin_mm']}"></div>
          <div><label>Dao cắt (mm)</label><input id="tool_diameter_mm" type="number" value="#{s['tool_diameter_mm']}"></div>
          <div><label>Safe Z (mm)</label><input id="safe_z_mm" type="number" value="#{s['safe_z_mm']}"></div>
          <div><label>Onion Skin (mm)</label><input id="onion_skin_mm" type="number" value="#{s['onion_skin_mm']}"></div>
        </div><button class="action" onclick="saveSettings()">Lưu cấu hình chung</button></section>
        <section class="panel"><h3>Unified Part Queue</h3><p class="muted">Dữ liệu chi tiết dùng chung giữa các bước. Các dòng chỉ được thêm khi đạt kiểm tra trường bắt buộc.</p><div id="parts"></div><button class="action secondary" onclick="sketchup.refresh()">Làm mới</button></section>
        <script>
        function notice(t,k){let n=document.getElementById('notice');n.textContent=t;n.className=k;n.style.display='block'}
        function selectTool(k){document.querySelectorAll('.nav button').forEach(x=>x.classList.remove('active'));document.querySelectorAll('section[id^=panel-]').forEach(x=>x.classList.add('hidden'));let b=document.getElementById('nav-'+k),p=document.getElementById('panel-'+k);if(b)b.classList.add('active');if(p)p.classList.remove('hidden')}
        function saveSettings(){let d={};['sheet_width_mm','sheet_height_mm','margin_mm','tool_diameter_mm','safe_z_mm','onion_skin_mm'].forEach(k=>d[k]=Number(document.getElementById(k).value));sketchup.save_settings(JSON.stringify(d))}
        function saveEdge(){let d={edge_material:document.getElementById('edge_material').value,edge_thickness_mm:Number(document.getElementById('edge_thickness_mm').value),edge_color:document.getElementById('edge_color').value};sketchup.save_settings(JSON.stringify(d))}
        function showParts(rows){let el=document.getElementById('parts');if(!rows||!rows.length){el.innerHTML='<p class="muted">Chưa có chi tiết trong hàng đợi.</p>';return}el.innerHTML='<table><tr><th>Tên</th><th>Vật liệu</th><th>Dày</th><th>Dài</th><th>Rộng</th></tr>'+rows.map(p=>'<tr><td>'+p.name+'</td><td>'+p.material+'</td><td>'+p.thickness_mm+'</td><td>'+p.length_mm+'</td><td>'+p.width_mm+'</td></tr>').join('')+'</table>'}
        window.addEventListener('DOMContentLoaded',()=>{sketchup.refresh()});
        </script></body></html>
      HTML
    end
  end
end
