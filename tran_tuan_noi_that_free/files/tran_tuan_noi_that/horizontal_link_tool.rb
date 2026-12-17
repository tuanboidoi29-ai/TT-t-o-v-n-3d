# encoding: UTF-8
# LIÊN KẾT NGANG – chỉ quét đối tượng được chọn, SHIFT chọn mặt đặt dấu.
module TranTuanNoiThat
  module HorizontalLink
    extend self
    DICT = 'TT_HORIZONTAL_LINK'.freeze
    TOLERANCE = 0.8.mm

    def container?(e)
      e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)
    end

    def activate
      model = Sketchup.active_model
      items = model.selection.to_a.select { |e| container?(e) && e.valid? && !e.locked? }
      if items.length < 2
        UI.messagebox('Chọn ít nhất 2 Group/Component cần liên kết ngang.')
        return false
      end
      model.select_tool(Tool.new(items))
      true
    end

    def world_faces(instances)
      instances.flat_map do |instance|
        instance.definition.entities.grep(Sketchup::Face).map do |face|
          tr = instance.transformation
          pts = face.outer_loop.vertices.map { |v| v.position.transform(tr) }
          next if pts.length < 3
          normal = face.normal.transform(tr).normalize
          u = pts[1] - pts[0]
          next if u.length < 1e-6
          u.normalize!
          v = normal.cross(u).normalize
          coords = pts.map do |p|
            d = p - pts[0]
            [d.dot(u), d.dot(v)]
          end
          { owner: instance, face: face, points: pts, origin: pts[0],
            normal: normal, u: u, v: v, coords: coords,
            min_u: coords.map(&:first).min, max_u: coords.map(&:first).max,
            min_v: coords.map(&:last).min, max_v: coords.map(&:last).max }
        end.compact
      end
    end

    def contact_pairs(instances)
      faces = world_faces(instances)
      pairs = []
      faces.combination(2) do |a,b|
        next if a[:owner] == b[:owner]
        next unless a[:normal].dot(b[:normal]) < -0.995
        next if (b[:origin] - a[:origin]).dot(a[:normal]).abs > TOLERANCE
        projected = b[:points].map do |p|
          d = p - a[:origin]
          [d.dot(a[:u]), d.dot(a[:v])]
        end
        lo_u = [a[:min_u], projected.map(&:first).min].max
        hi_u = [a[:max_u], projected.map(&:first).max].min
        lo_v = [a[:min_v], projected.map(&:last).min].max
        hi_v = [a[:max_v], projected.map(&:last).max].min
        next if hi_u-lo_u < 2.mm || hi_v-lo_v < 2.mm
        pairs << { face_data: a, other: b, bounds: [lo_u,hi_u,lo_v,hi_v] }
      end
      pairs
    end

    class Tool
      def initialize(instances)
        @model, @instances = Sketchup.active_model, instances
        @pairs = HorizontalLink.contact_pairs(instances)
        @active_pair = nil
        @preview = []
        @params = { 'name'=>'LIEN_KET_NGANG', 'spacing'=>96.0, 'edge'=>40.0, 'count'=>2, 'diameter'=>8.0 }
        @dialog = nil
      end

      def activate
        if @pairs.empty?
          UI.messagebox('Không tìm thấy vùng tiếp xúc giữa các mặt của các Group/Component đã chọn.')
          @model.select_tool(nil)
          return
        end
        @active_pair = @pairs.first
        rebuild_preview
        show_dialog
        Sketchup.set_status_text('Giữ SHIFT + click mặt ván để chọn mặt gắn liên kết. Chỉnh thông số và Preview; chỉ nút TẠO LIÊN KẾT mới ghi dấu.', SB_PROMPT)
      rescue StandardError => e
        UI.messagebox("LIÊN KẾT NGANG: #{e.message}")
        @model.select_tool(nil)
      end

      def onMouseMove(_flags,x,y,view)
        @hover_face = nil
        ph = view.pick_helper
        ph.do_pick(x,y)
        ph.count.times do |i|
          path = ph.path_at(i)
          face = path && path.last
          next unless face.is_a?(Sketchup::Face)
          owner = path.reverse.find { |e| HorizontalLink.container?(e) && @instances.include?(e) }
          next unless owner
          tr = ph.transformation_at(i)
          pts = face.outer_loop.vertices.map { |v| v.position.transform(tr) }
          next if pts.length < 3
          normal = face.normal.transform(tr).normalize
          u = pts[1]-pts[0]
          next if u.length < 1e-6
          u.normalize!
          v = normal.cross(u).normalize
          coords = pts.map { |p| d=p-pts[0]; [d.dot(u),d.dot(v)] }
          @hover_face = { owner:owner, face:face, points:pts, origin:pts[0], normal:normal, u:u, v:v,
            min_u:coords.map(&:first).min, max_u:coords.map(&:first).max,
            min_v:coords.map(&:last).min, max_v:coords.map(&:last).max }
          break
        end
        view.invalidate
      rescue StandardError
        @hover_face=nil
      end

      def onLButtonDown(flags,_x,_y,view)
        return unless (flags & CONSTRAIN_MODIFIER_MASK) != 0
        return UI.beep unless @hover_face
        data=@hover_face
        pair=@pairs.find { |p| p[:face_data][:owner]==data[:owner] && p[:other][:owner]!=data[:owner] }
        unless pair
          UI.messagebox('Mặt này thuộc đối tượng đã chọn nhưng không nằm trong vùng tiếp xúc được nhận diện.')
          return
        end
        pair=pair.dup
        pair[:face_data]=data
        pair[:bounds]=[data[:min_u],data[:max_u],data[:min_v],data[:max_v]]
        @active_pair=pair
        rebuild_preview
        view.invalidate
        Sketchup.set_status_text('Đã chọn mặt gắn liên kết bằng SHIFT + click. Kiểm tra Preview rồi xác nhận.', SB_PROMPT)
      end

      def show_dialog
        html = <<~HTML
          <!doctype html><html><head><meta charset="utf-8"><style>
          body{font:13px Arial;padding:14px;color:#263238}h3{margin:0 0 12px}
          .grid{display:grid;grid-template-columns:1fr 112px;gap:9px;align-items:center}
          input{width:100%;box-sizing:border-box;padding:6px;border:1px solid #bbc5ce;border-radius:4px}
          button{padding:9px 12px;border:0;border-radius:5px;background:#1769aa;color:white;cursor:pointer}
          .secondary{background:#687782}.row{display:flex;gap:8px;margin-top:14px}
          small{color:#60717c;display:block;margin-top:10px;line-height:1.5}
          </style></head><body><h3>LIÊN KẾT NGANG · Preview</h3>
          <div class="grid">
          <label>Tên liên kết</label><input id="name" value="LIEN_KET_NGANG">
          <label>Khoảng cách tâm (mm)</label><input id="spacing" type="number" min="10" value="96">
          <label>Lùi mép (mm)</label><input id="edge" type="number" min="5" value="40">
          <label>Số điểm</label><input id="count" type="number" min="1" max="12" value="2">
          <label>Đường kính dấu (mm)</label><input id="diameter" type="number" min="2" value="8"></div>
          <small>SHIFT + click mặt ván để đổi mặt gắn dấu. Preview chỉ hiển thị, chưa tạo hình học.</small>
          <div class="row"><button onclick="apply()">CẬP NHẬT PREVIEW</button><button onclick="confirmLink()">TẠO LIÊN KẾT</button><button class="secondary" onclick="sketchup.cancel()">ĐÓNG</button></div>
          <script>function values(){return {name:document.getElementById('name').value,spacing:document.getElementById('spacing').value,edge:document.getElementById('edge').value,count:document.getElementById('count').value,diameter:document.getElementById('diameter').value};}function apply(){sketchup.update(values());}function confirmLink(){sketchup.confirm(values());}</script>
          </body></html>
        HTML
        @dialog=UI::HtmlDialog.new(dialog_title:'LIÊN KẾT NGANG',preferences_key:'TT_HorizontalLink',width:430,height:370,resizable:false,style:UI::HtmlDialog::STYLE_DIALOG)
        @dialog.set_html(html)
        @dialog.add_action_callback('update'){|_c,d| update_params(d)}
        @dialog.add_action_callback('confirm'){|_c,d| update_params(d); commit}
        @dialog.add_action_callback('cancel'){|_c| @model.select_tool(nil)}
        @dialog.set_on_closed{@model.select_tool(nil) if @model.tools.active_tool==self}
        @dialog.show
      end

      def update_params(data)
        @params['name']=data['name'].to_s.strip.gsub(/[^a-zA-Z0-9_-]+/,'_')[0,48]
        @params['spacing']=[[data['spacing'].to_f,10.0].max,1000.0].min
        @params['edge']=[[data['edge'].to_f,5.0].max,500.0].min
        @params['count']=[[data['count'].to_i,1].max,12].min
        @params['diameter']=[[data['diameter'].to_f,2.0].max,30.0].min
        rebuild_preview
        @model.active_view.invalidate
        Sketchup.set_status_text("Preview #{@preview.length} dấu liên kết.",SB_PROMPT)
      end

      def rebuild_preview
        @preview=[]
        return unless @active_pair
        d=@active_pair[:face_data]
        lo_u,hi_u,lo_v,hi_v=@active_pair[:bounds]
        edge=@params['edge']/25.4
        usable=hi_u-lo_u-2*edge
        return if usable<=0 || hi_v-lo_v<=0
        count=@params['count']
        if count==1
          positions=[(lo_u+hi_u)/2.0]
        else
          spacing=@params['spacing']/25.4
          total=spacing*(count-1)
          start=(lo_u+hi_u-total)/2.0
          start=[[start,lo_u+edge].max,hi_u-edge-total].min
          positions=(0...count).map{|i|start+i*spacing}
        end
        positions.each do |u|
          next if u<lo_u+edge || u>hi_u-edge
          point=d[:origin].offset(d[:u],u).offset(d[:v],(lo_v+hi_v)/2.0)
          @preview<<{point:point,normal:d[:normal],u:d[:u],v:d[:v]}
        end
      end

      def draw(view)
        if @hover_face
          view.drawing_color=Sketchup::Color.new(255,180,20)
          view.line_width=3
          view.draw(GL_LINE_LOOP,@hover_face[:points])
        end
        return unless @active_pair
        view.drawing_color=Sketchup::Color.new(20,135,255)
        view.line_width=2
        @preview.each do |m|
          r=@params['diameter']/50.8
          circle=(0...32).map{|i|a=2*Math::PI*i/32;m[:point].offset(m[:u],Math.cos(a)*r).offset(m[:v],Math.sin(a)*r)}
          view.draw(GL_LINE_LOOP,circle)
        end
      end

      def commit
        raise 'SHIFT + click chọn mặt gắn liên kết và kiểm tra Preview trước.' if @preview.empty?
        name=@params['name']
        raise 'Hãy nhập tên liên kết.' if name.to_s.empty?
        tag_name="ABF_ TD_#{name}"
        instance_name="ABF_ TD-#{name}"
        started=false
        @model.start_operation('TRẦN TUẤN - Tạo Liên Kết Ngang',true);started=true
        tag=@model.layers[tag_name] || @model.layers.add(tag_name)
        group=@model.active_entities.add_group
        group.name=instance_name
        group.layer=tag
        group.set_attribute(DICT,'name',name)
        group.set_attribute(DICT,'instance_name',instance_name)
        group.set_attribute(DICT,'tag',tag_name)
        group.set_attribute(DICT,'spacing_mm',@params['spacing'])
        group.set_attribute(DICT,'edge_offset_mm',@params['edge'])
        group.set_attribute(DICT,'count',@params['count'])
        group.set_attribute(DICT,'diameter_mm',@params['diameter'])
        group.set_attribute(DICT,'selected_owner_pid',@active_pair[:face_data][:owner].persistent_id)
        @preview.each_with_index do |m,i|
          edges=group.entities.add_circle(m[:point],m[:normal],@params['diameter']/50.8,32)
          edges.each{|e|e.set_attribute(DICT,'mark_index',i+1);e.set_attribute(DICT,'machining_mark',true)}
        end
        @model.commit_operation;started=false
        @dialog.close if @dialog
        @dialog=nil
        @model.select_tool(nil)
        Sketchup.set_status_text("Đã tạo #{instance_name} · Tag #{tag_name}. Ctrl+Z hoàn tác.",SB_PROMPT)
      rescue StandardError=>e
        @model.abort_operation if started
        UI.messagebox("Không tạo được liên kết: #{e.message}")
      end

      def onCancel(_reason,view)
        @dialog.close if @dialog
        @dialog=nil
        @model.select_tool(nil)
        view.invalidate
      end

      def deactivate(view)
        @dialog.close if @dialog && @dialog.visible?
        @dialog=nil
        view.invalidate
      end
    end
  end
end
