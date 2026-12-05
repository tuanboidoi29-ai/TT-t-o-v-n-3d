# encoding: UTF-8
require 'json'
require 'cgi'
module TranTuanNoiThat
  module RenameTool
    extend self
    def container?(e)
      e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)
    end
    def entities(e); e.definition.entities; end
    def key(path); path.map(&:persistent_id).join('/'); end
    def transform(path)
      path.inject(Geom::Transformation.new) { |tr,e| tr*e.transformation }
    end
    def dimensions(entity,path)
      b=entity.definition.bounds; tr=transform(path)
      [b.width*tr.xaxis.length,b.height*tr.yaxis.length,b.depth*tr.zaxis.length].map { |v| v.to_mm.round(2) }
    end
    def row(path)
      e=path.last; children=entities(e).select { |x| container?(x) && x.valid? }
      dims=dimensions(e,path); leaf=children.empty? && entities(e).any? { |x| x.is_a?(Sketchup::Face) || x.is_a?(Sketchup::Edge) }
      {id:key(path),name:e.name.to_s,type:e.is_a?(Sketchup::Group) ? 'Group' : 'Component',
       tag:e.layer.name,depth:path.length-1,leaf:leaf,dims:dims,thickness:leaf ? dims.min : nil,
       locked:path.any?(&:locked?),shared:path[0...-1].any? { |p| p.definition.instances.length>1 }}
    end
    def summary(rows)
      details=rows.select { |r| r[:leaf] }
      {total:rows.length,details:details.length,assemblies:rows.length-details.length,
       thickness:details.group_by { |r| r[:thickness].round(1) }.sort.map { |t,rs| {value:t,count:rs.length} }}
    end
    def send_js(fn,data)
      @dialog.execute_script("#{fn}(#{JSON.generate(data)});") if @dialog && @dialog.visible?
    end
    def error(e); send_js('showError',e.to_s); end
    def ensure_model
      raise 'Model đã đổi. Đóng và mở lại Đổi Tên.' unless Sketchup.active_model==@model
    end
    def show
      if @dialog && @dialog.visible? && @model==Sketchup.active_model
        @dialog.bring_to_front; return
      end
      @dialog.close if @dialog && @dialog.visible?
      cleanup
      @model=Sketchup.active_model; @model.select_tool(nil); @paths={}; @rows=[]; @generation=0
      @dialog=UI::HtmlDialog.new(dialog_title:'TRẦN TUẤN – ĐỔI TÊN',preferences_key:'TT_Rename_178',width:1180,height:800,resizable:true,scrollable:true,style:UI::HtmlDialog::STYLE_DIALOG)
      @dialog.set_html(RenameUI.html)
      @dialog.add_action_callback('scan') { |_c,all| scan(all==true) }
      @dialog.add_action_callback('find_part') { |_c,id| find_part(id) }
      @dialog.add_action_callback('find_replace') { |_c| find_replace_names rescue error($!.message) }
      @dialog.add_action_callback('rename_selection') { |_c| rename_selection rescue error($!.message) }
      @dialog.add_action_callback('dimension_names') { |_c| rename_by_dimensions rescue error($!.message) }
      @dialog.add_action_callback('choose') { |_c,id| choose(id,true) }
      @dialog.add_action_callback('projection') { |_c,id,axis| choose(id,false,axis) }
      @dialog.add_action_callback('save') { |_c,json| mutate(JSON.parse(json),false) rescue error($!.message) }
      @dialog.add_action_callback('clear_names') { |_c,json| mutate(JSON.parse(json),true) rescue error($!.message) }
      @dialog.add_action_callback('ready') { |_c| scan(false) }
      @dialog.set_on_closed { cleanup }
      @observer=SelectionWatcher.new; @model.selection.add_observer(@observer)
      @dialog.show
      @model.select_tool(DirectTool.new)
    end
    def cleanup
      @generation=(@generation || 0)+1
      UI.stop_timer(@timer) if @timer
      UI.stop_timer(@selection_timer) if @selection_timer
      @model.selection.remove_observer(@observer) if @model && @observer
      @observer=nil; @timer=nil; @selection_timer=nil; @busy=false
    rescue StandardError
      @observer=nil; @busy=false
    end
    def child_scope(paths)
      paths.flat_map do |path|
        children=entities(path.last).select { |e| container?(e) && e.valid? }
        children.empty? ? [path] : children.map { |e| path+[e] }
      end
    end
    def scan(all=false,paths=nil)
      ensure_model
      @generation+=1; generation=@generation; @busy=true
      UI.stop_timer(@timer) if @timer
      if paths
        queue=paths.select { |path| path.all?(&:valid?) }
      else
        prefix=all ? [] : (@model.active_path || [])
        selected=all ? [] : @model.selection.to_a.select { |e| container?(e) }
        roots=selected.empty? ? (all ? @model.entities : @model.active_entities).select { |e| container?(e) } : selected
        queue=roots.map { |e| prefix+[e] }
        queue=child_scope(queue) unless selected.empty?
        @roots=queue.map(&:dup)
      end
      send_js('resetScope',nil)
      @paths={};@rows=[];visited={}
      send_js('scanState',{busy:true,message:'Đang quét…'})
      tick=nil
      tick=proc do
        begin
          next if generation!=@generation
          ensure_model
          100.times do
            path=queue.pop; break unless path
            next unless path.all?(&:valid?)
            id=key(path);next if visited[id];visited[id]=true
            raise 'Vượt 20.000 đối tượng. Chọn một cụm nhỏ hơn để quét.' if @rows.length>=20_000
            e=path.last; @paths[id]=path;@rows<<row(path)
            raise 'Cấu trúc lồng quá 64 cấp. Chọn cụm con để quét riêng.' if path.length>=64
            entities(e).each do |child|
              next unless container?(child) && child.valid?
              next if path.any? { |p| p.definition==child.definition }
              queue << path+[child]
            end
          end
          if queue.empty?
            @busy=false;@timer=nil;publish
          else
            send_js('scanState',{busy:true,message:"Đã quét #{@rows.length} đối tượng…"})
            @timer=UI.start_timer(0.01,false,&tick)
          end
        rescue StandardError=>e
          @busy=false;@timer=nil;send_js('scanState',{busy:false,message:'Quét chưa hoàn tất'});error(e.message)
        end
      end
      tick.call
    rescue StandardError=>e
      @busy=false;error(e.message)
    end
    def publish
      @rows=@paths.values.select { |p| p.all?(&:valid?) }.map { |p| row(p) }
      @rows.sort_by! { |r| [r[:name].downcase,r[:id]] }
      send_js('setRows',{rows:@rows,summary:summary(@rows)})
    end
    # Actual geometry, including nested transforms; no proxy bounding box.
    def outline(path,axis='auto')
      stack=[[path.last,transform(path),[]]];lines=[];faces=[];truncated=false
      until stack.empty?
        obj,tr,ancestors=stack.pop
        next if ancestors.include?(obj.definition)
        entities(obj).each do |e|
          if e.is_a?(Sketchup::Edge)
            lines << [e.start.position,e.end.position].map { |p| p.transform(tr).to_a.map(&:to_mm) }
          elsif e.is_a?(Sketchup::Face)
            mesh=e.mesh(0)
            mesh.polygons.each do |poly|
              points=poly.map { |i| mesh.point_at(i.abs).transform(tr).to_a.map(&:to_mm) }
              (1...points.length-1).each { |i| faces << [points[0],points[i],points[i+1]] }
              if faces.length>=12000;truncated=true;break;end
            end
          elsif container?(e) && e.valid?
            stack << [e,tr*e.transformation,ancestors+[obj.definition]]
          end
          if lines.length>=6000 || faces.length>=12000;truncated=true;break;end
        end
        break if truncated
      end
      {lines:lines,faces:faces,note:truncated ? 'Preview giới hạn 6.000 cạnh / 12.000 tam giác.' : 'Hình học thật · Kéo để xoay · Lăn chuột để thu/phóng.'}
    end
    def choose(id,select_model=false,axis='auto')
      ensure_model;raise 'Đợi quét xong.' if @busy
      path=@paths[id];raise 'Đối tượng không còn tồn tại. Quét lại.' unless path && path.all?(&:valid?)
      if select_model && !path.any?(&:locked?)
        @syncing=true
        begin
          parent=path[0...-1]
          @model.active_path=parent.empty? ? nil : parent
          @model.selection.clear;@model.selection.add(path.last)
        ensure;@syncing=false;end
      end
      send_js('showDetail',row(path).merge(outline(path,axis)))
    rescue StandardError=>e;error(e.message)
    end
    def find_part(id)
      ensure_model
      raise 'Đợi quét xong.' if @busy
      path=@paths[id]
      raise 'Chọn tấm trong danh sách trước.' unless path && path.all?(&:valid?)
      raise 'Tấm hoặc nhóm cha đang khóa; mở khóa trước khi tìm.' if path.any?(&:locked?)
      choose(id,true)
      # choose opens the correct editing path before selecting the target.
      @model.active_view.zoom(@model.selection)
      @model.active_view.invalidate
    rescue StandardError=>e;error(e.message)
    end

    def selection_changed
      return if @syncing || !@dialog || !@dialog.visible?
      UI.stop_timer(@selection_timer) if @selection_timer
      @selection_timer=UI.start_timer(0.1,false) do
        @selection_timer=nil
        begin
          ensure_model
          prefix=@model.active_path || []
          paths=@model.selection.to_a.select { |e| container?(e) }.map { |e| prefix+[e] }
          if paths.empty?
            send_js('selectRows',[])
          else
            scan(false,child_scope(paths))
          end
        rescue StandardError=>e;error(e.message);end
      end
    end
    def mutate(data,clear)
      ensure_model;raise 'Đợi quét xong.' if @busy
      ids=Array(data['ids']).uniq
      raise 'Chọn ít nhất một đối tượng trong danh sách.' if ids.empty?
      paths=ids.map { |id| @paths[id] }
      raise 'Có đối tượng đã bị xóa. Quét lại trước khi lưu.' unless paths.all? { |p| p && p.all?(&:valid?) }
      raise 'Có đối tượng hoặc nhóm cha đang khóa.' if paths.any? { |p| p.any?(&:locked?) }
      raise 'Chi tiết nằm trong nhóm cha có nhiều bản sao. Make Unique nhóm cha trước khi đổi riêng chi tiết đó.' if paths.any? { |p| p[0...-1].any? { |e| e.definition.instances.length>1 } }
      name=data['name'].to_s.strip;tag=data['tag'].to_s.strip
      raise 'Tên tối đa 120 ký tự.' if name.length>120 || tag.length>120
      raise 'Nhập tên mới hoặc dùng Xóa tên.' if !clear && name.empty?
      @model.start_operation(clear ? 'TT - Xóa / thay tên' : 'TT - Đổi tên chi tiết',true);started=true
      layer= if clear || data['change_tag']==true
        tag.empty? ? @model.layers[0] : (@model.layers[tag] || @model.layers.add(tag))
      end
      paths.map(&:last).uniq.each do |e|
        e.name=name;e.layer=layer if layer
      end
      @model.commit_operation;started=false
      publish
      choose(ids.first,false)
      send_js('saved',{count:paths.length,ids:ids,message:"Đã lưu #{paths.length} đối tượng. Ctrl+Z hoàn tác lượt này."})
    rescue StandardError=>e
      @model.abort_operation if started
      error(e.message)
    end
    # Gán tên đồng thời cho instance và definition; Make Unique khi sửa riêng
    # một ComponentInstance đang dùng chung definition.
    def assign_name(entity, name)
      raise 'Đối tượng không còn hợp lệ.' unless entity && entity.valid? && container?(entity)
      if entity.is_a?(Sketchup::ComponentInstance) && entity.definition.instances.length > 1
        entity.make_unique
      end
      entity.name = name.to_s
      entity.definition.name = name.to_s if entity.is_a?(Sketchup::ComponentInstance)
      entity.set_attribute('TT_SMART_RENAMER', 'part_name', name.to_s)
      entity.set_attribute('TT_SMART_RENAMER', 'is_curved_sheet', true) if
        entity.get_attribute('TT_UNFOLDING', 'is_curved_sheet', false)
      true
    end

    def rename_selection
      model = Sketchup.active_model
      targets = model.selection.to_a.select { |e| container?(e) && e.valid? }
      raise 'Hãy chọn ít nhất một Group/Component trên mô hình 3D.' if targets.empty?
      prompts = ['Tên / tiền tố ({n} để đánh số)', 'Trục sắp xếp']
      defaults = [targets.length > 1 ? 'Chi tiết {n}' : targets.first.name.to_s, 'X']
      lists = ['', 'X|Y|Z']
      values = UI.inputbox(prompts, defaults, lists, 'Đổi tên thông minh – F2')
      return false unless values
      pattern = values[0].to_s.strip
      axis = values[1].to_s.upcase
      raise 'Tên không được để trống.' if pattern.empty?
      axis_index = {'X'=>0, 'Y'=>1, 'Z'=>2}[axis] || 0
      targets.sort_by! do |entity|
        center = entity.bounds.center
        [center.to_a[axis_index], center.x, center.y, center.z]
      end
      model.start_operation('TT Smart Renamer – F2', true)
      begin
        targets.each_with_index do |entity, index|
          name = pattern.include?('{n}') ? pattern.gsub('{n}', format('%02d', index + 1)) :
            (targets.length > 1 ? "#{pattern} #{format('%02d', index + 1)}" : pattern)
          if entity.get_attribute('TT_UNFOLDING', 'is_curved_sheet', false)
            name = "#{name} [BO_CONG]" unless name.include?('[BO_CONG]')
          end
          assign_name(entity, name)
        end
        model.commit_operation
      rescue StandardError
        model.abort_operation
        raise
      end
      UI.messagebox("Đã đổi tên #{targets.length} đối tượng theo trục #{axis}.")
      true
    end

    def rename_by_dimensions
      model = Sketchup.active_model
      targets = model.selection.to_a.select { |e| container?(e) && e.valid? }
      raise 'Chọn ít nhất một Group/Component.' if targets.empty?
      targets.sort_by! { |e| [e.bounds.center.x, e.bounds.center.y, e.bounds.center.z] }
      model.start_operation('TT Smart Renamer – Mã kích thước', true)
      begin
        targets.each do |entity|
          bounds = entity.definition.bounds
          dims = [bounds.width, bounds.height, bounds.depth].map { |v| v.to_mm.round }
          dims.sort!.reverse!
          original = entity.name.to_s.strip
          original = entity.definition.name.to_s.strip if original.empty? && entity.is_a?(Sketchup::ComponentInstance)
          original = 'Chi tiết' if original.empty?
          assign_name(entity, "#{original}_#{dims[0]}x#{dims[1]}x#{dims[2]}")
        end
        model.commit_operation
      rescue StandardError
        model.abort_operation
        raise
      end
      UI.messagebox("Đã gán mã kích thước cho #{targets.length} đối tượng.")
      true
    end

    def inline_rename(entity)
      return false unless entity && entity.valid? && container?(entity)
      values = UI.inputbox(['Tên chi tiết'], [entity.name.to_s], 'Đổi tên tại chỗ – Alt + Click')
      return false unless values
      name = values[0].to_s.strip
      raise 'Tên không được để trống.' if name.empty?
      model = Sketchup.active_model
      model.start_operation('TT Smart Renamer – Inline', true)
      begin
        assign_name(entity, name)
        model.commit_operation
      rescue StandardError
        model.abort_operation
        raise
      end
      true
    end

    def find_replace_names
      model = Sketchup.active_model
      prompts = ['Tìm cụm từ', 'Thay bằng', 'Phạm vi']
      defaults = ['', '', 'Toàn bộ model']
      lists = ['', '', 'Toàn bộ model|Vùng đang chọn']
      values = UI.inputbox(prompts, defaults, lists, 'Smart Renamer – Tìm & Thay thế')
      return false unless values
      old_text, new_text, scope = values
      old_text = old_text.to_s
      new_text = new_text.to_s
      raise 'Cụm từ cần tìm không được để trống.' if old_text.strip.empty?
      roots = scope == 'Vùng đang chọn' ? model.selection.to_a : model.entities.to_a
      targets = []
      visited_definitions = {}
      walk = nil
      walk = proc do |entities|
        entities.each do |entity|
          next unless container?(entity) && entity.valid?
          targets << entity
          definition = entity.definition
          definition_id = definition.object_id
          next if visited_definitions[definition_id]
          visited_definitions[definition_id] = true
          walk.call(definition.entities)
        end
      end
      roots.each { |entity| walk.call([entity]) if container?(entity) && entity.valid? }
      targets.uniq!
      changed = 0
      model.start_operation('TT Smart Renamer – Find Replace', true)
      begin
        targets.each do |entity|
          next unless entity.valid?
          current = entity.name.to_s
          next unless current.include?(old_text)
          replacement = current.gsub(old_text, new_text)
          next if replacement == current
          assign_name(entity, replacement)
          changed += 1
        end
        model.commit_operation
      rescue StandardError
        model.abort_operation
        raise
      end
      UI.messagebox("Đã thay tên #{changed} đối tượng (đã quét #{targets.length} đối tượng).")
      true
    end

    class DirectTool
      def initialize
        @hover = nil
        @label = nil
      end

      def activate
        Sketchup.status_text = 'SMART RENAMER: F2 đổi tên đối tượng đang chọn · Alt + Click sửa tên tại chỗ'
      end

      def onMouseMove(_flags, x, y, view)
        helper = view.pick_helper
        helper.do_pick(x, y)
        path = helper.path_at(0) if helper.count > 0
        @hover = path && path.reverse.find { |e| RenameTool.container?(e) && e.valid? }
        @label = @hover ? (@hover.name.to_s.empty? ? @hover.definition.name.to_s : @hover.name.to_s) : nil
        view.invalidate
      rescue StandardError
        @hover = nil
        @label = nil
      end

      def draw(view)
        return unless @hover && @hover.valid?
        bounds = @hover.bounds
        center = bounds.center
        view.drawing_color = Sketchup::Color.new(20, 110, 220)
        view.draw_text(center, @label.to_s.empty? ? '(Chưa đặt tên)' : @label.to_s)
      rescue StandardError
        nil
      end

      def onLButtonDown(flags, _x, _y, view)
        return unless (flags & ALT_MODIFIER_MASK) != 0
        RenameTool.inline_rename(@hover) if @hover && @hover.valid?
        view.invalidate
      rescue StandardError => error
        UI.messagebox("Smart Renamer: #{error.message}")
      end

      def onKeyDown(key, _repeat, _flags, view)
        if key == VK_F2 || key == 113
          RenameTool.rename_selection
          view.invalidate
        elsif key == 27
          Sketchup.active_model.select_tool(nil)
        end
      rescue StandardError => error
        UI.messagebox("Smart Renamer: #{error.message}")
      end
    end

    class SelectionWatcher < Sketchup::SelectionObserver
      def onSelectionBulkChange(_s);RenameTool.selection_changed;end
      def onSelectionAdded(_s,_e);RenameTool.selection_changed;end
      def onSelectionCleared(_s);RenameTool.selection_changed;end
      def onSelectionRemoved(_s,_e);RenameTool.selection_changed;end
      alias_method :onSelectedRemoved,:onSelectionRemoved
    end
  end
end
