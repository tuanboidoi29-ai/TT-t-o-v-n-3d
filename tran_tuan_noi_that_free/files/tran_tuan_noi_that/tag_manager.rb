# encoding: UTF-8
# GẮN TAGS - quản lý Tag cho Group/Component, hỗ trợ cấu trúc lồng nhiều cấp.
module TranTuanNoiThat
  module TagManager
    extend self

    def show
      if @dialog && @dialog.visible?
        @dialog.bring_to_front
        refresh
        return
      end
      @dialog = UI::HtmlDialog.new(
        dialog_title: 'GẮN TAGS - TRẦN TUẤN',
        preferences_key: 'TT.TagManager.v3',
        width: 760, height: 650, min_width: 620, min_height: 500,
        resizable: true, style: UI::HtmlDialog::STYLE_DIALOG
      )
      @dialog.set_html(html)
      @dialog.add_action_callback('refresh') { |_ctx| refresh }
      @dialog.add_action_callback('scan_model') do |_ctx|
        refresh
        notify("Đã quét #{@scan_count || 0} Group/Component.", false)
      end
      @dialog.add_action_callback('create_tag') { |_ctx, name| safely('Tạo Tag') { create_tag(name) } }
      @dialog.add_action_callback('apply_tag') do |_ctx, name, recursive|
        safely('Gắn Tag') { apply_selected(name, truthy?(recursive)) }
      end
      @dialog.add_action_callback('apply_all') { |_ctx, name| safely('Gắn Tag toàn mô hình') { apply_all(name) } }
      @dialog.add_action_callback('select_tag') { |_ctx, name| safely('Chọn theo Tag') { select_tag(name) } }
      @dialog.add_action_callback('delete_tag') { |_ctx, name| safely('Xóa Tag') { delete_tag(name) } }
      @dialog.add_action_callback('delete_all_tags') { |_ctx| safely('Xóa tất cả Tag') { delete_all_tags } }
      @dialog.add_action_callback('set_tag_color') { |_ctx, name, hex| safely('Đổi màu Tag') { set_tag_color(name, hex) } }
      @dialog.add_action_callback('toggle_tag_visibility') { |_ctx, name, visible| safely('Ẩn/hiện Tag') { toggle_tag_visibility(name, truthy?(visible)) } }
      @dialog.show
      refresh
    rescue StandardError, ScriptError => e
      puts "[TT TagManager show] #{e.class}: #{e.message}"
      UI.messagebox("Không mở được GẮN TAGS: #{e.class}: #{e.message}")
    end

    def truthy?(value)
      value == true || value.to_s.downcase == 'true'
    end

    def notify(message, error=false)
      return unless @dialog
      @dialog.execute_script("showMessage(#{message.to_s.to_json}, #{error ? 'true' : 'false'})")
    rescue StandardError => e
      puts "[TT TagManager notify] #{e.class}: #{e.message}"
    end

    def safely(label)
      yield
      refresh
      notify(@last_message || "#{label}: hoàn tất.", false)
    rescue StandardError, ScriptError => e
      refresh
      notify("#{label} thất bại: #{e.class}: #{e.message}", true)
      puts "[TT TagManager #{label}] #{e.class}: #{e.message}"
    end

    def normalize_name(value)
      name = value.to_s.strip
      raise 'Bạn chưa nhập tên Tag.' if name.empty?
      raise 'Tên Tag không được chứa ký tự xuống dòng.' if name.match?(/\AABF_/i)
      raise 'Không thể tạo Tag có tên Untagged.' if name.casecmp('Untagged').zero?
      # Quy ước ABF: mọi Tag gán cho Group/Component phải có tiền tố ABF_.
      # Tự chuẩn hóa cả khi người dùng nhập tên chưa có tiền tố; không tạo ABF_ABF_.
      name = "ABF_#{name}" unless name.match?(/\\AABF_/i)
      name
    end

    def group_or_component?(entity)
      entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
    end

    # Quan trọng: Group dùng .entities; ComponentInstance dùng .definition.entities.
    def child_entities(instance)
      if instance.is_a?(Sketchup::Group)
        instance.entities
      elsif instance.is_a?(Sketchup::ComponentInstance)
        instance.definition.entities
      else
        nil
      end
    end

    def walk_instances(entities, ancestors=[], &block)
      entities.each do |entity|
        next unless group_or_component?(entity)
        yield entity
        children = child_entities(entity)
        next unless children
        key = entity.is_a?(Sketchup::ComponentInstance) ? entity.definition.object_id : entity.object_id
        next if ancestors.include?(key)
        walk_instances(children, ancestors + [key], &block)
      end
    end

    def collect_instances(entities)
      result = []
      walk_instances(entities) { |instance| result << instance }
      result
    end

    def with_operation(model, title)
      started = false
      model.start_operation(title, true)
      started = true
      result = yield
      model.commit_operation
      started = false
      result
    ensure
      model.abort_operation if started
    end

    def get_or_create_tag(model, name)
      tag = model.layers[name] || model.layers.add(name)
      raise "SketchUp không tạo được Tag '#{name}'." unless tag
      tag
    end

    def create_tag(value)
      model = Sketchup.active_model
      name = normalize_name(value)
      existing = model.layers[name]
      if existing
        @last_message = "Tag '#{name}' đã tồn tại."
        return existing
      end
      with_operation(model, "Tạo Tag #{name}") { model.layers.add(name) }
      tag = model.layers[name]
      raise "Không tạo được Tag '#{name}'." unless tag
      @last_message = "Đã tạo Tag '#{name}'."
      tag
    end

    def apply_nested(instance, tag, ancestors=[])
      children = child_entities(instance)
      return 0 unless children
      key = instance.is_a?(Sketchup::ComponentInstance) ? instance.definition.object_id : instance.object_id
      return 0 if ancestors.include?(key)
      count = 0
      children.each do |child|
        next unless group_or_component?(child)
        child.layer = tag
        count += 1
        count += apply_nested(child, tag, ancestors + [key])
      end
      count
    end

    def apply_selected(value, recursive=false)
      model = Sketchup.active_model
      name = normalize_name(value)
      selected = model.selection.to_a.select { |e| group_or_component?(e) }
      raise 'Chưa chọn Group/Component. Hãy đóng hộp thoại, chọn đối tượng trong SketchUp rồi mở lại GẮN TAGS.' if selected.empty?
      nested_count = 0
      with_operation(model, "Gắn Tag #{name}") do
        tag = get_or_create_tag(model, name)
        selected.each do |instance|
          instance.layer = tag
          nested_count += apply_nested(instance, tag) if recursive
        end
      end
      @last_message = "Đã gắn Tag '#{name}' cho #{selected.length} đối tượng được chọn" +
        (recursive ? " và #{nested_count} Group/Component bên trong." : '.')
      true
    end

    def apply_all(value)
      model = Sketchup.active_model
      name = normalize_name(value)
      instances = collect_instances(model.entities)
      raise 'Không tìm thấy Group/Component nào trong mô hình.' if instances.empty?
      with_operation(model, "Gắn Tag toàn mô hình #{name}") do
        tag = get_or_create_tag(model, name)
        instances.each { |instance| instance.layer = tag }
      end
      @last_message = "Đã gắn Tag '#{name}' cho #{instances.length} Group/Component trong toàn mô hình."
      true
    end




    def toggle_tag_visibility(value, visible)
      model = Sketchup.active_model
      name = value.to_s
      raise 'Không thể ẩn Tag Untagged mặc định.' if name.casecmp('Untagged').zero? && !visible
      tag = model.layers[name]
      raise "Không tìm thấy Tag '#{name}'." unless tag
      with_operation(model, "#{visible ? 'Hiện' : 'Ẩn'} Tag #{name}") do
        tag.visible = visible
      end
      @last_message = "#{visible ? 'Đã hiện' : 'Đã ẩn'} Tag '#{name}'. Các đối tượng gắn Tag này #{visible ? 'được hiển thị' : 'đã bị ẩn'}."
      true
    end

    def set_tag_color(value, hex)
      model = Sketchup.active_model
      name = value.to_s
      raise 'Không thể đổi màu Tag Untagged mặc định.' if name.casecmp('Untagged').zero?
      tag = model.layers[name]
      raise "Không tìm thấy Tag '#{name}'." unless tag
      match = hex.to_s.match(/\A#?([0-9a-fA-F]{6})\z/)
      raise 'Mã màu không hợp lệ.' unless match
      rgb = match[1].scan(/../).map { |part| part.to_i(16) }
      with_operation(model, "Đổi màu Tag #{name}") do
        tag.color = Sketchup::Color.new(*rgb)
        model.rendering_options['DisplayColorByLayer'] = true
      end
      @last_message = "Đã đổi màu Tag '#{name}' và bật hiển thị màu theo Tag."
      true
    end

    def collect_all_entities(entities, result=[], seen_definitions=[])
      entities.each do |entity|
        result << entity
        next unless group_or_component?(entity)
        children = child_entities(entity)
        next unless children
        key = entity.is_a?(Sketchup::ComponentInstance) ? entity.definition.object_id : entity.object_id
        next if seen_definitions.include?(key)
        collect_all_entities(children, result, seen_definitions + [key])
      end
      result
    end

    def delete_tag(value)
      model = Sketchup.active_model
      name = value.to_s
      raise 'Không được xóa Tag Untagged mặc định.' if name.casecmp('Untagged').zero?
      tag = model.layers[name]
      raise "Không tìm thấy Tag '#{name}'." unless tag
      default_tag = model.layers['Untagged']
      raise 'Không tìm thấy Tag Untagged mặc định.' unless default_tag
      moved = 0
      with_operation(model, "Xóa Tag #{name}") do
        collect_all_entities(model.entities).each do |entity|
          next unless entity.respond_to?(:layer) && entity.layer == tag
          entity.layer = default_tag
          moved += 1
        end
        model.layers.remove(tag)
      end
      @last_message = "Đã xóa Tag '#{name}', chuyển #{moved} đối tượng về Untagged."
      true
    end

    def delete_all_tags
      model = Sketchup.active_model
      default_tag = model.layers['Untagged']
      raise 'Không tìm thấy Tag Untagged mặc định.' unless default_tag
      tags = model.layers.to_a.reject { |tag| tag.name.casecmp('Untagged').zero? }
      raise 'Mô hình không có Tag nào để xóa.' if tags.empty?
      moved = 0
      with_operation(model, 'Xóa tất cả Tag') do
        collect_all_entities(model.entities).each do |entity|
          next unless entity.respond_to?(:layer) && entity.layer != default_tag
          entity.layer = default_tag
          moved += 1
        end
        tags.each { |tag| model.layers.remove(tag) }
      end
      @last_message = "Đã xóa #{tags.length} Tag; chuyển #{moved} đối tượng về Untagged. Tag mặc định được giữ lại."
      true
    end

    def select_tag(value)
      model = Sketchup.active_model
      tag = model.layers[value.to_s]
      raise "Không tìm thấy Tag '#{value}'." unless tag
      matches = model.entities.to_a.select { |e| group_or_component?(e) && e.layer == tag }
      model.selection.clear
      model.selection.add(matches) unless matches.empty?
      @last_message = "Đã chọn #{matches.length} Group/Component cấp ngoài có Tag '#{tag.name}'."
      true
    end

    def refresh
      return unless @dialog
      model = Sketchup.active_model
      instances = collect_instances(model.entities)
      @scan_count = instances.length
      tags = model.layers.map { |tag| {name: tag.name, count: instances.count { |e| e.layer == tag }, color: format('#%02x%02x%02x', tag.color.red, tag.color.green, tag.color.blue), visible: tag.visible?} }
      selected = model.selection.count { |e| group_or_component?(e) }
      payload = {tags: tags, selected: selected, scanned: @scan_count, message: @last_message.to_s}
      @dialog.execute_script("renderData(#{payload.to_json})")
    rescue StandardError, ScriptError => e
      puts "[TT TagManager refresh] #{e.class}: #{e.message}"
      notify("Lỗi làm mới danh sách: #{e.class}: #{e.message}", true)
    end

    def html
      <<~HTML
      <!doctype html><html lang="vi"><meta charset="utf-8"><style>
      *{box-sizing:border-box}body{margin:0;background:#edf2f7;color:#172334;font:14px Arial}
      header{background:linear-gradient(110deg,#102e4c,#176b83);color:white;padding:18px 20px}
      h2{margin:0 0 5px;font-size:21px}.sub{opacity:.85}
      main{padding:16px;display:grid;gap:13px}.card{background:white;border:1px solid #d4dde7;border-radius:10px;padding:14px}
      .row{display:flex;gap:8px;align-items:center;flex-wrap:wrap}input[type=text]{flex:1;min-width:190px;padding:11px;border:1px solid #cbd5e1;border-radius:7px;font-size:14px}
      button{border:0;border-radius:7px;padding:11px 14px;background:#176b83;color:white;font-weight:bold;cursor:pointer}
      button.primary{background:#16834d}button.secondary{background:#475569}
      .muted{color:#64748b;font-size:12px;line-height:1.5}.taglist{max-height:285px;overflow:auto}
      .tag{display:flex;justify-content:space-between;align-items:center;border-bottom:1px solid #e2e8f0;padding:9px 2px;gap:10px}
      .tag:last-child{border:0}.tag button{padding:7px 10px;font-size:12px}.tag-actions{display:flex;align-items:center;gap:7px}.color-label{display:flex;align-items:center;gap:4px;margin:0;font-size:10px;color:#64748b}.color-label input{width:30px;height:27px;padding:0;border:0;background:transparent;cursor:pointer}
      .pill{background:#e8f1f5;color:#176b83;padding:4px 8px;border-radius:20px;font-size:11px}
      label{display:flex;gap:8px;align-items:center;margin-top:10px}.msg{min-height:20px;color:#16834d;font-size:12px;line-height:1.5}.error{color:#b42318}
      </style><header><h2>GẮN TAGS</h2><div class="sub">Tạo Tag → chọn đối tượng → chọn Tag phù hợp → gắn Tag</div></header>
      <main>
        <section class="card"><b>TÊN TAG</b>
          <p class="muted">BƯỚC 1: Tạo Tag mới. BƯỚC 2: Chuyển về mô hình SketchUp và chọn Group/Component cần gắn. BƯỚC 3: Chọn Tag phù hợp trong danh sách. BƯỚC 4: Nhấn GẮN TAG ĐÃ CHỌN.</p>
          <div class="row"><input type="text" id="tagName" placeholder="Nhập tên Tag mới..."><button class="secondary" onclick="createTag()">TẠO TAG MỚI</button></div>
          <div class="row" style="margin-top:10px"><span class="pill" id="selected">0 đối tượng được chọn</span><button class="secondary" onclick="refresh()">CẬP NHẬT LỰA CHỌN</button></div>
          <div class="row" style="margin-top:10px"><button class="primary" onclick="applyTag()">GẮN TAG ĐÃ CHỌN CHO ĐỐI TƯỢNG</button><label><input id="recursive" type="checkbox"> Gắn cả Group/Component lồng bên trong</label></div>
          <div class="row" style="margin-top:10px"><button class="secondary" onclick="scanModel()">QUÉT TAGS TRONG MÔ HÌNH</button><button style="background:#b42318" onclick="deleteAllTags()">XÓA TẤT CẢ TAG</button></div>
          <div id="msg" class="msg"></div>
        </section>
        <section class="card"><div class="row" style="justify-content:space-between"><b>DANH SÁCH TAGS TRONG MÔ HÌNH</b><span id="selected" class="pill">0 chọn</span></div><div id="tags" class="taglist muted" style="margin-top:10px">Đang tải Tags...</div></section>
        <div class="muted">Gắn Tag toàn bộ sẽ đổi Tag của mọi Group/Component, kể cả đối tượng lồng bên trong. Có thể hoàn tác bằng Ctrl+Z.</div>
      </main>
      <script>
      const $=id=>document.getElementById(id);
      function showMessage(t,bad){$('msg').textContent=t;$('msg').className=bad?'msg error':'msg'}
      function refresh(){sketchup.refresh()}
      function scanModel(){sketchup.scan_model()}
      function createTag(){const n=$('tagName').value.trim();if(!n){showMessage('Nhập tên Tag cần tạo.',true);return}sketchup.create_tag(n)}
      function applyTag(){const n=$('tagName').value.trim();if(!n){showMessage('Chọn Tag cần gắn.',true);return}sketchup.apply_tag(n,$('recursive').checked)}
      function deleteAllTags(){if(confirm('XÓA TẤT CẢ Tag tự tạo? Các đối tượng sẽ chuyển về Untagged. Tag Untagged mặc định được giữ lại.'))sketchup.delete_all_tags()}
      function deleteOneTag(name){if(name.toLowerCase()==='untagged'){showMessage('Không thể xóa Tag Untagged mặc định.',true);return}if(confirm('Xóa Tag '+name+'? Đối tượng đang dùng Tag này sẽ chuyển về Untagged.'))sketchup.delete_tag(name)}
      function applyAll(){const n=$('tagName').value.trim();if(!n){showMessage('Nhập tên Tag trước.',true);return}if(confirm('Gắn Tag '+n+' cho TẤT CẢ Group/Component trong mô hình?'))sketchup.apply_all(n)}
      function renderData(data){
        $('selected').textContent=data.selected+' chọn · '+(data.scanned||0)+' đã quét';
        const list=data.tags||[];
        $('tags').innerHTML=list.length?list.map((t,i)=>'<div class="tag"><span>'+escapeHtml(t.name)+' <span class="pill">'+t.count+' đối tượng</span></span><span class="tag-actions">'+(t.name.toLowerCase()==='untagged'?'':'<label class="color-label">MÀU <input type="color" value="'+t.color+'" data-color-index="'+i+'"></label>')+'<button data-index="'+i+'">GẮN TAG NÀY</button> '+(t.name.toLowerCase()==='untagged'?'':'<button style="background:'+(t.visible?'#475569':'#16834d')+'" data-visibility="'+i+'">'+(t.visible?'ẨN TAG':'HIỆN TAG')+'</button><button style="background:#b42318" data-delete="'+i+'">XÓA</button>')+'</span></div>').join(''):'Chưa có Tag nào trong mô hình.';
        document.querySelectorAll('[data-index]').forEach(btn=>btn.addEventListener('click',()=>{const tag=list[Number(btn.dataset.index)].name;$('tagName').value=tag;sketchup.apply_tag(tag,$('recursive').checked)}));
        document.querySelectorAll('[data-delete]').forEach(btn=>btn.addEventListener('click',()=>deleteOneTag(list[Number(btn.dataset.delete)].name)));
        document.querySelectorAll('[data-visibility]').forEach(btn=>btn.addEventListener('click',()=>{const t=list[Number(btn.dataset.visibility)];sketchup.toggle_tag_visibility(t.name,!t.visible)}));
        document.querySelectorAll('[data-color-index]').forEach(input=>input.addEventListener('change',()=>sketchup.set_tag_color(list[Number(input.dataset.colorIndex)].name,input.value)));
        if(data.message)showMessage(data.message,false);
      }
      function escapeHtml(s){return String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))}
      </script></html>
      HTML
    end
  end
end
