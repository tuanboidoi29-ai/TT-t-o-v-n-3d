# encoding: UTF-8
require 'sketchup.rb'
require 'json'
module TranTuanNoiThat
  module HingeTool
    extend self
    KEY='TT_HINGE_SETTINGS'.freeze
    DEFAULTS={'instance'=>'ABF_BANLE_A','tag'=>'BL_A','cup_type'=>'Bản lề bật thẳng','cup_diameter'=>35.0,'cup_depth'=>12.0,'edge_offset'=>4.0,'top_margin'=>100.0,'bottom_margin'=>100.0,'count'=>2}
    def settings
      saved=JSON.parse(TranTuanNoiThat.setting(KEY,'{}').to_s) rescue {}
      DEFAULTS.merge(saved)
    end
    def save_settings(values)
      s=settings.merge(values.transform_keys(&:to_s))
      s['cup_diameter']=[[s['cup_diameter'].to_f,10].max,80].min
      s['cup_depth']=[[s['cup_depth'].to_f,2].max,30].min
      s['count']=[[s['count'].to_i,1].max,20].min
      TranTuanNoiThat.save_setting(KEY,JSON.generate(s))
      s
    end
    def show_settings
      s=settings
      html=<<~HTML
      <!doctype html><html><meta charset="utf-8"><style>
      body{font:14px Arial;background:#f3f5f8;padding:16px;color:#223}h2{color:#174f7a}
      label{display:block;font-weight:bold;margin:10px 0 4px}input,select{width:100%;box-sizing:border-box;padding:8px;border:1px solid #bbc7d3;border-radius:5px}
      button{margin-top:16px;padding:10px 18px;background:#1769aa;color:white;border:0;border-radius:5px}
      </style><body><h2>CÀI ĐẶT TẠO BẢN LỀ</h2>
      <label>Mẫu bản lề</label><select id="cup_type"><option>Bản lề bật thẳng</option><option>Bản lề cong vừa</option><option>Bản lề cong nhiều</option></select>
      <label>Instance</label><input id="instance"><label>Layer / Tag</label><input id="tag">
      <label>Đường kính cốc (mm)</label><input id="cup_diameter" type="number">
      <label>Độ sâu cốc mô phỏng (mm)</label><input id="cup_depth" type="number">
      <label>Khoảng hở từ mép cánh đến mép ngoài cốc (mm)</label><input id="edge_offset" type="number">
      <label>Cách mép trên (mm)</label><input id="top_margin" type="number">
      <label>Cách mép dưới (mm)</label><input id="bottom_margin" type="number">
      <label>Số lượng bản lề</label><input id="count" type="number" min="1" max="20">
      <button onclick="save()">LƯU MẪU / CÀI ĐẶT</button>
      <script>const d=#{JSON.generate(s)};Object.keys(d).forEach(k=>{let e=document.getElementById(k);if(e)e.value=d[k]});
      function save(){let v={};Object.keys(d).forEach(k=>{let e=document.getElementById(k);if(e)v[k]=e.value});sketchup.save(JSON.stringify(v));}</script>
      </body></html>
      HTML
      dlg=UI::HtmlDialog.new(dialog_title:'CÀI ĐẶT TẠO BẢN LỀ',preferences_key:'TT_HINGE_SETTINGS',width:400,height:620,style:UI::HtmlDialog::STYLE_DIALOG)
      dlg.set_html(html)
      dlg.add_action_callback('save'){|_c,json|save_settings(JSON.parse(json));dlg.execute_script("alert('Đã lưu cài đặt bản lề')")}
      dlg.show
      @dialog=dlg
    end
    def activate;Sketchup.active_model.select_tool(Tool.new);end
    class Tool
      def activate
        @s=HingeTool.settings
        @count=@s['count'].to_i
        @edge=@points=@axes=nil
        Sketchup.status_text='TẠO BẢN LỀ: Rê lên mặt cánh để tự nhận cạnh gần nhất · / tăng số lượng · Click đánh dấu · TAB cài đặt · ESC thoát.'
      end
      def onMouseMove(_f,x,y,view)
        ph=view.pick_helper
        ph.do_pick(x,y,10)
        @edge=@points=@axes=nil
        found=false

        ph.count.times do |i|
          path=ph.path_at(i)
          next unless path

          # Tích lũy transform của toàn bộ Group/Component lồng nhau.
          tr=Geom::Transformation.new
          path.each do |item|
            tr=tr*item.transformation if item.respond_to?(:transformation)
          end

          face=path.reverse.find{|item|item.is_a?(Sketchup::Face)&&item.valid?}
          picked_edges=path.reverse.select{|item|item.is_a?(Sketchup::Edge)&&item.valid?}
          unless face
            face=picked_edges.flat_map{|e|e.faces}.select(&:valid?).max_by{|f|f.area}
          end
          next unless face&&face.valid?

          # Luôn xét TẤT CẢ cạnh bao của mặt cánh. Không bắt buộc con trỏ
          # phải nằm sát cạnh; chỉ cần PickHelper nhận ra mặt cánh.
          ranked=face.edges.select(&:valid?).map do |e|
            p1=view.screen_coords(e.start.position.transform(tr))
            p2=view.screen_coords(e.end.position.transform(tr))
            dx=p2.x-p1.x
            dy=p2.y-p1.y
            den=dx*dx+dy*dy
            t=den<=0.0 ? 0.0 : [[((x-p1.x)*dx+(y-p1.y)*dy)/den,0.0].max,1.0].min
            dist=Math.sqrt((x-(p1.x+t*dx))**2+(y-(p1.y+t*dy))**2)
            [dist,e]
          end
          nearest=ranked.min_by{|item|item[0]}
          next unless nearest
          edge=nearest[1]

          a=edge.start.position.transform(tr)
          b=edge.end.position.transform(tr)
          edge_axis=b-a
          len=edge_axis.length.to_mm
          next if len<=0.001

          top=@s['top_margin'].to_f
          bottom=@s['bottom_margin'].to_f
          usable=len-top-bottom
          next if usable<=0.0

          edge_axis.normalize!
          normal=face.normal.transform(tr)
          normal.normalize!
          midpoint=Geom::Point3d.new((a.x+b.x)/2.0,(a.y+b.y)/2.0,(a.z+b.z)/2.0)
          verts=face.vertices.map{|v|v.position.transform(tr)}
          next if verts.empty?

          centroid=Geom::Point3d.new(
            verts.inject(0.0){|sum,p|sum+p.x}/verts.length,
            verts.inject(0.0){|sum,p|sum+p.y}/verts.length,
            verts.inject(0.0){|sum,p|sum+p.z}/verts.length
          )
          inward=centroid-midpoint
          inward=inward-normal*inward.dot(normal)
          inward=inward-edge_axis*inward.dot(edge_axis)
          next if inward.length<1.0e-6
          inward.normalize!

          # Bộ trục cục bộ vuông góc, giữ hướng đặt cốc vào phía trong mặt cánh.
          axis_x=edge_axis.clone
          axis_y=inward
          axis_z=axis_x.cross(axis_y)
          next if axis_z.length<1.0e-6
          axis_z.normalize!
          if axis_z.dot(normal)<0.0
            axis_x.reverse!
            axis_z.reverse!
          end

          count=[[@count,1].max,20].min
          @base_point=a
          @edge_direction=edge_axis
          @usable_length=usable.mm
          @top_margin=top.mm
          @points=(0...count).map do |j|
            offset=top.mm+(count==1 ? usable.mm/2.0 : usable.mm*j.to_f/(count-1))
            a.offset(edge_axis,offset)
          end
          @axes=[axis_x,axis_y,axis_z]
          @edge=edge
          found=true
          break
        end

        unless found
          Sketchup.status_text='TẠO BẢN LỀ: Đưa chuột lên mặt cánh để tự nhận cạnh gần nhất.'
        else
          Sketchup.status_text="TẠO BẢN LỀ: Đã nhận mặt cánh · #{@points.length} vị trí · Click để đánh dấu"
        end
        view.invalidate
      rescue StandardError=>err
        @edge=@points=@axes=nil
        Sketchup.status_text="TẠO BẢN LỀ: #{err.class}: #{err.message}"
        view.invalidate
      end

      def draw(view)
        return unless @points&&@axes
        x,y,z=@axes;r=@s['cup_diameter'].to_f.mm/2.0;off=@s['edge_offset'].to_f.mm
        @points.each do |p|
          c=p.offset(y,off+r)
          ring=(0..32).map{|i|ang=2*Math::PI*i/32.0;c.offset(x,Math.cos(ang)*r).offset(y,Math.sin(ang)*r)}
          view.drawing_color=Sketchup::Color.new(255,145,45);view.line_width=2;view.draw(GL_LINE_LOOP,ring)
        end
        view.draw_text(@points.first,"PREVIEW: #{@points.length} bản lề · Ø#{@s['cup_diameter']} mm")
      rescue StandardError
        nil
      end
      def onLButtonDown(_f,x,y,view)
        # Bắt buộc pick lại ngay tại tọa độ click để tránh dùng kết quả rê chuột cũ.
        onMouseMove(0,x,y,view)
        unless @points && @axes && @edge
          Sketchup.status_text='TẠO BẢN LỀ: Không nhận được mặt cánh tại vị trí click. Hãy rê chuột lên mặt cánh.'
          UI.messagebox('Chưa nhận diện được mặt cánh. Hãy rê chuột lên bề mặt tấm cánh, đợi Preview hiện ra rồi click.')
          return
        end
        model=Sketchup.active_model;model.start_operation('Đánh dấu bản lề',true)
        tag=model.layers[@s['tag']]||model.layers.add(@s['tag'])
        x,y,z=@axes
        @points.each_with_index do |p,i|
          center=p.offset(y,@s['edge_offset'].to_f.mm+@s['cup_diameter'].to_f.mm/2.0)
          g=model.active_entities.add_group;g.name="#{@s['instance']}_#{i+1}";g.layer=tag
          g.set_attribute('TT_HINGE','instance',@s['instance']);g.set_attribute('TT_HINGE','type',@s['cup_type']);g.set_attribute('TT_HINGE','index',i+1)
          g.transformation=Geom::Transformation.axes(center,x,y,z)
          radius=@s['cup_diameter'].to_f.mm/2
          circle=g.entities.add_circle(ORIGIN,Z_AXIS,radius,32);f=g.entities.add_face(circle);f.pushpull(-@s['cup_depth'].to_f.mm) if f
          g.entities.add_circle(ORIGIN,Z_AXIS,radius+2.mm,32)
        end
        model.set_attribute('TT_HINGE_STATS','last_count',@points.length)
        model.commit_operation
        UI.messagebox("Đã đánh dấu #{@points.length} bản lề · Tag #{@s['tag']}")
        view.invalidate
      rescue StandardError=>err
        model.abort_operation if model
        UI.messagebox("Lỗi tạo bản lề: #{err.message}")
      end
      def onKeyDown(key,_r,_f,view)
        if key==47 || key==191
          @count=[@count+1,20].min
          if @base_point && @edge_direction && @usable_length
            @points=(0...@count).map{|j|@base_point.offset(@edge_direction,@top_margin+(@count==1 ? @usable_length/2.0 : @usable_length*j.to_f/(@count-1)))}
            Sketchup.status_text="TẠO BẢN LỀ: preview #{@count} vị trí · Click để đánh dấu"
          end
        elsif key==VK_TAB
          HingeTool.show_settings;@s=HingeTool.settings;@count=@s['count'].to_i
        elsif key==VK_ESCAPE
          Sketchup.active_model.select_tool(nil)
        end
        view.invalidate
      end
      def onCancel(_r,view);Sketchup.status_text='Đã thoát TẠO BẢN LỀ.';view.invalidate;end
    end
  end
end
