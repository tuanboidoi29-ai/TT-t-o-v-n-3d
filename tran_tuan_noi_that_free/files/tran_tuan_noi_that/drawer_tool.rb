# encoding: UTF-8
module TranTuanNoiThat
  module Drawer
    extend self

    DEFAULTS = {
      'side_height' => 150.0, 'front_drop' => 12.0, 'rail_gap' => 2.0,
      'back_clearance' => 30.0,
      'division_mode' => 'count', 'max_size' => 300.0,
      'middle_stop' => false, 'top_stop' => false, 'top_stop_width' => 50.0,
      'stop_top_gap' => 2.0, 'stop_bottom_gap' => 2.0,
      'quantity' => 3, 'orientation' => 'vertical',
      'front_gap' => 10.0, 'bottom_mode' => 'cover',
      'bottom_thickness' => 9.0,
      'cabinet_bottom_thickness' => 17.5,
      'side_thickness' => 17.5,
      'bottom_offset' => 10.0,
      'mark_contact' => false,
      'scan_sibling_groups' => true,
      'reverse_depth' => false,
      'fallback_depth' => 500.0,
      'back_type' => 'inset', 'back_inset' => 5.0,
      'back_lift' => 10.0, 'back_thickness' => 9.0,
      'back_abf_layer' => 'ABF_HAU_NK',
      'drawer_type' => 'standard', 'lavabo_notch_width' => 120.0,
      'lavabo_notch_depth' => 100.0,
      'l_notch_width' => 150.0, 'l_notch_depth' => 150.0
    }.freeze

    def activate
      Sketchup.active_model.select_tool(Tool.new(settings))
    end

    def settings
      DEFAULTS.each_with_object({}) do |(key, value), data|
        data[key] = TranTuanNoiThat.setting("drawer_#{key}", value)
      end
    end

    def save_settings(data)
      DEFAULTS.each_key { |key| TranTuanNoiThat.save_setting("drawer_#{key}", data[key]) }
    end

    def show_settings(tool)
      @tool = tool
      @dialog.close if @dialog && @dialog.visible?
      @dialog = UI::HtmlDialog.new(
        dialog_title: 'TRẦN TUẤN - CÀI ĐẶT NGĂN KÉO',
        preferences_key: 'TranTuanNoiThat.Drawer', scrollable: true,
        resizable: true, width: 500, height: 760,
        style: UI::HtmlDialog::STYLE_DIALOG
      )
      @dialog.set_html(settings_html(tool.options))
      @dialog.add_action_callback('apply') do |_context, json|
        begin
          values = normalize(JSON.parse(json))
          save_settings(values)
          @tool.update_options(values) if @tool
          @dialog.execute_script("notice('Đã cập nhật preview.', false)")
        rescue StandardError => error
          @dialog.execute_script("notice(#{JSON.generate(error.message)}, true)")
        end
      end
      @dialog.show
    end

    def normalize(raw)
      raw = DEFAULTS.merge(raw)
      data = {}
      DEFAULTS.each do |key, default|
        data[key] = if default == true || default == false
                      raw[key] == true || raw[key].to_s == 'true'
                    elsif default.is_a?(String)
                      raw[key].to_s
                    else
                      raw[key].to_f
                    end
      end
      data['quantity'] = [[raw['quantity'].to_i, 1].max, 50].min
      data['orientation'] = raw['orientation'].to_s == 'horizontal' ? 'horizontal' : 'vertical'
      data['bottom_mode'] = raw['bottom_mode'].to_s == 'custom' ? 'custom' : 'cover'
      data['division_mode'] = raw['division_mode'] == 'maximum' ? 'maximum' : 'count'
      data['back_type'] = raw['back_type'].to_s == 'cover' ? 'cover' : 'inset'
      data['drawer_type'] = %w[lavabo l_left l_right].include?(raw['drawer_type'].to_s) ? raw['drawer_type'].to_s : 'standard'
      # Tu dong bat ABF khi chon DAY LOT; DAY PHU thi tat hoan toan ABF.
      data['bottom_mode'] = data['back_type'] == 'inset' ? 'custom' : 'cover'
      data['mark_contact'] = data['back_type'] == 'inset'
      data['back_abf_layer'] = raw['back_abf_layer'].to_s.strip
      data['back_abf_layer'] = 'ABF_HAU_NK' if data['back_abf_layer'].empty?
      raise 'Kích thước tối đa phải lớn hơn 0.' unless data['max_size'].finite? && data['max_size'] > 0
      numeric = DEFAULTS.select { |key, value| value.is_a?(Numeric) }.keys
      raise 'Các thông số kích thước không được âm.' if numeric.any? { |key| !data[key].finite? || data[key] < 0 }
      raise 'Độ dày tấm phải lớn hơn 0.' unless data['bottom_thickness'] > 0 && data['cabinet_bottom_thickness'] > 0 && data['side_thickness'] > 0
      raise 'Chiều cao thanh phải lớn hơn 0.' unless data['side_height'] > 0
      raise 'Độ dày tấm hậu phải lớn hơn 0.' unless data['back_thickness'] > 0
      data
    end

    def settings_html(values)
      json = JSON.generate(values)
      <<~HTML
        <!doctype html><html><head><meta charset="UTF-8"><style>
        *{box-sizing:border-box}body{margin:0;background:#171717;color:#eee;font:14px Arial;padding:20px}h2{margin:0;color:#ff8a22}.sub{color:#999;margin:5px 0 16px}.grid{display:grid;grid-template-columns:1fr 1fr;gap:11px}.field label{display:block;margin-bottom:5px;color:#ddd}.field input,.field select{width:100%;padding:9px;border:1px solid #444;border-radius:6px;background:#252525;color:#fff}.wide{grid-column:1/-1}.modes{display:flex;gap:16px;padding:8px;background:#222;border-radius:7px}button{width:100%;padding:12px;margin-top:18px;border:0;border-radius:7px;background:#f47b20;color:white;font-weight:bold;font-size:15px}#msg{height:20px;margin-top:9px;color:#67d78a}.quick-split{display:flex;gap:8px;margin:8px 0 12px}.quick-split button{flex:1;width:auto;margin:0;padding:9px 6px;font-size:13px;background:#1269c7;color:#fff;border:1px solid #58aaff;border-radius:7px;cursor:pointer}.quick-split button:hover{background:#2188f3}.note{color:#aaa;font-size:12px;margin-top:12px;line-height:1.4}.workspace{display:grid;grid-template-columns:190px minmax(0,1fr);gap:14px;align-items:start}.library{background:#0b2748;border:1px solid #2d6ea7;border-radius:10px;padding:10px;position:sticky;top:8px}.library h3,.params h3{margin:0 0 10px;font-size:14px;color:#fff}.lib-item{display:block;width:100%;text-align:left;margin:6px 0;padding:11px 10px;border:1px solid #2d6ea7;border-radius:8px;background:#09213d;color:#eaf5ff;cursor:pointer;font-weight:600}.lib-item.active{background:#1269c7;border-color:#8dccff}.params{min-width:0}.type-fields{display:none}.type-fields.active{display:block}.bottom-choice{display:grid;grid-template-columns:1fr 1fr;gap:8px}.bottom-choice button{margin:0;padding:10px 6px;background:#09213d!important;border:1px solid #397caf!important}.bottom-choice button.active{background:#1269c7!important;border-color:#8dccff!important}.section-card{border:1px solid #2d6ea7;border-radius:9px;padding:12px;margin:10px 0;background:#0b2748}.section-card h3{margin:0 0 10px}.hidden{display:none!important}@media(max-width:680px){.workspace{grid-template-columns:1fr}.library{position:static}.library-list{display:grid;grid-template-columns:1fr 1fr;gap:6px}.lib-item{margin:0}}
        </style><style id="tt-blue-white-theme">/*TT_BLUE_WHITE_THEME_v1*/:root{--bg:#06182d;--panel:#0b2748;--blue:#1677e8;--white:#f7fbff;--muted:#b9d8f5;--border:#2d6ea7}html,body{background:var(--bg)!important;color:var(--white)!important}body{font-family:Arial,"Segoe UI",sans-serif!important}h1,h2,h3,h4,h5,h6,label,legend,strong,b,.title,.name{color:#fff!important}p,.muted,.hint,.sub,.note,.help,.desc,.description,.small{color:var(--muted)!important}a{color:#8dccff!important}.top,.header,.head,.titlebar,.page-header,.app-header,.hero,.banner,.brand,.header-bar{background:linear-gradient(135deg,#0a4f9b,#147ce5)!important;color:#fff!important;border-color:#51a9ff!important}.panel,.card,.box,.section,.group,.pane,.sidebar,.content,.settings-card,.toolbar,.controls,.form-section,.block,.item,.row-card{background:var(--panel)!important;color:#fff!important;border-color:var(--border)!important}button,.btn,input[type=button],input[type=submit]{background:linear-gradient(180deg,#2188f3,#0c63be)!important;color:#fff!important;border:1px solid #53aaff!important;border-radius:7px!important}.primary,.go,.active,.selected,.danger,.warning,.secondary{background:#0f75dc!important;color:#fff!important;border-color:#68b8ff!important}input,select,textarea{background:#071d35!important;color:#fff!important;border:1px solid #3f7fb5!important;border-radius:6px!important}table{background:#09223f!important;color:#fff!important;border-color:#2c6595!important}th{background:#0e4f8d!important;color:#fff!important;border-color:#397caf!important}td{border-color:#244f74!important;color:#eaf5ff!important}tr:nth-child(even){background:#0a294a!important}tr:hover{background:#123d68!important}.badge,.pill,.tag,.chip{background:#0d5fae!important;color:#fff!important;border-color:#61b3ff!important}.ok,.success{color:#a9d9ff!important}.err,.error{color:#ffd9eb!important}hr{border-color:#2c628f!important}</style></head><body><h2>CÀI ĐẶT NGĂN KÉO</h2><div class="sub">TAB mở bảng này • thay đổi sẽ cập nhật preview</div><div class="grid">
        <div class="field"><label>Chiều cao 4 hồi (trái, phải, trước, sau) (mm)</label><input id="side_height" type="number" step="0.1"></div>
        <div class="field"><label>Hạ thanh trước (mm)</label><input id="front_drop" type="number" step="0.1"></div>
        <div class="field"><label>Hở ray mỗi bên (mm)</label><input id="rail_gap" type="number" step="0.1"></div>
        <div class="field"><label>Cách hậu (mm)</label><input id="back_clearance" type="number" step="0.1"></div>
        <div class="workspace wide">
          <aside class="library"><h3>THƯ VIỆN NGĂN KÉO</h3><div class="library-list">
            <button type="button" class="lib-item" data-drawer="standard">Ngăn kéo thường</button>
            <button type="button" class="lib-item" data-drawer="lavabo">Ngăn kéo lavabo</button>
            <button type="button" class="lib-item" data-drawer="l_left">Ngăn kéo chữ L trái</button>
            <button type="button" class="lib-item" data-drawer="l_right">Ngăn kéo chữ L phải</button>
          </div><div class="note">Chọn mẫu để hiện đúng thông số.</div></aside>
          <div class="params">
            <div class="section-card"><h3 id="selected-title">THÔNG SỐ MẪU NGĂN KÉO</h3><input id="drawer_type" type="hidden">
              <div class="grid">
                <div class="field type-fields type-l"><label>Rộng phần khoét chữ L (mm)</label><input id="l_notch_width" type="number" min="1" step="1"></div>
                <div class="field type-fields type-l"><label>Sâu phần khoét chữ L (mm)</label><input id="l_notch_depth" type="number" min="1" step="1"></div>
                <div class="field type-fields type-lavabo"><label>Rộng lòng góc U lavabo (mm)</label><input id="lavabo_notch_width" type="number" min="1" step="1"><div class="note">Điều chỉnh khoảng rộng giữa hai thành chữ U.</div></div>
                <div class="field type-fields type-lavabo"><label>Sâu khoét chữ U lavabo (mm)</label><input id="lavabo_notch_depth" type="number" min="1" step="1"></div>
              </div>
            </div>
            <div class="section-card"><h3>TÙY CHỈNH KIỂU ĐÁY</h3>
              <div class="bottom-choice"><button type="button" id="bottom-cover-btn">ĐÁY PHỦ</button><button type="button" id="bottom-inset-btn">ĐÁY LỌT</button></div>
              <div class="grid" style="margin-top:10px">
                <div class="field"><label>Co tấm đáy từ mép ngoài 4 hồi (mm)</label><input id="back_inset" type="number" min="0" step="0.1"></div>
                <div class="field"><label>Tịnh tiến tấm đáy lên theo trục Z (mm)</label><input id="back_lift" type="number" min="0" step="0.1"></div>
              </div><select id="back_type" class="hidden"><option value="cover">Đáy phủ</option><option value="inset">Đáy lọt</option></select>
            </div>
        <div class="hidden"><!-- bottom controls moved to library workspace --></div>
        <div class="field"><label>Độ dày tấm hậu (mm)</label><input id="back_thickness" type="number" min="0.1" step="0.1"></div>
        <div class="field wide"><label>Layer ABF tiếp diện hậu</label><input id="back_abf_layer" type="text" maxlength="80"></div>
        <div class="field"><label>Cách chia</label><select id="division_mode"><option value="count">Số lượng cố định</option><option value="maximum">Kích thước tối đa mỗi khoang</option></select></div>
        <div class="field"><label>Kích thước khoang tối đa (mm)</label><input id="max_size" type="number" min="1" step="0.1"></div>
        <div class="field"><label><input id="middle_stop" type="checkbox"> Thêm chặn giữa các tầng</label></div>
        <div class="field"><label><input id="top_stop" type="checkbox"> Thêm chặn trên</label></div>
        <div class="field"><label>Rộng thanh xà chặn trên (mm)</label><input id="top_stop_width" type="number" min="1" step="0.1"></div>
        <div class="field"><label>Chặn cách trên (mm)</label><input id="stop_top_gap" type="number" min="0" step="0.1"></div>
        <div class="field"><label>Chặn cách dưới (mm)</label><input id="stop_bottom_gap" type="number" min="0" step="0.1"></div>
        <div class="note wide">Ngang: chia các ngăn cạnh nhau, thêm vách dày bằng thành. Dọc: chia các tầng. Chặn đặt phía trước trong khoảng trống; cao = khoảng trống − cách trên − cách dưới.</div>
<div class="field"><label>Số lượng ngăn kéo</label><input id="quantity" type="number" min="1" max="50" step="1"></div>
        <div class="field"><label>Hở thanh trước (mm)</label><input id="front_gap" type="number" step="0.1"></div>
        <div class="field"><label>Dày tấm đáy ngăn kéo (mm)</label><input id="bottom_thickness" type="number" min="1" step="0.1"></div>
        <div class="field"><label>Dày đáy khoang tủ (mm)</label><input id="cabinet_bottom_thickness" type="number" min="1" step="0.1"></div>
        <div class="field"><label>Dày thanh (mm)</label><input id="side_thickness" type="number" step="0.1"></div>
        <div class="field"><label>Cách đáy / nâng toàn bộ hộc kéo (mm)</label><input id="bottom_offset" type="number" min="0" step="0.1"></div>
        <div class="field wide"><label>Chiều sâu dự phòng khi không dò thấy hậu (mm)</label><input id="fallback_depth" type="number" step="0.1"></div>
        <div class="field wide"><label><input id="scan_sibling_groups" type="checkbox"> Quét lòng tủ từ các Group/Component riêng lẻ (không cần Group cha)</label><div class="note">Bật để ghép các hồi, nóc, đáy và hậu nằm trong các Group/Component cùng cấp thành một khoang tủ ảo.</div></div>
        <div class="field wide"><label>Hướng tạo</label><div class="modes"><label><input type="radio" name="orientation" value="vertical"> Dọc</label><label><input type="radio" name="orientation" value="horizontal"> Ngang</label></div></div>
        <div class="field wide"><label>Hướng chiều sâu</label><div class="modes"><label><input id="reverse_depth" type="checkbox"> Đảo hướng ngăn kéo trước/sau</label></div></div>
        <div class="field wide"><label>Đánh dấu tiếp diện đáy</label><div class="modes"><label><input type="radio" name="bottom_mode" value="cover"> Không đánh dấu</label><label><input type="radio" name="bottom_mode" value="custom"> Cho phép đánh dấu ABF</label></div></div>
        <div class="field wide"><label>Đánh dấu tiếp diện</label><div class="modes"><label><input id="mark_contact" type="checkbox"> Đánh dấu biên thanh giao nhau với tấm đáy</label></div></div></div>
          </div>
        </div>
        </div><button onclick="applyNow()">ÁP DỤNG - CẬP NHẬT PREVIEW</button><div id="msg"></div><div class="note">Mặt trên tấm đáy khoang tủ là mốc chuẩn. Cách đáy sẽ tịnh tiến toàn bộ hộc kéo lên theo phương đứng, giữ nguyên kích thước và khoảng cách giữa các tấm. Click trong model sau khi chỉnh xong để tạo thật.</div>
        <script>
        const initial=#{json};
        Object.keys(initial).forEach(k=>{const el=document.getElementById(k);if(el){if(el.type==='checkbox')el.checked=initial[k]===true;else el.value=initial[k]}});
        document.querySelector(`input[name=orientation][value="${initial.orientation}"]`).checked=true;
        document.querySelector(`input[name=bottom_mode][value="${initial.bottom_mode}"]`).checked=true;
        document.getElementById('mark_contact').checked=initial.mark_contact===true||initial.mark_contact==='true';
        document.getElementById('reverse_depth').checked=initial.reverse_depth===true||initial.reverse_depth==='true';
        const drawerNames={standard:'NGĂN KÉO THƯỜNG',lavabo:'NGĂN KÉO LAVABO',l_left:'NGĂN KÉO CHỮ L TRÁI',l_right:'NGĂN KÉO CHỮ L PHẢI'};
        function selectDrawer(type,apply=true){
          document.getElementById('drawer_type').value=type;
          document.querySelectorAll('.lib-item').forEach(b=>b.classList.toggle('active',b.dataset.drawer===type));
          document.querySelectorAll('.type-fields').forEach(el=>el.classList.toggle('active',(type==='lavabo'&&el.classList.contains('type-lavabo'))||((type==='l_left'||type==='l_right')&&el.classList.contains('type-l'))));
          document.getElementById('selected-title').textContent=drawerNames[type]+' - THÔNG SỐ';
          if(apply)applyNow();
        }
        document.querySelectorAll('.lib-item').forEach(b=>b.addEventListener('click',()=>selectDrawer(b.dataset.drawer,true)));
        selectDrawer(initial.drawer_type||'standard',false);
        function syncBottomButtons(){const inset=document.getElementById('back_type').value==='inset';document.getElementById('bottom-cover-btn').classList.toggle('active',!inset);document.getElementById('bottom-inset-btn').classList.toggle('active',inset)}
        document.getElementById('bottom-cover-btn').addEventListener('click',()=>{document.getElementById('back_type').value='cover';syncBottomButtons();syncBottomType()});
        document.getElementById('bottom-inset-btn').addEventListener('click',()=>{document.getElementById('back_type').value='inset';syncBottomButtons();syncBottomType()});
        syncBottomButtons();
        function value(id){return document.getElementById(id).value}
        function quickSplit(count){document.getElementById('division_mode').value='count';document.getElementById('quantity').value=count;applyNow();notice('Đã chia nhanh '+count+' ngăn — preview đã cập nhật.',false)}
        function applyNow(){const data={};['division_mode','max_size','stop_top_gap','stop_bottom_gap','side_height','front_drop','rail_gap','back_clearance','quantity','front_gap','bottom_thickness','cabinet_bottom_thickness','side_thickness','fallback_depth','top_stop_width','back_type','back_inset','back_lift','back_thickness','back_abf_layer','drawer_type','lavabo_notch_width','lavabo_notch_depth','l_notch_width','l_notch_depth'].forEach(k=>data[k]=value(k));['middle_stop','top_stop','scan_sibling_groups'].forEach(k=>data[k]=document.getElementById(k).checked);data.orientation=document.querySelector('input[name=orientation]:checked').value;data.bottom_mode=document.querySelector('input[name=bottom_mode]:checked').value;data.mark_contact=document.getElementById('mark_contact').checked;data.reverse_depth=document.getElementById('reverse_depth').checked;data.bottom_offset=value('bottom_offset');sketchup.apply(JSON.stringify(data))}
        // ABF tu dong chi hoat dong khi chon DAY LOT.
        function syncBottomType(){
          const inset=document.getElementById('back_type').value==='inset';
          document.querySelector('input[name=bottom_mode][value="'+(inset?'custom':'cover')+'"]').checked=true;
          const mark=document.getElementById('mark_contact');
          mark.checked=inset;
          mark.disabled=true;
          applyNow();
        }
        document.getElementById('back_type').addEventListener('change',syncBottomType);
        document.getElementById('mark_contact').disabled=true;
        document.getElementById('reverse_depth').addEventListener('change',applyNow);
        // Cập nhật Preview ngay khi bật/tắt các thanh xà, không chờ bấm nút áp dụng.
        document.getElementById('top_stop').addEventListener('change',applyNow);
        document.getElementById('middle_stop').addEventListener('change',applyNow);
        // Trạng thái ABF luôn đồng bộ theo lựa chọn ĐÁY LỌT / ĐÁY PHỦ.
        const insetInitial=initial.back_type==='inset';
        document.querySelector('input[name=bottom_mode][value="'+(insetInitial?'custom':'cover')+'"]').checked=true;
        document.getElementById('mark_contact').checked=insetInitial;
        document.getElementById('mark_contact').disabled=true;
        function notice(text,bad){const e=document.getElementById('msg');e.textContent=text;e.style.color=bad?'#ff6767':'#67d78a'}
        </script></body></html>
      HTML
    end

    class Tool
      TAB = 9
      BOTTOM_COLOR = Sketchup::Color.new(145, 215, 255, 105)
      RAIL_COLOR = Sketchup::Color.new(255, 145, 45, 90)
      EDGE_COLOR = Sketchup::Color.new(225, 88, 0, 255)
      CONTACT_COLOR = Sketchup::Color.new(0, 255, 135, 255)
      CAVITY_COLOR = Sketchup::Color.new(25, 145, 255, 255)

      attr_reader :options

      def initialize(options)
        @options = Drawer.normalize(options)
        @ip = Sketchup::InputPoint.new
        @ip1 = Sketchup::InputPoint.new
        @ip2 = Sketchup::InputPoint.new
        reset
      end

      def activate; status; end
      def deactivate(view); view.invalidate; end
      def resume(view); status; view.invalidate; end

      def reset
        @state = 0
        @manual_mode = false
        @p1 = @p2 = @p3 = nil
        @origin = @axis_u = @axis_v = @surface_normal = nil
        @span_u = @span_v = nil
        @depth_axis = Y_AXIS
        @depth_length = @options['fallback_depth'].mm
        @auto_hover_ready = false
        @quick_split_pending = false
        @auto_container = nil
        @cavity_origin = nil
        @cavity_span_v = nil
        status
      end

      def update_options(values)
        old_reverse = @options['reverse_depth']
        @options = Drawer.normalize(values)
        if ready? && old_reverse != @options['reverse_depth']
          @depth_axis = @depth_axis.reverse
        end
        @depth_length = @options['fallback_depth'].mm unless ready? && @rear_detected
        Sketchup.active_model.active_view.invalidate
        status
      end

      def onMouseMove(_flags, x, y, view)
        if @state.zero?
          @ip.pick(view, x, y)
          if auto_detect_cavity(view, x, y)
            @auto_hover_ready = true
          else
            @auto_hover_ready = false
            clear_axes
            @recognition_result = nil
          end
          status
        elsif @state == 1
          @ip.pick(view, x, y, @ip1)
          if @ip.valid?
            prepare_second_point(@ip)
            analyze_depth(view) if valid_front?
          end
        elsif @state == 2 && @manual_mode
          @ip.pick(view, x, y, @ip2)
          if @ip.valid?
            @p3 = @ip.position
            setup_manual_axes(@p1, @p2, @p3)
            analyze_depth(view) if valid_front?
          end
        end
        view.tooltip = @ip.tooltip if @ip.valid?
        view.invalidate
      end

      def onLButtonDown(_flags, x, y, view)
        return if workspace_quick_split(x, y, view)
        if @state.zero?
          @ip.pick(view, x, y)
          if auto_detect_cavity(view, x, y)
            @auto_hover_ready = true
            return UI.beep unless valid_front? && !preview_parts.empty?
            create_drawers
            reset
            view.invalidate
            return
          end
          return UI.beep unless @ip.valid?
          @ip1.copy!(@ip)
          @p1 = @ip.position
          # Fallback: giữ quy trình 3 điểm cho hình học không nằm trong Group/Component.
          @manual_mode = true
          clear_axes
          @state = 1
        elsif @state == 1
          @ip.pick(view, x, y, @ip1)
          return UI.beep unless @ip.valid?
          prepare_second_point(@ip)
          if @manual_mode
            @p2 = @ip.position
            return UI.beep unless @p1.distance(@p2) > 1.mm
            @ip2.copy!(@ip)
            @state = 2
          else
            update_second_point(@ip.position)
            return UI.beep unless valid_front?
            analyze_depth(view)
            @state = 3
          end
        elsif @state == 2 && @manual_mode
          @ip.pick(view, x, y, @ip2)
          return UI.beep unless @ip.valid?
          @p3 = @ip.position
          return UI.beep unless setup_manual_axes(@p1, @p2, @p3) && valid_front?
          analyze_depth(view)
          @state = 3
        else
          return UI.beep if preview_parts.empty?
          create_drawers
          reset
        end
        status
        view.invalidate
      end

      def onKeyDown(key, _repeat, _flags, view)
        # Nhập nhanh /2, /3, /4 khi con trỏ đang ở trong khoang đã nhận diện.
        slash_key = [47, 191, 111].include?(key.to_i)
        digit_map = {50 => 2, 51 => 3, 52 => 4, 98 => 2, 99 => 3, 100 => 4}
        if @state.zero? && slash_key
          @quick_split_pending = true
          return
        elsif @quick_split_pending
          @quick_split_pending = false
          count = digit_map[key.to_i]
          if count && @auto_hover_ready && valid_front?
            apply_quick_split_count(count, view)
            return
          end
        end
        if [13, 10].include?(key.to_i) && @state.zero? && @auto_hover_ready && valid_front?
          return UI.beep if preview_parts.empty?
          create_drawers
          reset
          view.invalidate
          return
        end
        if key == TAB
          Drawer.show_settings(self)
          view.invalidate
        end
      end

      def onCancel(_reason, view)
        @state.zero? ? Sketchup.active_model.select_tool(nil) : reset
        view.invalidate
      end

      def draw(view)
        draw_workspace_quick_split(view)
        @ip.draw(view) if @ip.display?
        @ip1.draw(view) if @state > 0 && @ip1.display?
        @ip2.draw(view) if @manual_mode && @state > 1 && @ip2.display?
        if @manual_mode && @state == 1 && @p1 && @p2
          view.drawing_color = EDGE_COLOR
          view.line_width = 2
          view.draw(GL_LINES, [@p1, @p2])
        end
        if @state.zero? && @auto_hover_ready && valid_front?
          # Khung xanh biểu diễn đúng vùng lòng đã nhận diện trong Group/Component.
          cavity = box_points_at(@cavity_origin || @origin, 0, 0, 0, @span_u, @depth_length, @cavity_span_v || @span_v)
          view.drawing_color = CAVITY_COLOR
          view.line_width = 3
          view.draw(GL_LINES, box_lines(cavity))
        end
        return unless valid_front?
        parts = preview_parts
        parts.each do |part|
          points = box_points(*part[:box])
          view.drawing_color = part[:bottom] ? BOTTOM_COLOR : RAIL_COLOR
          if part[:polygon]
            base = part[:polygon].map { |x, y| local_point(x, y, part[:box][2]) }
            top = part[:polygon].map { |x, y| local_point(x, y, part[:box][2] + part[:box][5]) }
            view.draw(GL_POLYGON, base)
            view.draw(GL_POLYGON, top.reverse)
            side_faces = base.each_index.map { |i| [base[i], base[(i+1)%base.length], top[(i+1)%top.length], top[i]] }
            side_faces.each { |face| view.draw(GL_QUADS, face) }
            view.drawing_color = EDGE_COLOR
            view.line_width = 1
            view.draw(GL_LINE_LOOP, base)
            view.draw(GL_LINE_LOOP, top)
            side_faces.each { |face| view.draw(GL_LINES, [face[0],face[1],face[1],face[2],face[2],face[3],face[3],face[0]]) }
          else
            box_faces(points).each { |face| view.draw(GL_QUADS, face) }
            view.drawing_color = EDGE_COLOR
            view.line_width = 1
            view.draw(GL_LINES, box_lines(points))
          end
        end
        if @options['bottom_mode'] == 'custom' && @options['mark_contact']
          surfaces = contact_surfaces(parts)
          unless surfaces.empty?
            view.drawing_color = CONTACT_COLOR
            surfaces.each { |surface| view.draw(GL_QUADS, surface) }
            view.line_width = 3
            surfaces.each { |surface| view.draw(GL_LINE_LOOP, surface) }
          end
        end
      end

      def getExtents
        box = Geom::BoundingBox.new
        preview_parts.each { |part| box_points(*part[:box]).each { |point| box.add(point) } }
        box
      end

      private

      # Các nút chia nhanh hiển thị trực tiếp trong vùng làm việc SketchUp.
      # Tọa độ màn hình được dùng đồng nhất cho vẽ nút và nhận click.
      def workspace_quick_split_rects(view)
        width = view.vpwidth
        height = view.vpheight
        button_w = 76
        button_h = 30
        gap = 7
        # Tách cụm chia nhanh khỏi vùng thao tác phía dưới và hình học model.
        # Đặt cố định giữa mép trên viewport, không chạy theo con trỏ.
        total_w = button_w * 3 + gap * 2
        left = [(width - total_w) / 2.0, 12].max
        top = 58
        [2, 3, 4].each_with_index.map do |count, index|
          x1 = left + (button_w + gap) * index
          [count, x1, top, x1 + button_w, top + button_h]
        end
      rescue StandardError
        []
      end

      def draw_workspace_quick_split(view)
        rects = workspace_quick_split_rects(view)
        return if rects.empty?
        rects.each do |count, x1, y1, x2, y2|
          points = [
            Geom::Point3d.new(x1, y1, 0), Geom::Point3d.new(x2, y1, 0),
            Geom::Point3d.new(x2, y2, 0), Geom::Point3d.new(x1, y2, 0)
          ]
          active = @options['division_mode'] == 'count' && @options['quantity'].to_i == count
          view.drawing_color = active ? Sketchup::Color.new(15, 125, 220, 235) : Sketchup::Color.new(8, 35, 65, 220)
          view.draw2d(GL_QUADS, points)
          view.drawing_color = Sketchup::Color.new(125, 195, 255, 255)
          view.line_width = 1
          view.draw2d(GL_LINE_LOOP, points)
          view.draw_text(Geom::Point3d.new(x1 + 12, y1 + 8, 0), "CHIA /#{count}",
                         color: Sketchup::Color.new(255, 255, 255), size: 13, bold: true)
        end
        view.draw_text(Geom::Point3d.new([((view.vpwidth - 242) / 2.0), 12].max, 40, 0),
                       'CHIA NHANH NGĂN KÉO', color: Sketchup::Color.new(30, 145, 245), size: 12, bold: true)
      rescue StandardError => error
        puts "[TT Drawer quick split draw] #{error.class}: #{error.message}"
      end

      def workspace_quick_split(x, y, view)
        rect = workspace_quick_split_rects(view).find do |_count, x1, y1, x2, y2|
          x >= x1 && x <= x2 && y >= y1 && y <= y2
        end
        return false unless rect
        count = rect[0]
        apply_quick_split_count(count, view)
        true
      rescue StandardError => error
        puts "[TT Drawer quick split] #{error.class}: #{error.message}"
        UI.beep
        true
      end

      def apply_quick_split_count(count, view)
        count = [[count.to_i, 2].max, 4].min
        @options['division_mode'] = 'count'
        @options['quantity'] = count
        Drawer.save_settings(@options)
        view.invalidate
        status
        UI.beep
        true
      end

      def ready?
        @state >= 3
      end

      def clear_axes
        @origin = @axis_u = @axis_v = @surface_normal = nil
        @span_u = @span_v = nil
        @cavity_origin = nil
        @cavity_span_v = nil
      end

      def valid_front?
        @origin && @axis_u && @axis_v && @span_u && @span_v &&
          @span_u.abs > 1.mm && @span_v.abs > 1.mm
      end

      # Nhận diện lòng tủ khi rê chuột vào khoảng trống. Ray chuột thường chạm
      # mặt hậu; dùng Group/Component bao ngoài làm khung giới hạn và mặt hậu làm mốc sâu.
      # Nhận diện khoang bằng tia nhìn tại đúng tọa độ con trỏ.
      # Không phụ thuộc duy nhất vào InputPoint vì con trỏ thường nằm trên khoảng trống.
      def auto_detect_cavity(view, x = nil, y = nil)
        hit_point = nil
        face = nil
        transform = nil
        chain = []

        if !x.nil? && !y.nil?
          begin
            ray = view.pickray(x, y)
            hit = Sketchup.active_model.raytest(ray, true)
            if hit && hit[0].is_a?(Geom::Point3d)
              hit_point = hit[0]
              path = hit[1]
              if path.respond_to?(:to_a)
                entities = path.to_a
                face = entities.reverse.find { |entity| entity.is_a?(Sketchup::Face) }
                chain = entities.select do |entity|
                  entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
                end
                transform = Sketchup::InstancePath.new(entities).transformation if face
              end
            end
          rescue StandardError
            hit_point = face = transform = nil
            chain = []
          end
        end

        if !face && @ip.valid? && @ip.face
          face = @ip.face
          hit_point = @ip.position
          path = @ip.instance_path
          chain = path.respond_to?(:to_a) ? path.to_a.select do |entity|
            entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
          end : []
          transform = @ip.transformation
        end

        return false unless face && hit_point && transform
        containers = chain.reverse
        return false if containers.empty?

        normal = face.normal.transform(transform)
        return false unless normal.valid? && normal.length > 0.001
        normal.normalize!
        toward_camera = view.camera.direction.reverse
        normal = normal.reverse if normal.dot(toward_camera) < 0
        depth_axis = normal.reverse

        vertical = projected_axis(Z_AXIS, normal)
        vertical = projected_axis(Y_AXIS, normal) if vertical.length < 0.01
        vertical = projected_axis(X_AXIS, normal) if vertical.length < 0.01
        return false if vertical.length < 0.01
        vertical.normalize!
        horizontal = vertical.cross(normal)
        return false if horizontal.length < 0.01
        horizontal.normalize!

        candidates = containers.filter_map do |container|
          bounds = container.bounds
          next unless bounds && !bounds.empty?
          corners = (0..7).map { |index| bounds.corner(index) }
          rel = corners.map { |point| hit_point.vector_to(point) }
          us = rel.map { |vector| vector.dot(horizontal) }
          vs = rel.map { |vector| vector.dot(vertical) }
          ds = rel.map { |vector| vector.dot(depth_axis) }
          width = us.max - us.min
          height = vs.max - vs.min
          depth = ds.max - ds.min
          next unless width > 100.mm && height > 100.mm && depth > 100.mm
          next if width > 3000.mm || height > 3000.mm || depth > 3000.mm
          [width * height * depth, container, us.minmax, vs.minmax, ds.minmax]
        end

        # Trường hợp tủ được dựng bằng các tấm Group/Component riêng cùng cấp,
        # không có Group cha: ghép bounds các tấm lân cận thành một khung khoang ảo.
        # Ray nhận diện phía dưới vẫn kiểm tra mặt thật nên không coi khung bao là hình học.
        if @options['scan_sibling_groups']
          leaf = chain.last
          sibling_entities = begin
            parent = leaf && leaf.parent
            parent if parent.is_a?(Sketchup::Entities)
          rescue StandardError
            nil
          end
          if sibling_entities
            nearby = sibling_entities.to_a.select do |entity|
              next false unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
              next false unless entity.valid?
              bounds = entity.bounds
              next false unless bounds && !bounds.empty?
              px = [[hit_point.x, bounds.min.x].max, bounds.max.x].min
              py = [[hit_point.y, bounds.min.y].max, bounds.max.y].min
              pz = [[hit_point.z, bounds.min.z].max, bounds.max.z].min
              hit_point.distance(Geom::Point3d.new(px, py, pz)) <= 2500.mm
            rescue StandardError
              false
            end
            if nearby.length >= 3
              min_pt = Geom::Point3d.new(
                nearby.map { |entity| entity.bounds.min.x }.min,
                nearby.map { |entity| entity.bounds.min.y }.min,
                nearby.map { |entity| entity.bounds.min.z }.min
              )
              max_pt = Geom::Point3d.new(
                nearby.map { |entity| entity.bounds.max.x }.max,
                nearby.map { |entity| entity.bounds.max.y }.max,
                nearby.map { |entity| entity.bounds.max.z }.max
              )
              virtual_corners = (0..7).map do |index|
                Geom::Point3d.new(
                  (index & 1).zero? ? min_pt.x : max_pt.x,
                  (index & 2).zero? ? min_pt.y : max_pt.y,
                  (index & 4).zero? ? min_pt.z : max_pt.z
                )
              end
              rel = virtual_corners.map { |point| hit_point.vector_to(point) }
              us = rel.map { |vector| vector.dot(horizontal) }
              vs = rel.map { |vector| vector.dot(vertical) }
              ds = rel.map { |vector| vector.dot(depth_axis) }
              width = us.max - us.min
              height = vs.max - vs.min
              depth = ds.max - ds.min
              if width > 100.mm && height > 100.mm && depth > 100.mm &&
                 width <= 3000.mm && height <= 3000.mm && depth <= 3000.mm
                candidates << [width * height * depth, nil, us.minmax, vs.minmax, ds.minmax]
              end
            end
          end
  
        end
        # Thử lần lượt các Group/Component từ trong ra ngoài. Nếu Group nhỏ nhất
        # chỉ là vách/hậu hoặc khung phụ, tiếp tục thử Group cha thay vì bỏ cuộc.
        candidates.sort_by(&:first).each do |selected|
          _volume, selected_container, u_range, v_range, d_range = selected
          wall = @options['side_thickness'].mm
          u0 = u_range[0] + wall
          u1 = u_range[1] - wall
          v0 = v_range[0] + wall
          v1 = v_range[1] - wall
          front_d = d_range[0] + wall
          rear_d = d_range[1] - wall
          depth = rear_d - front_d
          next unless u1 - u0 > 100.mm && v1 - v0 > 100.mm && depth > 100.mm

          @axis_u = horizontal
          @axis_v = vertical
          @surface_normal = normal
          if @options['reverse_depth']
            @depth_axis = depth_axis.reverse
            @origin = hit_point.offset(horizontal, u0).offset(vertical, v0).offset(depth_axis, rear_d)
          else
            @depth_axis = depth_axis
            @origin = hit_point.offset(horizontal, u0).offset(vertical, v0).offset(depth_axis, front_d)
          end
          @span_u = u1 - u0
          @span_v = v1 - v0
          @depth_length = depth
          @rear_detected = true
          @manual_mode = false
          @auto_container = selected_container

          # Đo bề rộng bằng mặt vách thật, không dùng kích thước bao Group.
          measured = measure_cavity_width
          next unless measured
          left_u, right_u = measured
          @origin = @origin.offset(@axis_u, left_u)
          @span_u = right_u - left_u
          next unless @span_u > 100.mm

          @recognition_result = recognize_drawer_structure
          next unless @recognition_result && @recognition_result[:sides] && @recognition_result[:top]

          # Cách đáy là độ nâng toàn bộ hộc kéo: dịch gốc theo trục đứng,
          # giữ nguyên span để không làm co chiều cao hay chỉ nâng riêng tấm đáy.
          # Lưu mốc khoang gốc để đường bao Preview vẫn chỉ đúng khoang thật.
          @cavity_origin = @origin
          @cavity_span_v = @span_v
          bottom_offset = @options['bottom_offset'].to_f.mm
          next if bottom_offset >= @span_v - 20.mm
          if bottom_offset > 0
            @origin = @origin.offset(@axis_v, bottom_offset)
            @recognition_result[:label] = "#{@recognition_result[:label]} | nâng toàn bộ hộc #{bottom_offset.to_mm.round(1)} mm"
          end
          return true
        end
        false
      rescue StandardError => error
        puts "[TT Drawer hover detect] #{error.class}: #{error.message}"
        false
      end

      def prepare_second_point(input_point)
        clear_axes
        @p2 = input_point.position
        @manual_mode = !setup_face_axes(input_point)
        update_second_point(@p2) unless @manual_mode
      end

      def setup_face_axes(input_point)
        face = input_point.face
        return false unless face

        normal = face.normal.transform(input_point.transformation)
        return false unless normal.valid? && normal.length > 0
        normal.normalize!

        vertical = projected_axis(Z_AXIS, normal)
        vertical = projected_axis(Y_AXIS, normal) if vertical.length < 0.01
        vertical = projected_axis(X_AXIS, normal) if vertical.length < 0.01
        return false if vertical.length < 0.01
        vertical.normalize!
        horizontal = vertical.cross(normal)
        return false if horizontal.length < 0.01
        horizontal.normalize!

        @origin = @p1
        @surface_normal = normal
        @axis_v = vertical
        @axis_u = horizontal
        @depth_axis = normal
        true
      rescue StandardError
        false
      end

      def setup_manual_axes(point1, point2, point3)
        axis_u = point1.vector_to(point2)
        return false unless axis_u.valid? && axis_u.length > 1.mm
        axis_u.normalize!

        raw = point1.vector_to(point3)
        dot = raw.dot(axis_u)
        axis_v = Geom::Vector3d.new(
          raw.x - axis_u.x * dot,
          raw.y - axis_u.y * dot,
          raw.z - axis_u.z * dot
        )
        return false unless axis_v.valid? && axis_v.length > 1.mm
        axis_v.normalize!

        normal = axis_u.cross(axis_v)
        return false unless normal.valid? && normal.length > 0.01
        normal.normalize!

        @origin = point1
        @p2 = point2
        @p3 = point3
        @axis_u = axis_u
        @axis_v = axis_v
        @surface_normal = normal
        @span_u = point1.vector_to(point2).dot(axis_u)
        @span_v = point1.vector_to(point3).dot(axis_v)
        @depth_axis = normal
        true
      rescue StandardError
        clear_axes
        false
      end

      def projected_axis(axis, normal)
        dot = axis.dot(normal)
        Geom::Vector3d.new(
          axis.x - normal.x * dot,
          axis.y - normal.y * dot,
          axis.z - normal.z * dot
        )
      end

      def update_second_point(point)
        @p2 = point
        delta = @origin.vector_to(point)
        @span_u = delta.dot(@axis_u)
        @span_v = delta.dot(@axis_v)
      end

      def analyze_depth(view)
        @depth_axis = @surface_normal
        @rear_detected = false
        mid = local_point(@span_u * 0.5, 0, @span_v * 0.5, @surface_normal)
        candidates = [@surface_normal, @surface_normal.reverse].filter_map do |axis|
          hit = Sketchup.active_model.raytest([mid.offset(axis, 2.mm), axis], true)
          next unless hit && hit[0]
          distance = mid.distance(hit[0])
          next unless distance > 30.mm && distance < 3000.mm
          [distance, axis]
        end
        if candidates.any?
          distance, axis = candidates.min_by(&:first)
          @depth_length = distance
          @depth_axis = axis
          @rear_detected = true
        else
          @depth_length = @options['fallback_depth'].mm
          @depth_axis = view.camera.direction.dot(@surface_normal) > 0 ? @surface_normal : @surface_normal.reverse
        end
        @depth_axis = @depth_axis.reverse if @options['reverse_depth']
        @recognition_result = recognize_drawer_structure
      rescue StandardError
        @depth_length = @options['fallback_depth'].mm
        base = @surface_normal || Y_AXIS
        @depth_axis = @options['reverse_depth'] ? base.reverse : base
        @rear_detected = false
        @recognition_result = recognize_drawer_structure
      end

      # Quet ket cau ngan keo theo hinh hoc thuc trong model, khong phu thuoc camera.
      # Ray ngang tim hai mat hoi; ray doc tim mat dinh/day; ray theo chieu sau tim hau/xa sau.
      def recognition_ray(point, axis, sign)
        direction = axis.clone
        return nil unless direction.valid? && direction.length > 0.001
        direction.normalize!
        direction = direction.reverse if sign.to_i < 0
        start = point.offset(direction, 2.mm)
        hit = Sketchup.active_model.raytest([start, direction], true)
        return nil unless hit && hit[0].is_a?(Geom::Point3d)

        path = hit[1]
        face = path.respond_to?(:reverse) ? path.reverse.find { |entity| entity.is_a?(Sketchup::Face) } : nil
        return nil unless face

        transform = begin
          Sketchup::InstancePath.new(path).transformation
        rescue StandardError
          Geom::Transformation.new
        end
        normal = face.normal.transform(transform)
        return nil unless normal.valid? && normal.length > 0.001
        normal.normalize!
        { point: hit[0], distance: start.distance(hit[0]), normal: normal }
      rescue StandardError
        nil
      end

      def recognition_parallel?(hit, axis)
        return false unless hit && hit[:normal]
        axis.valid? && axis.length > 0.001 && hit[:normal].dot(axis).abs >= 0.88
      rescue StandardError
        false
      end

      def recognition_pair(point, axis)
        negative = recognition_ray(point, axis, -1)
        positive = recognition_ray(point, axis, 1)
        {
          negative: recognition_parallel?(negative, axis) ? negative : nil,
          positive: recognition_parallel?(positive, axis) ? positive : nil
        }
      end

      # Đo từ vách trái đến vách phải, bỏ qua bounds của Group bọc ngoài.
      # Các tia được bắn xuyên qua toàn bộ model nên vẫn tìm được mặt trong Group lồng nhau.
      def measure_cavity_width
        depth = @depth_length.to_f
        height = @span_v.to_f
        return nil unless depth > 100.mm && height > 100.mm
        samples = [0.35, 0.50, 0.65].map do |ratio|
          point = local_point(@span_u * 0.5, depth * ratio, height * 0.5)
          pair = recognition_pair(point, @axis_u)
          left = pair[:negative]
          right = pair[:positive]
          next unless left && right
          left_u = @origin.vector_to(left[:point]).dot(@axis_u)
          right_u = @origin.vector_to(right[:point]).dot(@axis_u)
          next unless right_u - left_u > 100.mm
          [left_u, right_u]
        end.compact
        return nil if samples.empty?
        # Chọn cặp đo có bề rộng ổn định nhất; trung vị giảm ảnh hưởng vật cản cục bộ.
        widths = samples.map { |pair| pair[1] - pair[0] }.sort
        target = widths[widths.length / 2]
        best = samples.min_by { |pair| (pair[1] - pair[0] - target).abs }
        best
      rescue StandardError => error
        puts "[TT Drawer width measure] #{error.class}: #{error.message}"
        nil
      end

      def recognize_drawer_structure
        result = {
          sides: false, top: false, bottom: false, rear: false,
          front_aligned: false, bottom_crossbar: false, rear_crossbar: false,
          rule: nil, reference: :side_pair, bottom_recess_mm: 0.0
        }
        return result unless valid_front? && @depth_axis && @depth_length.to_f > 10.mm

        depth = @depth_length.to_f
        mid = local_point(@span_u * 0.5, depth * 0.5, @span_v * 0.5)
        front = local_point(@span_u * 0.5, [depth * 0.04, 3.mm].max, @span_v * 0.5)
        rear = local_point(@span_u * 0.5, depth * 0.94, @span_v * 0.5)

        side_mid = recognition_pair(mid, @axis_u)
        side_front = recognition_pair(front, @axis_u)
        side_rear = recognition_pair(rear, @axis_u)
        top_bottom_mid = recognition_pair(mid, @axis_v)
        top_bottom_front = recognition_pair(front, @axis_v)
        top_bottom_rear = recognition_pair(rear, @axis_v)

        left_mid = !!side_mid[:negative]
        right_mid = !!side_mid[:positive]
        result[:sides] = left_mid && right_mid
        result[:top] = !!top_bottom_mid[:positive]
        result[:bottom] = !!top_bottom_mid[:negative]
        result[:front_aligned] = !!(side_front[:negative] && side_front[:positive] && top_bottom_front[:positive])

        # Hau sau: mat chan theo chieu sau, phai co phap tuyen gan song song truc sau.
        rear_mid_hit = recognition_ray(mid, @depth_axis, 1)
        result[:rear] = recognition_parallel?(rear_mid_hit, @depth_axis)

        # Xa day / xa sau: chi nhan khi co mat thanh ngang o dau hoac cuoi khoang,
        # va co mat chan phia sau tai vung thap cua ngan keo.
        front_bottom_bar = !!top_bottom_front[:negative]
        rear_bottom_bar = !!top_bottom_rear[:negative]
        result[:bottom_crossbar] = !result[:bottom] && (front_bottom_bar || rear_bottom_bar)
        low_z = @span_v * 0.08
        rear_low_point = local_point(@span_u * 0.5, depth * 0.94, low_z)
        rear_low_hit = recognition_ray(rear_low_point, @depth_axis, 1)
        result[:rear_crossbar] = recognition_parallel?(rear_low_hit, @depth_axis) && !result[:rear]

        # Lấy mặt trên tấm đáy khoang làm mốc cao độ. Mặt dưới đỉnh là giới hạn trên.
        # Dời gốc về đúng mặt trên đáy để toàn bộ preview/ngăn kéo nằm trong lòng khoang.
        if result[:bottom] && result[:sides] && result[:top]
          bottom_hit = top_bottom_mid[:negative]
          top_hit = top_bottom_mid[:positive]
          if bottom_hit && top_hit
            bottom_z = @origin.vector_to(bottom_hit[:point]).dot(@axis_v)
            top_z = @origin.vector_to(top_hit[:point]).dot(@axis_v)
            usable_height = top_z - bottom_z
            if usable_height > 50.mm
              @origin = @origin.offset(@axis_v, bottom_z)
              @span_v = usable_height
              result[:reference] = :bottom_panel

              # Dùng độ dày đáy khoang do người dùng cài để dò ngược mặt dưới.
              # Điểm dò đặt thấp hơn mặt dưới dự kiến 2 mm rồi bắn tia lên.
              configured_mm = @options['cabinet_bottom_thickness'].to_f
              probe_start = bottom_hit[:point].offset(@axis_v, -(configured_mm.mm + 4.mm))
              underside = recognition_ray(probe_start, @axis_v, 1)
              if recognition_parallel?(underside, @axis_v)
                measured_mm = bottom_hit[:point].distance(underside[:point]).to_mm
                result[:bottom_panel_thickness_mm] = measured_mm.round(1)
                result[:bottom_panel_thickness_match] = (measured_mm - configured_mm).abs <= 3.0
              else
                result[:bottom_panel_thickness_mm] = configured_mm
                result[:bottom_panel_thickness_match] = false
              end
            end
          end
        end

        # Thu tu uu tien: ket cau day du; du 2 hoi + dinh + day; bien the co xa;
        # cuoi cung moi chap nhan 2 hoi + dinh.
        if result[:sides] && result[:top] && result[:bottom] && result[:rear] && result[:front_aligned]
          result[:rule] = 1
        elsif result[:sides] && result[:top] && result[:bottom]
          result[:rule] = 2
        elsif result[:sides] && result[:top] && result[:bottom_crossbar] && result[:rear_crossbar]
          result[:rule] = 4
        elsif result[:sides] && result[:top]
          result[:rule] = 3
        end

        # Khi ray quet duoc tam day, lay cap hai hoi lam bo khung nhan dien;
        # ngoai le day thut lui thi uu tien moc tam day theo quy tac 6.
        if result[:bottom] && result[:sides] && result[:reference] != :bottom_panel
          result[:reference] = :side_pair
        end
        result[:label] = case result[:rule]
                         when 1 then 'Nhận diện đủ 2 hồi + đỉnh + đáy + hậu + mép trước thẳng'
                         when 2 then 'Nhận diện 2 hồi + đỉnh + đáy'
                         when 3 then 'Nhận diện 2 hồi + đỉnh'
                         when 4 then 'Nhận diện 2 hồi + đỉnh + xà đáy + xà sau'
                         else 'Chưa đủ mặt để xác nhận ngăn kéo'
                         end
        result[:label] += ' | lấy mặt trên đáy làm mốc' if result[:reference] == :bottom_panel
        result[:label] += " | dày đáy khoang #{result[:bottom_panel_thickness_mm]} mm" if result[:bottom_panel_thickness_mm]
        result[:label] += ' | khung hồi làm mốc' if result[:reference] == :side_pair && result[:bottom]
        result
      rescue StandardError => error
        puts "[TT Drawer recognition] #{error.class}: #{error.message}"
        result
      end

      def preview_parts
        return [] unless valid_front?
        x_min, x_max = [0, @span_u].minmax
        z_min, z_max = [0, @span_v].minmax
        horizontal = @options['orientation'] == 'horizontal'
        thick = @options['side_thickness'].mm
        top_panel_t = @options['cabinet_bottom_thickness'].mm
        length = horizontal ? x_max-x_min : z_max-z_min
        divider = horizontal ? thick : 0.0
        quantity = if @options['division_mode'] == 'maximum'
                     [( (length+divider) / (@options['max_size'].mm+divider) ).ceil, 1].max
                   else
                     @options['quantity'].to_i
                   end
        return [] if quantity > 50 || quantity < 1
        slot = (length-divider*(quantity-1))/quantity
        return [] if slot <= 0
        @actual_quantity = quantity
        y_min = 0
        y_max = @depth_length - @options['back_clearance'].mm
        return [] if y_max <= thick*2
        parts = []
        quantity.times do |index|
          if horizontal
            sx0 = x_min + (slot+divider)*index
            sx1 = sx0+slot
            sz0, sz1 = z_min, z_max
          else
            sx0, sx1 = x_min, x_max
            sz0 = z_min+slot*index
            sz1 = sz0+slot
          end
          drawer = parts_for_drawer(index,sx0,sx1,y_min,y_max,sz0,sz1)
          return [] if drawer.empty?
          parts.concat(drawer)
          if horizontal && index < quantity-1
            parts << {name: format('VACH_CHIA_%02d',index+1), box: [sx1,y_min,z_min,thick,y_max,z_max-z_min]}
          end
          last = index == quantity-1
          # Tao xa giua cho moi cap ngan keo xep tang.
          # Xa dat phia sau, can theo tam chieu cao tam hau cua tang duoi.
          if !horizontal && !last
            # Lấy tấm hậu của NGĂN KÉO PHÍA TRÊN (index + 1), không lấy tấm hậu ngăn dưới.
            upper_z0 = z_min + slot * (index + 1)
            upper_z1 = upper_z0 + slot
            upper_drawer = parts_for_drawer(index + 1, x_min, x_max, y_min, y_max, upper_z0, upper_z1)
            back_part = upper_drawer.find { |part| part[:name].start_with?('THANH_SAU') }
            next unless back_part
            bx, by, bz, bw, bd, bh = back_part[:box]
            support_height = [@options['top_stop_width'].to_f, 1.0].max.mm
            support_height = [support_height, bh].min
            # Chừa khoảng cách từ mặt dưới tấm hậu theo thông số "Chặn cách dưới".
            support_gap = [@options['stop_bottom_gap'].to_f, 0.0].max.mm
            support_z = bz - support_gap - support_height
            # Cùng mặt phẳng phía trước với xà CHAN_TREN.
            support_y = y_min
            support_depth = thick
            # Hai đầu xà chạm đúng mặt trong hồi trái/phải của tủ.
            support_x = x_min
            support_width = x_max - x_min
            if support_width > 0.1.mm && support_height > 0.1.mm && support_depth > 0.1.mm
              parts << {
                name: format('XA_GIUA_HAI_NGAN_KEO_%02d', index + 1),
                box: [support_x, support_y, support_z, support_width, support_depth, support_height],
                middle_crossbar: true
              }
            end
          end
        end
        # Xà ngang nối hai hồi tủ, nằm ngay dưới nóc và phía trước ngăn kéo.
        # Kích thước lọt lòng để hai đầu xà chạm mặt trong của hai hồi.
        if @options['top_stop']
          # x_min/x_max là hai mặt trong của hồi trái/phải trong hệ tọa độ lòng tủ.
          # Xà chạy hết bề rộng lọt lòng, hai cạnh đầu chạm trực tiếp hai hồi.
          bar_x0 = x_min
          bar_width = x_max - x_min
          bar_height = @options['top_stop_width'].mm
          # Dò trực tiếp mặt dưới tấm nóc bằng tia trong lòng khoang.
          # Không dùng bounds của Group làm cao độ chuẩn vì bounds có thể dư khe.
          probe = local_point((x_min + x_max) * 0.5, y_min + thick * 0.5, (z_min + z_max) * 0.5)
          roof_hit = recognition_ray(probe, @axis_v, 1)
          if recognition_parallel?(roof_hit, @axis_v)
            bar_top = @origin.vector_to(roof_hit[:point]).dot(@axis_v)
            bar_z = bar_top - bar_height
            if bar_width > 0.1.mm && bar_height > 0.1.mm && bar_z >= z_min
              parts << { name: 'CHAN_TREN', box: [bar_x0, y_min, bar_z, bar_width, thick, bar_height] }
            end
          else
            puts '[TT Drawer] Không dò được mặt dưới tấm nóc tại vị trí xà chặn trên.'
          end
        end
        parts
      end

      def parts_for_drawer(index, sx0, sx1, y0, y1, z0, z1)
        gap = @options['rail_gap'].mm
        thick = @options['side_thickness'].mm
        bottom_t = @options['bottom_thickness'].mm
        # z0 là mặt trên tấm đáy khoang: tấm đáy ngăn kéo đặt trên đó,
        # còn hai hồi/thanh bắt đầu từ mặt trên của chính tấm đáy ngăn kéo.
        rail_z = z0 + bottom_t
        max_h = [z1 - rail_z, 1.mm].max
        side_h = [@options['side_height'].mm, max_h].min
        # Hoi truoc dung chieu cao rieng, khong bi gioi han boi chieu cao tung tang chia.
        # Chi gioi han boi chieu cao long khoang thuc te.
        front_limit = [@span_v.to_f - bottom_t, 1.mm].max
        front_drop = @options['front_drop'].mm
        front_h = [side_h - front_drop, 1.mm].max
        back_h = side_h
        x0, x1 = sx0 + gap, sx1 - gap
        return [] if x1 - x0 <= thick * 2 || y1 - y0 <= thick * 2

        tag = (@actual_quantity || @options['quantity'].to_i) == 1 ? '' : format('_%02d', index + 1)
        parts = [
          { name: "THANH_TRAI#{tag}", box: [x0, y0, rail_z, thick, y1-y0, side_h] },
          { name: "THANH_PHAI#{tag}", box: [x1-thick, y0, rail_z, thick, y1-y0, side_h] },
          { name: "THANH_TRUOC#{tag}", box: [x0+thick, y0, rail_z, x1-x0-thick*2, thick, front_h] },
          { name: "THANH_SAU#{tag}", box: [x0+thick, y1-thick, rail_z, x1-x0-thick*2, thick, back_h] }
        ]
        if %w[l_left l_right].include?(@options['drawer_type'])
          notch_w = [[@options['l_notch_width'].to_f.mm, thick].max, x1-x0-thick*2-0.2.mm].min
          notch_d = [[@options['l_notch_depth'].to_f.mm, thick].max, y1-y0-thick*2-0.2.mm].min
          # Thanh TRƯỚC và thanh PHẢI giữ nguyên.
          # Thanh TRÁI/PHẢI và thanh SAU co ngắn theo đúng kích thước phần khoét L.
          # Hai vách trong tạo biên chữ L; các mặt chỉ chạm nhau, không chồng lấn.
          if @options['drawer_type'] == 'l_left'
            nx = x0 + notch_w
            ny = y1 - notch_d
            # Các tấm ghép chạm mặt trên toàn bề dày, không hở và không chồng khối.
            parts[0][:box] = [x0,y0,rail_z,thick,ny-y0,side_h] # thanh trái co theo góc L
            parts[3][:box] = [nx-thick,y1-thick,rail_z,(x1-thick)-(nx-thick),thick,back_h] # thanh sau co theo góc L
            parts << {name: "THANH_L_DOC#{tag}", box: [nx-thick,ny-thick,rail_z,thick,(y1-thick)-(ny-thick),side_h]}
            parts << {name: "THANH_L_NGANG#{tag}", box: [x0+thick,ny-thick,rail_z,(nx-thick)-(x0+thick),thick,side_h]}
            outline = [[x0,y0],[x1,y0],[x1,y1],[nx-thick,y1],[nx-thick,ny],[x0,ny]]
          else
            nx = x1 - notch_w
            ny = y1 - notch_d
            # Đối xứng mẫu L trái: các mặt ghép chạm kín, không hở và không chồng khối.
            parts[1][:box] = [x1-thick,y0,rail_z,thick,ny-y0,side_h] # thanh phải co theo góc L
            parts[3][:box] = [x0+thick,y1-thick,rail_z,(nx+thick)-(x0+thick),thick,back_h] # thanh sau co theo góc L
            parts << {name: "THANH_L_DOC#{tag}", box: [nx,ny-thick,rail_z,thick,(y1-thick)-(ny-thick),side_h]}
            parts << {name: "THANH_L_NGANG#{tag}", box: [nx+thick,ny-thick,rail_z,(x1-thick)-(nx+thick),thick,side_h]}
            outline = [[x0,y0],[x1,y0],[x1,ny],[nx+thick,ny],[nx+thick,y1],[x0,y1]]
          end
          # Bộ thông số đáy dùng chung cho mọi mẫu: thường, lavabo, L trái và L phải.
          # Đáy lọt co đều theo thông số chung; độ nâng Z cũng lấy từ cùng một thiết lập.
          bottom_inset = @options['back_type'] == 'inset' ? @options['back_inset'].to_f.mm : 0.mm
          bottom_lift = @options['back_type'] == 'inset' ? @options['back_lift'].to_f.mm : 0.mm
          bx0, bx1 = x0 + bottom_inset, x1 - bottom_inset
          by0, by1 = y0 + bottom_inset, y1 - bottom_inset
          bottom_z = rail_z - bottom_t + bottom_lift
          if bx1 - bx0 > 0.1.mm && by1 - by0 > 0.1.mm
            # Co biên dạng L theo cùng tỷ lệ X/Y để giữ nguyên góc lõm và hình dạng mẫu.
            sx = (bx1 - bx0) / (x1 - x0)
            sy = (by1 - by0) / (y1 - y0)
            inset_outline = outline.map { |px, py| [bx0 + (px - x0) * sx, by0 + (py - y0) * sy] }
            parts << {name: "TAM_DAY#{tag}", polygon: inset_outline, box: [bx0,by0,bottom_z,bx1-bx0,by1-by0,bottom_t], bottom: true, contact_z: rail_z}
          end
          return parts
        end

        if @options['drawer_type'] == 'lavabo'
          clear_w = [[@options['lavabo_notch_width'].to_f.mm, thick].max, x1-x0-thick*2-0.2.mm].min
          clear_d = [[@options['lavabo_notch_depth'].to_f.mm, 1.mm].max, y1-y0-thick*2-0.2.mm].min
          cx0 = (x0+x1-clear_w)*0.5
          cx1 = cx0+clear_w
          parts.reject! { |part| part[:name] == "THANH_SAU#{tag}" }
          # Hai đoạn thành sau chỉ chạm mặt ngoài hai vách U, không lấn vào thể tích vách U.
          left_end = cx0 - thick
          right_start = cx1 + thick
          left_w = left_end - (x0 + thick)
          right_w = (x1 - thick) - right_start
          parts << {name: "THANH_SAU_TRAI#{tag}", box: [x0+thick,y1-thick,rail_z,left_w,thick,back_h]} if left_w > 0.1.mm
          parts << {name: "THANH_SAU_PHAI#{tag}", box: [right_start,y1-thick,rail_z,right_w,thick,back_h]} if right_w > 0.1.mm
          # Ba tấm đứng bao quanh ba cạnh của góc chữ U, tạo thành hộc kỹ thuật lavabo.
          u_wall_h = side_h
          # Ghép 3 tấm theo mối nối chạm cạnh, không chồng khối:
          # hai vách bên dừng đúng tại mặt trong tấm ngang;
          # tấm ngang chạy hết bề rộng ngoài của hai vách bên.
          u_wall_h = side_h
          u_inner_y = y1 - clear_d
          parts << {name: "THANH_U_TRAI#{tag}", box: [cx0-thick,u_inner_y,rail_z,thick,clear_d,u_wall_h]}
          parts << {name: "THANH_U_PHAI#{tag}", box: [cx1,u_inner_y,rail_z,thick,clear_d,u_wall_h]}
          parts << {name: "THANH_U_TRONG#{tag}", box: [cx0-thick,u_inner_y-thick,rail_z,clear_w+thick*2,thick,u_wall_h]}
        end
        # QUY TAC DAY PHU:
        # - Mat tren tam day nam cung mat phang voi canh duoi ca 4 thanh.
        # - Tam day nam ben duoi va phu het bien ngoai khung 4 thanh.
        # - Do 4 thanh deu bat dau tai rail_z, mat tren day phai co Z = rail_z.
        # DAY LOT moi ap dung back_inset va back_lift rieng.
        cover_mode = @options['back_type'] == 'cover'
        if cover_mode
          bx0, bx1 = x0, x1
          by0, by1 = y0, y1
          bottom_z = rail_z - bottom_t
        else
          bottom_inset = @options['back_inset'].to_f.mm
          bottom_lift = @options['back_lift'].to_f.mm
          bx0, bx1 = x0 + bottom_inset, x1 - bottom_inset
          by0, by1 = y0 + bottom_inset, y1 - bottom_inset
          bottom_z = rail_z - bottom_t + bottom_lift
        end
        if bx1 - bx0 > 0.1.mm && by1 - by0 > 0.1.mm
          if @options['drawer_type'] == 'lavabo'
            clear_w = [[@options['lavabo_notch_width'].to_f.mm, thick].max, bx1-bx0-0.2.mm].min
            clear_d = [[@options['lavabo_notch_depth'].to_f.mm, 1.mm].max, by1-by0-0.2.mm].min
            cx0 = (bx0+bx1-clear_w)*0.5
            cx1 = cx0+clear_w
            # Một tấm đáy duy nhất dạng đa giác lõm chữ U, không chia thành ba mảnh.
            # Mép đáy chạy sát theo mặt trong của hai hồi và hai đoạn thành sau.
            outline = [
              [bx0, by0], [bx1, by0], [bx1, by1],
              [cx1, by1], [cx1, by1-clear_d],
              [cx0, by1-clear_d], [cx0, by1], [bx0, by1]
            ]
            parts << {
              name: "TAM_DAY#{tag}", polygon: outline,
              box: [bx0, by0, bottom_z, bx1-bx0, by1-by0, bottom_t],
              bottom: true, contact_z: rail_z
            } if bx1-bx0 > 0.1.mm && by1-by0 > 0.1.mm
          else
            parts << { name: "TAM_DAY#{tag}", box: [bx0, by0, bottom_z, bx1-bx0, by1-by0, bottom_t], bottom: true, contact_z: rail_z }
          end
        end
        parts
      end

      def box_points(x, y, z, width, depth, height)
        box_points_at(@origin, x, y, z, width, depth, height)
      end

      def box_points_at(origin, x, y, z, width, depth, height)
        p0 = origin.offset(@axis_u, x).offset(@depth_axis, y).offset(@axis_v, z)
        p1 = origin.offset(@axis_u, x + width).offset(@depth_axis, y).offset(@axis_v, z)
        p2 = origin.offset(@axis_u, x + width).offset(@depth_axis, y + depth).offset(@axis_v, z)
        p3 = origin.offset(@axis_u, x).offset(@depth_axis, y + depth).offset(@axis_v, z)
        [p0,p1,p2,p3,p0.offset(@axis_v,height),p1.offset(@axis_v,height),p2.offset(@axis_v,height),p3.offset(@axis_v,height)]
      end

      def local_point(x, y, z, depth_axis = @depth_axis)
        point = @origin.offset(@axis_u, x)
        point = point.offset(depth_axis, y)
        point.offset(@axis_v, z)
      end

      def box_faces(p)
        [[p[0],p[1],p[2],p[3]],[p[4],p[7],p[6],p[5]],[p[0],p[4],p[5],p[1]],[p[1],p[5],p[6],p[2]],[p[2],p[6],p[7],p[3]],[p[3],p[7],p[4],p[0]]]
      end

      def box_lines(p)
        [[0,1],[1,2],[2,3],[3,0],[4,5],[5,6],[6,7],[7,4],[0,4],[1,5],[2,6],[3,7]].flat_map { |a,b| [p[a],p[b]] }
      end

      def contact_surfaces(parts)
        contact_profiles(parts).map { |profile| profile[:points] }
      end

      def contact_profiles(parts)
        bottoms = parts.select { |part| part[:bottom] }
        rails = parts.reject { |part| part[:bottom] }
        profiles = []
        tolerance = 0.2.mm

        bottoms.each do |bottom|
          bx, by, bz, bw, bd, bh = bottom[:box]
          rails.each do |rail|
            rx, ry, rz, rw, rd, rh = rail[:box]
            x0 = [bx, rx].max; x1 = [bx + bw, rx + rw].min
            y0 = [by, ry].max; y1 = [by + bd, ry + rd].min
            next unless x1 - x0 > tolerance && y1 - y0 > tolerance
            next unless bz <= rz + rh + tolerance && bz + bh >= rz - tolerance

            z0 = bz
            z1 = bz + bh
            name = rail[:name]
            points = nil
            if name.start_with?('THANH_TRAI')
              x = rx + rw
              points = [local_point(x,y0,z0), local_point(x,y1,z0), local_point(x,y1,z1), local_point(x,y0,z1)]
            elsif name.start_with?('THANH_PHAI')
              x = rx
              points = [local_point(x,y0,z0), local_point(x,y0,z1), local_point(x,y1,z1), local_point(x,y1,z0)]
            elsif name.start_with?('THANH_TRUOC')
              y = ry + rd
              points = [local_point(x0,y,z0), local_point(x0,y,z1), local_point(x1,y,z1), local_point(x1,y,z0)]
            elsif name.start_with?('THANH_SAU')
              y = ry
              points = [local_point(x0,y,z0), local_point(x1,y,z0), local_point(x1,y,z1), local_point(x0,y,z1)]
            end
            profiles << { rail_name: name, points: points } if points
          end
        end

        # DAY LOT: danh dau moi cap tam thanh co mat tiep xuc thuc te,
        # khong chi tiep dien giua day va 4 thanh. Dung giao nhau bounds
        # theo tung truc va chi tao mat khi dien tich tiep xuc > tolerance.
        rails.each_with_index do |a, index|
          ax, ay, az, aw, ad, ah = a[:box]
          rails[(index + 1)..-1].to_a.each do |b|
            bx, by, bz, bw, bd, bh = b[:box]
            points = nil
            # Mat tiep xuc phap tu truc X.
            y0, y1 = [ay, by].max, [ay + ad, by + bd].min
            z0, z1 = [az, bz].max, [az + ah, bz + bh].min
            if y1 - y0 > tolerance && z1 - z0 > tolerance
              if (ax + aw - bx).abs <= tolerance
                x = (ax + aw + bx) * 0.5
                points = [local_point(x,y0,z0), local_point(x,y1,z0), local_point(x,y1,z1), local_point(x,y0,z1)]
              elsif (bx + bw - ax).abs <= tolerance
                x = (bx + bw + ax) * 0.5
                points = [local_point(x,y0,z0), local_point(x,y0,z1), local_point(x,y1,z1), local_point(x,y1,z0)]
              end
            end
            # Mat tiep xuc phap tu truc Y.
            unless points
              x0, x1 = [ax, bx].max, [ax + aw, bx + bw].min
              z0, z1 = [az, bz].max, [az + ah, bz + bh].min
              if x1 - x0 > tolerance && z1 - z0 > tolerance
                if (ay + ad - by).abs <= tolerance
                  y = (ay + ad + by) * 0.5
                  points = [local_point(x0,y,z0), local_point(x0,y,z1), local_point(x1,y,z1), local_point(x1,y,z0)]
                elsif (by + bd - ay).abs <= tolerance
                  y = (by + bd + ay) * 0.5
                  points = [local_point(x0,y,z0), local_point(x1,y,z0), local_point(x1,y,z1), local_point(x0,y,z1)]
                end
              end
            end
            # Mat tiep xuc tren/duoi (vi du thanh ngang cham thanh dung).
            unless points
              x0, x1 = [ax, bx].max, [ax + aw, bx + bw].min
              y0, y1 = [ay, by].max, [ay + ad, by + bd].min
              if x1 - x0 > tolerance && y1 - y0 > tolerance
                if (az + ah - bz).abs <= tolerance
                  z = (az + ah + bz) * 0.5
                  points = [local_point(x0,y0,z), local_point(x1,y0,z), local_point(x1,y1,z), local_point(x0,y1,z)]
                elsif (bz + bh - az).abs <= tolerance
                  z = (bz + bh + az) * 0.5
                  points = [local_point(x0,y0,z), local_point(x0,y1,z), local_point(x1,y1,z), local_point(x1,y0,z)]
                end
              end
            end
            profiles << { rail_name: a[:name], other_name: b[:name], points: points } if points
          end
        end
        profiles
      end

      def add_contact_profiles(parts, created_groups, _parent)
        return unless @options['back_type'] == 'inset' || (@options['bottom_mode'] == 'custom' && @options['mark_contact'])

        model = Sketchup.active_model
        untagged = model.layers[0]
        thickness_mm = @options['bottom_thickness'].to_f
        bottom_pair = created_groups.find { |name, group| name.start_with?('TAM_DAY') && group && group.valid? }
        bottom_group = bottom_pair && bottom_pair[1]
        raise 'Không tìm thấy Group tấm đáy để liên kết tiếp diện ABF.' unless bottom_group

        marked_pairs = 0
        contact_profiles(parts).each do |profile|
          board = created_groups[profile[:rail_name]]
          other_group = profile[:other_name] ? created_groups[profile[:other_name]] : bottom_group
          next unless board && board.valid? && other_group && other_group.valid?
          points = profile[:points]
          next unless points && points.length >= 4

          host_face = board.entities.grep(Sketchup::Face).select do |candidate|
            next false unless candidate && candidate.valid?
            plane = candidate.plane
            next false unless plane
            points.all? { |point| point.distance_to_plane(plane).abs <= 0.2.mm } &&
              points.all? { |point| candidate.valid? && candidate.classify_point(point) != Sketchup::Face::PointOutside }
          end.min_by(&:area)
          next unless host_face

          # Luu tiep dien tren Edge that cua tam; khong tao Face/Group gia.
          edges = points.each_with_index.map do |point, index|
            nxt = points[(index + 1) % points.length]
            edge = board.entities.add_line(point, nxt)
            raise "Không tạo được cạnh tiếp diện ABF cho #{profile[:rail_name]}." unless edge && edge.valid?
            edge.find_faces
            edge
          end
          unless edges.all? { |edge| edge.valid? && edge.faces.length == 2 }
            raise "Tiếp diện ABF của #{profile[:rail_name]} chưa nằm trên topology mặt tấm (cần cạnh có 2 Face)."
          end

          edges.each do |edge|
            edge.layer = untagged if untagged
            edge.hidden = false
            edge.soft = false
            edge.smooth = false
            edge.set_attribute('ABF', 'is-cutting-lines', true)
            edge.set_attribute('ABF', 'is-intersect', true)
            edge.set_attribute('ABF', 'intersect-group-b-id', other_group.entityID)
            edge.set_attribute('ABF', 'intersect-offset', 0.0)
            edge.set_attribute('ABF', 'contact-board-a', profile[:rail_name].to_s)
            edge.set_attribute('ABF', 'contact-board-b', profile[:other_name].to_s.empty? ? 'TAM_DAY' : profile[:other_name].to_s)
            edge.set_attribute('ABF', 'setting-name', 'tiếp diện giao nhau ngăn kéo')
          end

          host_face.set_attribute('ABF', 'is-cnced-face', true)
          board.set_attribute('ABF', 'is-board', true)
          board.set_attribute('ABF', 'ranham_nk', true)
          board.set_attribute('ABF', 'ranham_nk_do_day_mm', thickness_mm)
          board.set_attribute('TRẦN TUẤN NỘI THẤT', 'co_tiep_dien_tam_day', true)
          board.set_attribute('TRẦN TUẤN NỘI THẤT', 'do_day_tiep_dien_mm', thickness_mm)
          other_group.set_attribute('ABF', 'is-board', true)
          other_group.set_attribute('ABF', 'has-contact-interface', true)
          marked_pairs += 1
        end
        raise 'Không tìm thấy tiếp diện ABF hợp lệ giữa các tấm. Kiểm tra lại vị trí tiếp xúc của các thanh.' if marked_pairs.zero?
      end

      def add_panel(parent, part)
        x, y, z, width, depth, height = part[:box]
        child = parent.entities.add_group

        if part[:bottom]
          # DAY PHU: dung cung cach tao mat va pushpull nhu 4 thanh.
          # Mat day bat dau tai z = rail_z - bottom_t, pushpull len +height,
          # nen mat tren ket thuc dung tai rail_z va tiep xuc mat duoi 4 thanh.
          # Khong pushpull am tu mat tren de tranh loi mat/face trong SketchUp.
          if part[:polygon]
            outline = part[:polygon].map { |px, py| local_point(px, py, z) }
            face = child.entities.add_face(outline)
          else
            points = box_points(x, y, z, width, depth, height)
            face = child.entities.add_face(points[0], points[1], points[2], points[3])
          end
          raise "Không tạo được mặt đáy #{part[:name]}." unless face && face.valid?
          face.reverse! if face.normal.dot(@axis_v) < 0
          face.pushpull(height)
        else
          points = box_points(x, y, z, width, depth, height)
          face = child.entities.add_face(points[0], points[1], points[2], points[3])
          raise "Không tạo được #{part[:name]}." unless face && face.valid?
          face.reverse! if face.normal.dot(@axis_v) < 0
          face.pushpull(height)
        end

        child.name = part[:name]
        child.set_attribute('ABF', 'is-board', true)
        child.set_attribute('TRẦN TUẤN NỘI THẤT', 'chi_tiet', part[:name])
        child
      end

      def create_drawers
        model = Sketchup.active_model
        model.start_operation('TRẦN TUẤN - Vẽ Ngăn Kéo', true)
        parts = preview_parts
        raise 'Khoang quá nhỏ hoặc cần hơn 50 ngăn; hãy chỉnh thông số.' if parts.empty?
        quantity = @actual_quantity
        # Gom toàn bộ các ngăn kéo vào một Group cha duy nhất.
        drawer_collection = model.active_entities.add_group
        drawer_collection.name = 'CUM_NGAN_KEO'
        drawer_collection.set_attribute('TRẦN TUẤN NỘI THẤT', 'loai', 'CUM_NGAN_KEO')
        drawer_collection.set_attribute('TRẦN TUẤN NỘI THẤT', 'so_luong', quantity)
        quantity.times do |index|
          # Mỗi ngăn kéo là Group con bên trong Group cha.
          parent = drawer_collection.entities.add_group
          suffix = quantity == 1 ? '' : format('_%02d', index + 1)
          parent.name = "NGAN_KEO#{suffix}"
          selected = parts.select do |part|
            name = part[:name]
            if name == 'CHAN_TREN'
              index.zero?
            elsif name.start_with?('XA_GIUA_HAI_NGAN_KEO_')
              # Xà giữa được tạo cho cặp ngăn kéo index và index + 1.
              # Gắn xà vào cụm ngăn kéo phía dưới để hình học thật trùng với preview.
              name == format('XA_GIUA_HAI_NGAN_KEO_%02d', index + 1)
            else
              name.end_with?(suffix)
            end
          end
          created_groups = {}
          selected.each { |part| created_groups[part[:name]] = add_panel(parent, part) }
          add_contact_profiles(selected, created_groups, parent)
          parent.set_attribute('TRẦN TUẤN NỘI THẤT', 'stt', index + 1) if quantity > 1
          parent.set_attribute('TRẦN TUẤN NỘI THẤT', 'loai', 'NGAN_KEO')
        end
        model.commit_operation
      rescue StandardError => error
        model.abort_operation if model
        UI.messagebox("Lỗi tạo ngăn kéo:\n#{error.message}")
      end

      def status
        Sketchup.status_text = case @state
        when 0
          if @auto_hover_ready && valid_front?
            "ĐÃ NHẬN DIỆN KHOANG | Rộng #{(@span_u.to_f / 1.mm).round(1)} × Cao #{(@span_v.to_f / 1.mm).round(1)} × Sâu #{(@depth_length.to_f / 1.mm).round(1)} mm | Nguồn nhận diện: #{@auto_container ? @auto_container.name : 'các tấm Group/Component cùng cấp'} | Click tạo · rê sang khoang khác để đổi preview."
          else
            'VẼ NGĂN KÉO: Rê chuột vào mặt tấm hoặc khoảng trống trong khoang tủ (hỗ trợ cả các tấm Group/Component riêng cùng cấp). Khung xanh là vùng lòng được nhận diện; click để tạo, ESC thoát.'
          end
        when 1
          @manual_mode ? 'BẮT 3 ĐIỂM: Click P2 xác định chiều ngang.' : 'Click P2 trên mặt tủ để khóa vùng và xem preview.'
        when 2
          'BẮT 3 ĐIỂM: Click P3 xác định chiều cao và mặt phẳng ngăn kéo.'
        else
          "TAB mở cài đặt | Click tạo ngăn kéo | ESC vẽ lại. #{@recognition_result && @recognition_result[:label]}"
        end
      end
    end
  end
end
