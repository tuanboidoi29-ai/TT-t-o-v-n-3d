# encoding: UTF-8
require 'json'
require 'fileutils'

module TranTuanNoiThat
  module ColorFill
    extend self
    def data_path
      dir = File.join(ROOT, 'data')
      FileUtils.mkdir_p(dir)
      File.join(dir, 'color_library.json')
    end

    def defaults
      [
        {'name'=>'Trắng sứ','code'=>'TT-WH01','hex'=>'#F4F2EA','group'=>'Trung tính'},
        {'name'=>'Kem nhạt','code'=>'TT-CR02','hex'=>'#E8DDC8','group'=>'Trung tính'},
        {'name'=>'Xám ghi','code'=>'TT-GY03','hex'=>'#85898C','group'=>'Trung tính'},
        {'name'=>'Đen than','code'=>'TT-BK04','hex'=>'#292B2D','group'=>'Trung tính'},
        {'name'=>'Nâu óc chó','code'=>'TT-WN05','hex'=>'#684832','group'=>'Vân gỗ'},
        {'name'=>'Xanh olive','code'=>'TT-GN06','hex'=>'#73765A','group'=>'Màu đơn sắc'}
      ]
    end

    def load_colors
      return defaults unless File.file?(data_path)
      data = JSON.parse(File.read(data_path, encoding: 'UTF-8'))
      data.is_a?(Array) ? data.select { |x| x.is_a?(Hash) && x['hex'].to_s.match?(/\\A#[0-9a-fA-F]{6}\\z/) } : defaults
    rescue StandardError => e
      puts "[TT ColorFill] #{e.class}: #{e.message}"
      defaults
    end

    def save_colors(colors)
      clean = Array(colors).first(2000).filter_map do |c|
        next unless c.is_a?(Hash)
        hex = c['hex'].to_s.upcase
        next unless hex.match?(/\\A#[0-9A-F]{6}\\z/)
        {'name'=>c['name'].to_s[0,100], 'code'=>c['code'].to_s[0,80], 'hex'=>hex, 'group'=>c['group'].to_s[0,80]}
      end
      tmp = data_path + '.tmp'
      File.write(tmp, JSON.pretty_generate(clean), mode: 'w:UTF-8')
      FileUtils.mv(tmp, data_path, force: true)
      true
    end

    def material_for(color)
      hex = color['hex'].to_s
      raise 'Mã màu phải có dạng #RRGGBB.' unless hex.match?(/\\A#[0-9a-fA-F]{6}\\z/)
      rgb = hex[1..-1].scan(/../).map { |v| v.to_i(16) }
      name = [color['code'].to_s, color['name'].to_s].reject(&:empty?).join(' - ')
      materials = Sketchup.active_model.materials
      material = materials[name.empty? ? "TT_COLOR_#{hex}" : name]
      material ||= materials.add(name.empty? ? "TT_COLOR_#{hex}" : name)
      material.color = Sketchup::Color.new(*rgb)
      material
    end

    class PaintTool
      def initialize(color)
        @color = color
      end
      def activate
        Sketchup.status_text = "ĐỔ MÀU: #{@color['name']} (#{@color['hex']}) · Nhấp vào mặt hoặc đối tượng · ESC để thoát"
      end
      def onMouseMove(_flags, x, y, view)
        @x, @y = x, y
        view.invalidate
      end
      def draw(view)
        return unless @x && @y
        view.draw_text([@x + 14, @y + 14, 0], "Đổ màu: #{@color['name']}")
      rescue StandardError
        nil
      end
      def onLButtonDown(_flags, x, y, view)
        ph = view.pick_helper
        ph.do_pick(x, y)
        path = ph.path_at(0)
        target = path && (path.find { |e| e.is_a?(Sketchup::Face) } || path.reverse.find { |e| e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) })
        unless target
          UI.beep
          return
        end
        model = Sketchup.active_model
        material = ColorFill.material_for(@color)
        model.start_operation('TRẦN TUẤN - Đổ màu', true)
        if target.is_a?(Sketchup::Face)
          target.material = material
        else
          target.material = material
        end
        model.commit_operation
        Sketchup.status_text = "Đã đổ màu #{@color['name']}. Nhấp tiếp để tô đối tượng khác; ESC để kết thúc."
      rescue StandardError => e
        model.abort_operation if model
        UI.messagebox("Không đổ màu được: #{e.class}: #{e.message}")
      end
      def onKeyDown(key, _repeat, _flags, _view)
        Sketchup.active_model.select_tool(nil) if key == 27
      end
    end

    def paint(color)
      Sketchup.active_model.select_tool(PaintTool.new(color))
    end

    def show
      if @dialog && @dialog.visible?
        @dialog.bring_to_front
        return true
      end
      @dialog = UI::HtmlDialog.new(dialog_title: 'ĐỔ MÀU - THƯ VIỆN MÃ MÀU',
        preferences_key: 'TranTuanNoiThat.ColorFill', scrollable: true, resizable: true,
        width: 760, height: 650, min_width: 560, min_height: 440,
        style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.set_html(html)
      @dialog.add_action_callback('load_colors') { |_c| @dialog.execute_script("window.TTColors.receive(#{JSON.generate(load_colors).gsub('</','<\\/')})") }
      @dialog.add_action_callback('save_colors') do |_c, payload|
        begin
          save_colors(JSON.parse(payload.to_s))
          @dialog.execute_script('window.TTColors.saved(true)')
        rescue StandardError => e
          @dialog.execute_script("window.TTColors.saved(false, #{e.message.to_s.to_json})")
        end
      end
      @dialog.add_action_callback('paint_color') do |_c, index|
        color = load_colors[index.to_i]
        if color
          @dialog.close
          UI.start_timer(0, false) { paint(color) }
        end
      end
      @dialog.set_on_closed { @dialog = nil }
      @dialog.show
      true
    rescue StandardError => e
      UI.messagebox("Không mở được ĐỔ MÀU: #{e.class}: #{e.message}")
      false
    end

    def html
      <<~HTML
      <!doctype html><html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
      <style>
      *{box-sizing:border-box}body{margin:0;background:#f2f5f8;color:#243447;font:13px Segoe UI,Arial}header{padding:15px 18px;background:#203b55;color:white}h2{margin:0 0 4px;font-size:19px}.sub{opacity:.8}.wrap{padding:14px}.tools{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:12px}.btn{border:0;border-radius:7px;padding:9px 12px;background:#24435f;color:#fff;cursor:pointer}.light{background:#e1e8ef;color:#203b55}.green{background:#16794b}.fields{display:grid;grid-template-columns:2fr 1fr 1fr 110px;gap:8px;background:#fff;padding:12px;border-radius:9px;margin-bottom:12px}input{width:100%;padding:9px;border:1px solid #cbd5df;border-radius:6px}.colors{display:grid;grid-template-columns:repeat(auto-fill,minmax(135px,1fr));gap:9px}.swatch{background:white;border:1px solid #dce3ea;border-radius:8px;padding:8px;cursor:pointer;text-align:left}.chip{height:65px;border-radius:6px;border:1px solid #0001;margin-bottom:7px}.nm{font-weight:700}.meta{font-size:11px;color:#68788a;margin-top:3px}.msg{margin:9px 0;color:#16794b;min-height:18px}
      </style></head><body><header><h2>ĐỔ MÀU · THƯ VIỆN MÃ MÀU</h2><div class="sub">Nạp mã màu · Chọn màu · Nhấp trực tiếp lên mặt hoặc đối tượng trong SketchUp</div></header>
      <main class="wrap"><div class="tools"><button class="btn" onclick="addColor()">＋ Thêm màu</button><button class="btn light" onclick="document.getElementById('file').click()">Nạp CSV / JSON</button><input id="file" type="file" accept=".csv,.json" hidden onchange="importFile(event)"><button class="btn light" onclick="exportJson()">Xuất thư viện</button><button class="btn green" onclick="save()">Lưu thư viện</button></div>
      <section class="fields"><div><label>Tìm mã / tên màu</label><input id="q" placeholder="Nhập mã màu..." oninput="render()"></div><div><label>Tên màu</label><input id="name" placeholder="Tên màu"></div><div><label>Mã màu</label><input id="code" placeholder="AC 333"></div><div><label>HEX</label><input id="hex" type="color" value="#aabbcc"></div></section>
      <div id="msg" class="msg"></div><div id="colors" class="colors"></div></main>
      <script>
      var colors=[];
      window.TTColors={receive:function(x){colors=x||[];render()},saved:function(ok,err){document.getElementById('msg').textContent=ok?'Đã lưu thư viện màu.':('Lỗi lưu: '+err)}};
      function render(){var q=document.getElementById('q').value.toLowerCase();document.getElementById('colors').innerHTML=colors.map(function(c,i){return {c:c,i:i}}).filter(function(x){return (x.c.name+' '+x.c.code+' '+x.c.group).toLowerCase().includes(q)}).map(function(x){var c=x.c;return '<button class="swatch" onclick="paint('+x.i+')"><div class="chip" style="background:'+c.hex+'"></div><div class="nm">'+esc(c.name)+'</div><div class="meta">'+esc(c.code)+' · '+c.hex+'</div><div class="meta">'+esc(c.group)+'</div></button>'}).join('')}
      function esc(s){return String(s||'').replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
      function addColor(){var n=document.getElementById('name').value.trim(),c=document.getElementById('code').value.trim(),h=document.getElementById('hex').value;if(!n&&!c){alert('Nhập tên hoặc mã màu');return}colors.push({name:n,code:c,hex:h,group:'Màu tự tạo'});render()}
      function paint(i){if(window.sketchup)window.sketchup.paint_color(String(i))}
      function save(){if(window.sketchup)window.sketchup.save_colors(JSON.stringify(colors))}
      function exportJson(){var a=document.createElement('a');a.href=URL.createObjectURL(new Blob([JSON.stringify(colors,null,2)],{type:'application/json'}));a.download='thu-vien-ma-mau.json';a.click();URL.revokeObjectURL(a.href)}
      function importFile(e){var f=e.target.files[0];if(!f)return;var r=new FileReader();r.onload=function(){try{var t=r.result;if(f.name.toLowerCase().endsWith('.json')){var d=JSON.parse(t);colors=colors.concat(Array.isArray(d)?d:[])}else{var rows=t.replace(/^\uFEFF/,'').split(/\r?\n/).filter(Boolean);rows.slice(1).forEach(function(line){var a=line.split(',');colors.push({name:a[0]||'',code:a[1]||'',hex:a[2]||'#FFFFFF',group:a[3]||'Nhập CSV'})})}render();document.getElementById('msg').textContent='Đã nạp dữ liệu vào danh sách. Nhấn Lưu thư viện để ghi lại.'}catch(err){alert('Không đọc được file: '+err.message)}};r.readAsText(f,'UTF-8')}
      render();
      </script></body></html>
      HTML
    end
  end
end
