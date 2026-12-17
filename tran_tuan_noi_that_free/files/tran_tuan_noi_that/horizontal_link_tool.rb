# encoding: UTF-8
# LIÊN KẾT NGANG 1.9.565 – tấm chuẩn, biên dạng giao và đường gia công.
module TranTuanNoiThat
  module HorizontalLink
    extend self
    DICT = 'TT_HORIZONTAL_LINK'.freeze
    TOLERANCE = 0.8.mm
    MIN_OVERLAP = 2.mm

    def container?(e); e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance); end

    def activate
      model = Sketchup.active_model
      items = model.selection.to_a.select { |e| container?(e) && e.valid? && !e.locked? }
      if items.length < 2
        UI.messagebox('Chọn ít nhất 2 Group/Component. Chọn TẤM CHUẨN (tấm ngang chữ L) trước, sau đó chọn các tấm tiếp giáp.')
        return false
      end
      model.select_tool(Tool.new(items))
      true
    end

    def signed_area(poly)
      poly.each_with_index.sum { |p,i| q=poly[(i+1)%poly.length]; p[0]*q[1]-q[0]*p[1] } * 0.5
    end

    def cross2(a,b,p); (b[0]-a[0])*(p[1]-a[1])-(b[1]-a[1])*(p[0]-a[0]); end

    def intersection(s,e,a,b)
      dx=e[0]-s[0]; dy=e[1]-s[1]; ex=b[0]-a[0]; ey=b[1]-a[1]
      den=dx*ey-dy*ex
      return e if den.abs<1.0e-9
      t=((a[0]-s[0])*ey-(a[1]-s[1])*ex)/den
      [s[0]+t*dx,s[1]+t*dy]
    end

    def convex?(poly)
      return false if poly.length<3
      signs=[]
      poly.each_index do |i|
        c=cross2(poly[i],poly[(i+1)%poly.length],poly[(i+2)%poly.length])
        signs << c unless c.abs<1.0e-7
      end
      !signs.empty? && (signs.all?{|v|v>=0} || signs.all?{|v|v<=0})
    end

    def clip_polygon(subject,clip)
      return [] unless convex?(subject) && convex?(clip)
      orient=signed_area(clip)>=0 ? 1.0 : -1.0
      output=subject
      clip.each_index do |i|
        a=clip[i]; b=clip[(i+1)%clip.length]; input=output; output=[]
        break if input.empty?
        s=input[-1]
        input.each do |e|
          ein=cross2(a,b,e)*orient>=-1.0e-7
          sin=cross2(a,b,s)*orient>=-1.0e-7
          if ein
            output << intersection(s,e,a,b) unless sin
            output << e
          elsif sin
            output << intersection(s,e,a,b)
          end
          s=e
        end
      end
      output
    end

    def face_data(owner,face,tr=owner.transformation)
      pts=face.outer_loop.vertices.map{|v|v.position.transform(tr)}
      return nil if pts.length<3
      normal=face.normal.transform(tr).normalize
      u=pts[1]-pts[0]; return nil if u.length<1.0e-6
      u.normalize!; v=normal.cross(u).normalize
      coords=pts.map{|p|d=p-pts[0];[d.dot(u),d.dot(v)]}
      return nil unless convex?(coords)
      {owner:owner,face:face,points:pts,origin:pts[0],normal:normal,u:u,v:v,coords:coords}
    end

    def contact_pairs(reference,others)
      ref_faces=reference.definition.entities.grep(Sketchup::Face).filter_map{|f|face_data(reference,f)}
      other_faces=others.flat_map{|o|o.definition.entities.grep(Sketchup::Face).filter_map{|f|face_data(o,f)}}
      pairs=[]
      ref_faces.each do |a|
        other_faces.each do |b|
          next unless a[:normal].dot(b[:normal]) < -0.995
          next if (b[:origin]-a[:origin]).dot(a[:normal]).abs>TOLERANCE
          projected=b[:points].map{|p|d=p-a[:origin];[d.dot(a[:u]),d.dot(a[:v])]}
          overlap=clip_polygon(a[:coords],projected)
          next if overlap.length<3
          us=overlap.map(&:first); vs=overlap.map(&:last)
          bounds=[us.min,us.max,vs.min,vs.max]
          next if bounds[1]-bounds[0]<MIN_OVERLAP || bounds[3]-bounds[2]<MIN_OVERLAP
          world=overlap.map{|uv|a[:origin].offset(a[:u],uv[0]).offset(a[:v],uv[1])}
          pairs << {face_data:a,other:b,polygon_2d:overlap,boundary:world,bounds:bounds}
        end
      end
      pairs
    end

    class Tool
      def initialize(items)
        @model=Sketchup.active_model; @reference=items.first; @others=items[1..-1]
        @pairs=HorizontalLink.contact_pairs(@reference,@others); @active_pair=nil
        @preview=[]; @hover_face=nil; @dialog=nil
        @params={'name'=>'LIEN_KET_NGANG','spacing'=>96.0,'edge'=>40.0,'count'=>2,
          'fastener_diameter'=>8.0,'dowel_diameter'=>8.0,'hole_pair_spacing'=>32.0}
      end

      def activate
        if @pairs.empty?
          UI.messagebox('Không tìm thấy vùng tiếp xúc phẳng đối diện. Công cụ hiện hỗ trợ mặt đa giác lồi; hãy chọn tấm chuẩn trước.')
          @model.select_tool(nil); return
        end
        @active_pair=@pairs.first; rebuild_preview; show_dialog
        Sketchup.set_status_text('Tấm chọn đầu tiên là TẤM CHUẨN. SHIFT + click mặt trên tấm chuẩn để chọn vùng gia công; chỉ xác nhận mới ghi đường CNC.',SB_PROMPT)
      rescue StandardError=>e
        UI.messagebox("LIÊN KẾT NGANG: #{e.class}: #{e.message}"); @model.select_tool(nil)
      end

      def onMouseMove(_flags,x,y,view)
        @hover_face=nil; ph=view.pick_helper; ph.do_pick(x,y)
        ph.count.times do |i|
          path=ph.path_at(i); face=path && path.last
          next unless face.is_a?(Sketchup::Face) && path.reverse.include?(@reference)
          data=HorizontalLink.face_data(@reference,face,ph.transformation_at(i)); next unless data
          pair=@pairs.find{|p|p[:face_data][:face]==face}; next unless pair
          @hover_face=pair; break
        end
        view.invalidate
      rescue StandardError
        @hover_face=nil
      end

      def onLButtonDown(flags,_x,_y,view)
        return unless (flags & CONSTRAIN_MODIFIER_MASK)!=0
        return UI.beep unless @hover_face
        @active_pair=@hover_face; rebuild_preview; view.invalidate
        Sketchup.set_status_text('Đã chọn mặt gia công trên tấm chuẩn; biên dạng giao và vị trí lỗ đã cập nhật.',SB_PROMPT)
      end

      def show_dialog
        html=<<~HTML
          <!doctype html><html><head><meta charset="utf-8"><style>
          body{font:13px Arial;padding:13px;color:#263238}h3{margin:0 0 8px}.hint{font-size:11px;color:#586a76;line-height:1.4}
          .grid{display:grid;grid-template-columns:1fr 112px;gap:8px;align-items:center}
          input{width:100%;box-sizing:border-box;padding:6px;border:1px solid #bbc5ce;border-radius:4px}
          button{padding:9px 10px;border:0;border-radius:5px;background:#1769aa;color:white;cursor:pointer}.secondary{background:#687782}
          .row{display:flex;gap:7px;margin-top:13px}</style></head><body>
          <h3>LIÊN KẾT NGANG · 1.9.565</h3>
          <p class="hint">Tấm chọn đầu tiên là tấm chuẩn. SHIFT + click mặt trên tấm chuẩn để đổi vùng gia công. Preview gồm biên dạng giao và cặp lỗ CNC.</p>
          <div class="grid">
          <label>Tên liên kết</label><input id="name" value="LIEN_KET_NGANG">
          <label>Cách mép (mm)</label><input id="edge" type="number" min="5" value="40">
          <label>Khoảng cách cụm (mm)</label><input id="spacing" type="number" min="10" value="96">
          <label>Số cụm</label><input id="count" type="number" min="1" max="12" value="2">
          <label>ĐK lỗ bắt (mm)</label><input id="fastener_diameter" type="number" min="2" value="8">
          <label>ĐK lỗ chốt (mm)</label><input id="dowel_diameter" type="number" min="2" value="8">
          <label>Tâm lỗ bắt–chốt (mm)</label><input id="hole_pair_spacing" type="number" min="5" value="32"></div>
          <div class="row"><button onclick="apply()">CẬP NHẬT PREVIEW</button><button onclick="confirmLink()">TẠO ĐƯỜNG GIA CÔNG</button><button class="secondary" onclick="sketchup.cancel()">ĐÓNG</button></div>
          <script>function values(){return {name:document.getElementById('name').value,edge:document.getElementById('edge').value,spacing:document.getElementById('spacing').value,count:document.getElementById('count').value,fastener_diameter:document.getElementById('fastener_diameter').value,dowel_diameter:document.getElementById('dowel_diameter').value,hole_pair_spacing:document.getElementById('hole_pair_spacing').value};}function apply(){sketchup.update(values());}function confirmLink(){sketchup.confirm(values());}</script>
          </body></html>
        HTML
        @dialog=UI::HtmlDialog.new(dialog_title:'LIÊN KẾT NGANG',preferences_key:'TT_HorizontalLink_19565',width:470,height:430,resizable:false,style:UI::HtmlDialog::STYLE_DIALOG)
        @dialog.set_html(html)
        @dialog.add_action_callback('update'){|_c,d|update_params(d)}
        @dialog.add_action_callback('confirm'){|_c,d|update_params(d);commit}
        @dialog.add_action_callback('cancel'){|_c|@model.select_tool(nil)}
        @dialog.set_on_closed{@model.select_tool(nil) if @model.tools.active_tool==self}
        @dialog.show
      end

      def update_params(d)
        @params['name']=d['name'].to_s.strip.gsub(/[^a-zA-Z0-9_-]+/,'_')[0,48]
        @params['edge']=[[d['edge'].to_f,5.0].max,500.0].min
        @params['spacing']=[[d['spacing'].to_f,10.0].max,1000.0].min
        @params['count']=[[d['count'].to_i,1].max,12].min
        @params['fastener_diameter']=[[d['fastener_diameter'].to_f,2.0].max,30.0].min
        @params['dowel_diameter']=[[d['dowel_diameter'].to_f,2.0].max,30.0].min
        @params['hole_pair_spacing']=[[d['hole_pair_spacing'].to_f,5.0].max,100.0].min
        rebuild_preview; @model.active_view.invalidate
        Sketchup.set_status_text("Preview #{@preview.length} cụm / #{@preview.length*2} lỗ.",SB_PROMPT)
      end

      def inside?(point,poly)
        x,y=point; inside=false; j=poly.length-1
        poly.each_with_index do |p,i|
          q=poly[j]
          if ((p[1]>y)!=(q[1]>y)) && x < (q[0]-p[0])*(y-p[1])/(q[1]-p[1])+p[0]
            inside=!inside
          end
          j=i
        end
        inside
      end

      def rebuild_preview
        @preview=[]; return unless @active_pair
        d=@active_pair[:face_data]; poly=@active_pair[:polygon_2d]
        lo,hi,lv,hv=@active_pair[:bounds]; edge=@params['edge']/25.4
        half=@params['hole_pair_spacing']/50.8
        return if hi-lo<=2*edge || hv-lv<=2*half
        count=@params['count']
        if count==1
          positions=[(lo+hi)*0.5]
        else
          pitch=@params['spacing']/25.4; total=pitch*(count-1)
          first=[[((lo+hi-total)*0.5),lo+edge].max,hi-edge-total].min
          positions=(0...count).map{|i|first+i*pitch}
        end
        center=(lv+hv)*0.5
        positions.each do |u|
          next if u<lo+edge || u>hi-edge
          a=[u,center-half]; b=[u,center+half]
          next unless inside?(a,poly) && inside?(b,poly)
          @preview << {fastener:d[:origin].offset(d[:u],a[0]).offset(d[:v],a[1]),
            dowel:d[:origin].offset(d[:u],b[0]).offset(d[:v],b[1]),normal:d[:normal],u:d[:u],v:d[:v]}
        end
      end

      def circle_points(center,u,v,diameter)
        r=diameter/50.8
        (0...40).map{|i|a=2*Math::PI*i/40;center.offset(u,Math.cos(a)*r).offset(v,Math.sin(a)*r)}
      end

      def draw(view)
        view.drawing_color=Sketchup::Color.new(255,180,20); view.line_width=3
        view.draw(GL_LINE_LOOP,@hover_face[:boundary]) if @hover_face
        return unless @active_pair
        view.drawing_color=Sketchup::Color.new(20,135,255); view.line_width=2
        view.draw(GL_LINE_LOOP,@active_pair[:boundary])
        @preview.each do |m|
          view.draw(GL_LINE_LOOP,circle_points(m[:fastener],m[:u],m[:v],@params['fastener_diameter']))
          view.draw(GL_LINE_LOOP,circle_points(m[:dowel],m[:u],m[:v],@params['dowel_diameter']))
        end
      end

      def commit
        raise 'Không có vị trí lỗ hợp lệ; hãy giảm cách mép hoặc khoảng cách tâm lỗ.' if @preview.empty?
        name=@params['name']; raise 'Hãy nhập tên liên kết.' if name.empty?
        tag_name="ABF_ TD_#{name}"; instance_name="ABF_ TD-#{name}"; started=false
        @model.start_operation('TRẦN TUẤN - Liên Kết Ngang 1.9.565',true); started=true
        tag=@model.layers[tag_name] || @model.layers.add(tag_name)
        group=@model.active_entities.add_group; group.name=instance_name; group.layer=tag
        group.set_attribute(DICT,'name',name); group.set_attribute(DICT,'tag',tag_name)
        group.set_attribute(DICT,'reference_board_pid',@reference.persistent_id)
        %w[spacing edge fastener_diameter dowel_diameter hole_pair_spacing].each{|k|group.set_attribute(DICT,k+'_mm',@params[k])}
        group.set_attribute(DICT,'cluster_count',@preview.length)
        boundary=@active_pair[:boundary]
        group.entities.add_edges(boundary+[boundary.first]).each{|e|e.set_attribute(DICT,'machining_line',true);e.set_attribute(DICT,'line_type','CONTACT_INTERSECTION')}
        @preview.each_with_index do |m,i|
          [[:fastener,@params['fastener_diameter'],'FASTENER_HOLE'],[:dowel,@params['dowel_diameter'],'DOWEL_HOLE']].each do |key,diam,kind|
            group.entities.add_circle(m[key],m[:normal],diam/25.4*0.5,40).each do |e|
              e.set_attribute(DICT,'machining_line',true);e.set_attribute(DICT,'line_type',kind);e.set_attribute(DICT,'cluster_index',i+1)
            end
          end
        end
        @model.commit_operation; started=false
        @dialog.close if @dialog; @dialog=nil; @model.select_tool(nil)
        Sketchup.set_status_text("Đã tạo #{instance_name}: biên dạng giao và #{@preview.length*2} đường lỗ CNC. Tag #{tag_name}. Ctrl+Z hoàn tác.",SB_PROMPT)
      rescue StandardError=>e
        @model.abort_operation if started
        UI.messagebox("Không tạo được đường gia công: #{e.class}: #{e.message}")
      end

      def onCancel(_reason,view)
        @dialog.close if @dialog; @dialog=nil; @model.select_tool(nil); view.invalidate
      end
      def deactivate(view)
        @dialog.close if @dialog && @dialog.visible?; @dialog=nil; view.invalidate
      end
    end
  end
end
