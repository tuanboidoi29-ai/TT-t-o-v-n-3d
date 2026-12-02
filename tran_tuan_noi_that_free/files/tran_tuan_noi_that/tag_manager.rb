# encoding: UTF-8
# GẮN TAGS - quản lý Tags cho Group/Component và cấu kiện.
module TranTuanNoiThat
  module TagManager
    extend self

    def show
      if @dialog && @dialog.visible?
        @dialog.bring_to_front
        refresh
        return
      end
      @dialog = UI::HtmlDialog.new(dialog_title: 'GẮN TAGS - TRẦN TUẤN',
        preferences_key: 'TT.TagManager', width: 760, height: 650,
        min_width: 620, min_height: 500, resizable: true, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.set_html(html)
      @dialog.add_action_callback('refresh') { |_ctx| refresh }
      @dialog.add_action_callback('scan_model') do |_ctx|
        refresh
        @dialog.execute_script("showMessage(#{"Đã quét toàn bộ mô hình: #{@scan_count || 0} Group/Component.".to_json}, false)")
      end
      @dialog.add_action_callback('apply_all') do |_ctx, tag_name|
        begin
          apply_to_all(tag_name.to_s)
          refresh
        rescue StandardError => e
          @dialog.execute_script("showMessage(#{e.message.to_s.to_json}, true)") if @dialog
        end
      end
      @dialog.add_action_callback('apply_tag') do |_ctx, tag_name, recursive|
        begin
          apply_tag(tag_name.to_s, recursive == true || recursive.to_s == 'true')
          refresh
        rescue StandardError => e
          @dialog.execute_script("showMessage(#{e.message.to_s.to_json}, true)") if @dialog
        end
      end
      @dialog.add_action_callback('create_tag') do |_ctx, tag_name|
        begin
          name = normalize_tag_name(tag_name)
          model = Sketchup.active_model
          model.start_operation('Tạo Tag', true)
          tag = model.layers[name] || model.layers.add(name)
          model.commit_operation
          refresh
          @dialog.execute_script("showMessage('Đã tạo Tag: ' + #{name.to_json}, false)")
        rescue StandardError => e
          model.abort_operation if model && model.active_operation?
          @dialog.execute_script("showMessage(#{e.message.to_s.to_json}, true)") if @dialog
        end
      end
      @dialog.add_action_callback('select_tag') do |_ctx, tag_name|
        model = Sketchup.active_model
        tag = model.layers[tag_name.to_s]
        model.selection.clear
        if tag
          model.entities.each do |entity|
            model.selection.add(entity) if (entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)) && entity.layer == tag
          end
        end
        refresh
      end
      @dialog.show
      refresh
    end

    def normalize_tag_name(value)
      name = value.to_s.strip
      raise 'Tên Tag không được để trống.' if name.empty?
      raise 'Tên Tag không được chứa ký tự xuống dòng.' if name.match?(/[\r\n]/)
      name
    end

    def apply_tag(tag_name, recursive=false)
      name = normalize_tag_name(tag_name)
      model = Sketchup.active_model
      selected = model.selection.to_a.select { |e| e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) }
      raise 'Hãy chọn ít nhất một Group hoặc Component trước khi gắn Tag.' if selected.empty?
      model.start_operation('Gắn Tag: ' + name, true)
      tag = model.layers[name] || model.layers.add(name)
      count = 0
      selected.each do |instance|
        instance.layer = tag
        count += 1
        apply_nested(instance.definition.entities, tag) if recursive
      end
      model.commit_operation
      @last_message = "Đã gắn Tag #{name} cho #{count} đối tượng#{recursive ? ' và cấu kiện bên trong' : ''}."
    rescue StandardError
      model.abort_operation if model && model.active_operation?
      raise
    end

    def apply_nested(entities, tag)
      entities.each do |entity|
        next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
        entity.layer = tag
        apply_nested(entity.definition.entities, tag)
      end
    end

    def refresh
      return unless @dialog
      model = Sketchup.active_model
      all_instances = collect_instances(model.entities)
      @scan_count = all_instances.length
      tags = model.layers.map { |tag| {name: tag.name, count: all_instances.count { |e| e.layer == tag }} }
      selected = model.selection.count { |e| e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) }
      payload = {tags: tags, selected: selected, scanned: @scan_count, message: @last_message.to_s}
      @dialog.execute_script("renderData(#{payload.to_json})")
    rescue StandardError => e
      puts "[TT TagManager] #{e.class}: #{e.message}"
    end

    # Quét đệ quy toàn bộ cây Entities, bao gồm Group/Component lồng nhiều cấp.
    # visited ngăn lặp định nghĩa Component dùng lại ở nhiều vị trí.
    def collect_instances(entities, result=[], visited={})
      entities.each do |entity|
        next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
        result << entity
        definition = entity.definition
        key = definition.object_id
        next if visited[key]
        visited[key] = true
        collect_instances(definition.entities, result, visited)
      end
      result
    end

    def apply_to_all(tag_name)
      name = normalize_tag_name(tag_name)
      model = Sketchup.active_model
      instances = collect_instances(model.entities)
      raise 'Không tìm thấy Group/Component nào trong mô hình.' if instances.empty?
      model.start_operation('Gắn Tag toàn bộ mô hình: ' + name, true)
      tag = model.layers[name] || model.layers.add(name)
      instances.each { |instance| instance.layer = tag }
      model.commit_operation
      @last_message = "Đã quét và gắn Tag #{name} cho #{instances.length} Group/Component trong toàn mô hình."
    rescue StandardError
      model.abort_operation if model && model.active_operation?
      raise
    end

    def html
      <<~HTML
      <!doctype html><html lang="vi"><meta charset="utf-8"><style>
      *{box-sizing:border-box}body{margin:0;background:#edf2f7;color:#172334;font:14px Arial}
      header{background:linear-gradient(110deg,#102e4c,#176b83);color:white;padding:18px 20px}
      h2{margin:0 0 5px;font-size:21px}.sub{opacity:.85}
      main{padding:16px;display:grid;gap:13px}.card{background:white;border:1px solid #d4dde7;border-radius:10px;padding:14px}
      .row{display:flex;gap:8px;align-items:center}input{flex:1;min-width:0;padding:11px;border:1px solid #cbd5e1;border-radius:7px;font-size:14px}
      button{border:0;border-radius:7px;padding:11px 14px;background:#176b83;color:white;font-weight:bold;cursor:pointer}
      button.primary{background:#16834d}button.secondary{background:#475569}
      .muted{color:#64748b;font-size:12px;line-height:1.5}.taglist{max-height:285px;overflow:auto}
      .tag{display:flex;justify-content:space-between;align-items:center;border-bottom:1px solid #e2e8f0;padding:9px 2px;gap:10px}
      .tag:last-child{border:0}.tag button{padding:7px 10px;font-size:12px}
      .pill{background:#e8f1f5;color:#176b83;padding:4px 8px;border-radius:20px;font-size:11px}
      label{display:flex;gap:8px;align-items:center;margin-top:12px}.msg{min-height:20px;color:#16834d;font-size:12px}
      .error{color:#b42318}
      </style><header><h2>GẮN TAGS</h2><div class="sub">Gắn và quản lý Tags cho Group, Component và cấu kiện trong mô hình SketchUp</div></header>
      <main>
        <section class="card"><b>GẮN TAG CHO ĐỐI TƯỢNG ĐANG CHỌN</b>
          <p class="muted">Chọn một hoặc nhiều Group/Component trong mô hình trước, sau đó nhập tên Tag hoặc chọn Tag có sẵn.</p>
          <div class="row"><input id="tagName" placeholder="Ví dụ: ABF_HOI_TU, ABF_DAY, ABF_HAU"><button class="primary" onclick="applyTag()">GẮN TAG</button></div>
          <label><input id="recursive" type="checkbox"> Gắn cùng Tag cho các Group/Component lồng bên trong</label>
          <div class="row" style="margin-top:10px"><button class="secondary" onclick="createTag()">TẠO TAG MỚI</button><button class="secondary" onclick="scanModel()">QUÉT TOÀN BỘ</button></div>
          <div class="row" style="margin-top:8px"><button class="primary" onclick="applyAll()">GẮN TAG TOÀN BỘ MÔ HÌNH</button><button class="secondary" onclick="refresh()">LÀM MỚI</button></div>
          <div id="msg" class="msg"></div>
        </section>
        <section class="card"><div class="row" style="justify-content:space-between"><b>DANH SÁCH TAGS TRONG MÔ HÌNH</b><span id="selected" class="pill">0 đối tượng được chọn</span></div>
          <div id="tags" class="taglist muted" style="margin-top:10px">Đang tải Tags...</div>
        </section>
        <div class="muted">Quy ước gợi ý: dùng tiền tố ABF_ cho cấu kiện sản xuất. Gắn Tag lên Group/Component, không gắn trực tiếp lên cạnh hoặc mặt rời để tránh lỗi hiển thị và quản lý mô hình.</div>
      </main>
      <script>
      const $=id=>document.getElementById(id);
      function showMessage(t,bad){$('msg').textContent=t;$('msg').className=bad?'msg error':'msg'}
      function refresh(){sketchup.refresh()}
      function scanModel(){sketchup.scan_model()}
      function applyAll(){const n=$('tagName').value.trim();if(!n){showMessage('Nhập tên Tag trước khi gắn cho toàn bộ mô hình.',true);return}if(confirm('Gắn Tag '+n+' cho tất cả Group/Component trong mô hình, kể cả cấu kiện lồng nhau?'))sketchup.apply_all(n)}
      function applyTag(){const n=$('tagName').value.trim();if(!n){showMessage('Nhập tên Tag hoặc chọn Tag trong danh sách.',true);return}sketchup.apply_tag(n,$('recursive').checked)}
      function createTag(){const n=$('tagName').value.trim();if(!n){showMessage('Nhập tên Tag cần tạo.',true);return}sketchup.create_tag(n)}
      function renderData(data){
        $('selected').textContent=data.selected+' chọn · '+(data.scanned||0)+' đối tượng đã quét';
        const list=data.tags||[];
        $('tags').innerHTML=list.length?list.map(t=>'<div class="tag"><span>'+escapeHtml(t.name)+' <span class="pill">'+t.count+' đối tượng</span></span><button onclick="chooseTag(\''+escapeAttr(t.name)+'\')">Chọn</button></div>').join(''):'Chưa có Tag nào trong mô hình.';
        if(data.message)showMessage(data.message,false);
      }
      function chooseTag(n){$('tagName').value=n;sketchup.apply_tag(n,$('recursive').checked)}
      function escapeHtml(s){return String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))}
      function escapeAttr(s){return String(s).replace(/\\/g,'\\\\').replace(/'/g,"\\'")}
      </script></html>
      HTML
    end
  end
end
