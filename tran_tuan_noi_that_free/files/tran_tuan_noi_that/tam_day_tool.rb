# encoding: UTF-8
# TẠO ĐÁY RÃNH LÙA & XÀ CHÂN - giữ workflow dựng 3 điểm của người dùng.
module TranTuanNoiThat
  module TamDay
    extend self

    def run
      labels = ['Chiều cao chân H (mm):','Độ dày ván T (mm):','Trừ hồi 2 bên trái/phải (mm):','Đáy thụt lùi mép trước (mm):','Lùi chân trước / sau (VD 0,0):','SL xà chia bên trong:','Kiểu rãnh lùa trên đáy:','Rãnh cách mép trước đáy (mm):','Rãnh cách 2 đầu trái/phải (mm):','Rộng x Sâu rãnh (VD 10x7):','Khoảng cách 2 rãnh (mm):','Tên Instance Cutting Line:','Tên Layer / Tag đường rãnh:']
      defaults = [100.0,17.5,17.5,0.0,'0,0',2,'Rãnh đôi cửa lùa (2 rãnh)',15.0,0.0,'10x7',25.0,'ABF_Cutting Line','HANERANHLUA']
      lists = ['','','','','','', 'Không rãnh (Đáy trơn)|Rãnh đơn (1 rãnh)|Rãnh đôi cửa lùa (2 rãnh)','','','','','','','']
      a = UI.inputbox(labels, defaults, lists, 'Tạo Đáy Rãnh Lùa & Xà Chân')
      return false unless a
      h,t,sd,bfb = a[0].to_f.mm,a[1].to_f.mm,a[2].to_f.mm,a[3].to_f.mm
      feet = a[4].to_s.split(/[,;xX*]/)
      sbf,sbb = (feet[0] || '0').to_f.mm,(feet[1] || '0').to_f.mm
      nd = [[a[5].to_i,0].max,100].min
      mode,go,ge = a[6].to_s,a[7].to_f.mm,a[8].to_f.mm
      groove = a[9].to_s.split(/[*xX,]/)
      gw,gd = (groove[0] || '10').to_f.mm,(groove[1] || '7').to_f.mm
      spacing = a[10].to_f.mm
      instance_name = a[11].to_s.strip
      layer_name = a[12].to_s.strip
      raise 'Tên Instance và Layer/Tag không được để trống.' if instance_name.empty? || layer_name.empty?
      raise 'H và T phải lớn hơn 0.' if h <= 0 || t <= 0
      raise 'Các khoảng lùi/thông số rãnh không được âm.' if [sd,bfb,sbf,sbb,go,ge,gw,gd,spacing].any? { |v| v < 0 }
      raise 'Rộng và sâu rãnh phải lớn hơn 0.' if !mode.start_with?('Không') && (gw <= 0 || gd <= 0)

      klass = Class.new do
        def initialize(h,t,sd,bfb,sbf,sbb,nd,mode,go,ge,gw,gd,spacing,instance_name,layer_name)
          @h,@t,@sd,@bfb,@sbf,@sbb,@nd = h,t,sd,bfb,sbf,sbb,nd
          @mode,@go,@ge,@gw,@gd,@spacing = mode,go,ge,gw,gd,spacing
          @instance_name,@layer_name = instance_name,layer_name
          @points=[]; @ip=Sketchup::InputPoint.new
          Sketchup.status_text='Click Điểm 1: Góc HỒI TRÁI ĐẰNG SAU...'
        end
        def onMouseMove(_f,x,y,v); @ip.pick(v,x,y); v.invalidate; end
        # ESC quay lại bước chọn điểm đầu; TAB mở lại toàn bộ bảng thông số.
        def onKeyDown(key, _repeat, _flags, view)
          if key == 27
            @points.clear
            Sketchup.status_text='Đã quay lại bước chọn Điểm 1. Nhấn TAB để mở bảng thông số.'
            view.invalidate
            return true
          elsif key == 9
            edit_parameters(view)
            return true
          end
          false
        end
        def edit_parameters(view)
          labels=['Chiều cao chân H (mm):','Độ dày ván T (mm):','Trừ hồi 2 bên trái/phải (mm):','Đáy thụt lùi mép trước (mm):','Lùi chân trước / sau (VD 0,0):','SL xà chia bên trong:','Kiểu rãnh lùa trên đáy:','Rãnh cách mép trước đáy (mm):','Rãnh cách 2 đầu trái/phải (mm):','Rộng x Sâu rãnh (VD 10x7):','Khoảng cách 2 rãnh (mm):','Tên Instance Cutting Line:','Tên Layer / Tag đường rãnh:']
          vals=[@h.to_mm,@t.to_mm,@sd.to_mm,@bfb.to_mm,"#{@sbf.to_mm},#{@sbb.to_mm}",@nd,@mode,@go.to_mm,@ge.to_mm,"#{@gw.to_mm}x#{@gd.to_mm}",@spacing.to_mm,@instance_name,@layer_name]
          choices=['','','','','','', 'Không rãnh (Đáy trơn)|Rãnh đơn (1 rãnh)|Rãnh đôi cửa lùa (2 rãnh)','','','','','','','']
          a=UI.inputbox(labels,vals,choices,'Cài đặt / Thông số Đáy Rãnh Lùa')
          return unless a
          feet=a[4].to_s.split(/[,;xX*]/); groove=a[9].to_s.split(/[*xX,]/)
          h,t,sd,bfb=a[0].to_f.mm,a[1].to_f.mm,a[2].to_f.mm,a[3].to_f.mm
          sbf,sbb=(feet[0]||'0').to_f.mm,(feet[1]||'0').to_f.mm
          nd=[[a[5].to_i,0].max,100].min; mode,go,ge=a[6].to_s,a[7].to_f.mm,a[8].to_f.mm
          gw,gd=(groove[0]||'10').to_f.mm,(groove[1]||'7').to_f.mm; spacing=a[10].to_f.mm
          name,tag=a[11].to_s.strip,a[12].to_s.strip
          raise 'Tên Instance và Layer/Tag không được để trống.' if name.empty? || tag.empty?
          raise 'H và T phải lớn hơn 0.' if h<=0 || t<=0
          raise 'Các thông số lùi/rãnh không được âm.' if [sd,bfb,sbf,sbb,go,ge,gw,gd,spacing].any?{|v|v<0}
          raise 'Rộng và sâu rãnh phải lớn hơn 0.' if !mode.start_with?('Không') && (gw<=0 || gd<=0)
          @h,@t,@sd,@bfb,@sbf,@sbb,@nd=h,t,sd,bfb,sbf,sbb,nd
          @mode,@go,@ge,@gw,@gd,@spacing=mode,go,ge,gw,gd,spacing
          @instance_name,@layer_name=name,tag
          @points.clear
          Sketchup.status_text='Đã cập nhật thông số. Click Điểm 1 để bắt đầu lại.'
          view.invalidate
        rescue StandardError => e
          UI.messagebox("Thông số không hợp lệ: #{e.message}")
        end
        def rect(p0,p1,p2)
          axis=p1-p0; return nil if axis.length<1.mm
          perp=axis.normalize.cross(Geom::Vector3d.new(0,0,1)); return nil if perp.length<0.000001
          perp.normalize!; offset=(p2-p1).dot(perp); return nil if offset.abs<1.mm
          [p0,p1,p1.offset(perp,offset),p0.offset(perp,offset)]
        end
        def onLButtonDown(_f,x,y,v)
          @ip.pick(v,x,y); return unless @ip.valid?
          @points << @ip.position
          if @points.size==1
            Sketchup.status_text='Click Điểm 2: Bắt mép MẶT TRƯỚC hồi trái (Chiều sâu)...'
          elsif @points.size==2
            Sketchup.status_text='Click Điểm 3: Kéo sang phải chốt HỒI PHẢI (Click là tạo ngay)...'
          else
            begin
              build
              Sketchup.status_text='Đã tạo xong Đáy Rãnh Lùa & Xà Chân. Click Điểm 1 làm tiếp hoặc Space thoát.'
            rescue StandardError => e
              UI.messagebox("Không tạo được cụm đáy/xà chân:\n#{e.message}")
              Sketchup.status_text='Không tạo được. Click 3 điểm để thử lại.'
            ensure
              @points.clear
            end
          end
          v.invalidate
        end
        def draw(v)
          @ip.draw(v) if @ip.valid?
          if @points.size==1 && @ip.valid?
            v.drawing_color='cyan'; v.line_width=3; v.draw(GL_LINE_STRIP,[@points[0],@ip.position])
          elsif @points.size>=2 && @ip.valid?
            r=rect(@points[0],@points[1],@ip.position); return unless r
            p0,p1,p2=r[0],r[1],r[2]; up=Geom::Vector3d.new(0,0,1)
            d=(p0-p1).normalize; l=(p2-p1).normalize
            depth=p1.distance(p0)-@bfb; length=p1.distance(p2)-2*@sd
            v.drawing_color='yellow'; v.line_width=2; v.draw(GL_LINE_LOOP,r)
            return if depth<=10.mm || length<=10.mm
            base=p1.offset(l,@sd).offset(d,@bfb)
            b=[base.offset(up,@h),base.offset(up,@h).offset(d,depth),base.offset(up,@h).offset(d,depth).offset(l,length),base.offset(up,@h).offset(l,length)]
            top=b.map{|p|p.offset(up,@t)}
            v.drawing_color='lime';v.line_width=3;v.draw(GL_LINE_LOOP,b);v.draw(GL_LINE_LOOP,top);v.draw(GL_LINES,[b[0],top[0],b[1],top[1],b[2],top[2],b[3],top[3]])
            unless @mode.start_with?('Không') || length-2*@ge<=5.mm
              v.drawing_color='magenta';v.line_width=2
              count=@mode.start_with?('Rãnh đôi') ? 2 : 1
              count.times do |i|
                y=@go+i*@spacing; next unless y+@gw<depth
                a=top[0].offset(l,@ge).offset(d,y);c=top[0].offset(l,length-@ge).offset(d,y)
                v.draw(GL_LINE_LOOP,[a,c,c.offset(d,@gw),a.offset(d,@gw)])
              end
            end
            if @h>1.mm
              back=depth-@sbb-@t
              v.drawing_color='orange';v.line_width=2
              f=base.offset(d,@sbf);k=base.offset(d,back)
              v.draw(GL_LINE_LOOP,[f,f.offset(l,length),f.offset(l,length).offset(up,@h),f.offset(up,@h)])
              v.draw(GL_LINE_LOOP,[k,k.offset(l,length),k.offset(l,length).offset(up,@h),k.offset(up,@h)])
              if @nd>0 && back>@sbf+@t
                step=(length-@t)/(@nd+1).to_f
                (1..@nd).each{|i|x=i*step;a=base.offset(l,x).offset(d,@sbf+@t);b=base.offset(l,x).offset(d,back);v.draw(GL_LINES,[a,b,a.offset(up,@h),b.offset(up,@h)])}
              end
            end
          end
        end
        def build
          r=rect(@points[0],@points[1],@points[2]);raise 'Không xác định được mặt bằng từ 3 điểm.' unless r
          p0,p1,p2=r[0],r[1],r[2];up=Geom::Vector3d.new(0,0,1);d=(p0-p1).normalize;l=(p2-p1).normalize
          depth=p1.distance(p0)-@bfb;length=p1.distance(p2)-2*@sd
          raise 'Kích thước đáy sau khi trừ hồi/lùi không hợp lệ.' if depth<=10.mm || length<=10.mm
          raise 'Lùi chân trước/sau vượt quá chiều sâu.' if @sbf+@sbb+2*@t>=depth
          count=@mode.start_with?('Rãnh đôi') ? 2 : 1
          if !@mode.start_with?('Không')
            raise 'Vị trí rãnh vượt quá chiều sâu đáy.' if count.times.any?{|i|@go+i*@spacing+@gw>=depth}
            raise 'Khoảng cách đầu rãnh không hợp lệ.' if length-2*@ge<=5.mm
          end
          m=Sketchup.active_model;m.start_operation('Tạo Đáy Rãnh Lùa & Xà Chân',true)
          begin
            untagged=m.layers[0]
            groove_tag=m.layers[@layer_name]||m.layers.add(@layer_name)
            groove_tag.visible=true
            root=m.active_entities.add_group;root.name='Cum_Day_Xa_Chan';root.layer=untagged
            origin=p1.offset(l,@sd).offset(d,@bfb);tr=Geom::Transformation.axes(origin,l,d,up)
            box=lambda do |g,x1,y1,z1,x2,y2,z2|
              face=g.entities.add_face(Geom::Point3d.new(x1,y1,z1),Geom::Point3d.new(x2,y1,z1),Geom::Point3d.new(x2,y2,z1),Geom::Point3d.new(x1,y2,z1))
              raise 'Không tạo được mặt phôi.' unless face
              face.reverse! if face.normal.z<0
              face.pushpull(z2-z1)
            end
            bottom=root.entities.add_group
            bottom.name='tam day'
            bottom.layer=untagged
            bottom.set_attribute('ABF','is-board',true)
            bottom.set_attribute('ABF','board-type','TAM_DAY_RANH_LUA')
            bottom.set_attribute('ABF','board-name','tam day')
            bottom.set_attribute('ABF','board-instance-name','tam day')
            bottom.set_attribute('ABF','board-layer','Untagged')
            # Xóa dữ liệu nhãn cũ khỏi chính Group tấm đáy; không tạo ABF_Label.
            bottom.delete_attribute('ABF_Label')
            bottom.delete_attribute('ABF','ABF_Label')
            # Thuộc tính nhận diện gia công được lưu trực tiếp trên tấm đáy.
            bottom.set_attribute('ABF','has-cutting-lines',!@mode.start_with?('Không'))
            bottom.set_attribute('ABF','cutting-instance-name',@instance_name)
            bottom.set_attribute('ABF','cutting-object-name',@instance_name)
            bottom.set_attribute('ABF','cutting-layer',@layer_name)
            bottom.set_attribute('ABF','cutting-tag',@layer_name)
            bottom.set_attribute('ABF','cutting-line-type','GROOVE_SLIDING_DOOR')
            bottom.set_attribute('ABF','machining-face','TOP')
            box.call(bottom,0,0,@h,length,depth,@h+@t)
            bottom.transform!(tr)

            unless @mode.start_with?('Không')
              # Cutting Line được tạo TRỰC TIẾP trong entities của tấm đáy,
              # cùng cấp với Face. SketchUp sẽ chia Face mặt trên bằng 4 cạnh kín;
              # tuyệt đối không đặt trong Group con rời/coplanar.
              # Lưu thông tin Cutting Line trực tiếp trên cấu kiện tấm đáy
              # để các module xuất CNC/kiểm tra cấu kiện có thể đọc được.
              bottom.set_attribute('ABF','has-cutting-lines',true)
              bottom.set_attribute('ABF','cutting-group-name','_ABF_cuttingLines')
              bottom.set_attribute('ABF','cutting-instance-name',@instance_name)
              bottom.set_attribute('ABF','cutting-object-name',@instance_name)
              bottom.set_attribute('ABF','cutting-layer',@layer_name)
              bottom.set_attribute('ABF','cutting-tag',@layer_name)
              bottom.set_attribute('ABF','cutting-line-type','GROOVE_SLIDING_DOOR')
              bottom.set_attribute('ABF','cutting-line-count',count)
              bottom.set_attribute('ABF','machining-face','TOP')
              bottom.set_attribute('ABF','cut-depth',@gd.to_mm.round(2))
              bottom.set_attribute('ABF','cut-width',@gw.to_mm.round(2))
              bottom.set_attribute('ABF','closed-profile',true)
              count.times do |i|
                y=@go+i*@spacing
                a0=Geom::Point3d.new(@ge,y,@h+@t)
                a1=Geom::Point3d.new(length-@ge,y,@h+@t)
                a2=Geom::Point3d.new(length-@ge,y+@gw,@h+@t)
                a3=Geom::Point3d.new(@ge,y+@gw,@h+@t)
                loop_edges=bottom.entities.add_edges(a0,a1,a2,a3,a0)
                raise 'Không tạo được đường bao kín trực tiếp trên Face tấm đáy.' unless
                  loop_edges.length==4 && loop_edges.all?(&:valid?)
                loop_edges.each_with_index do |edge, edge_index|
                  edge.layer=groove_tag
                  edge.set_attribute('ABF','object-name',@instance_name)
                  edge.set_attribute('ABF','tag-rule',@layer_name)
                  edge.set_attribute('ABF','is-cutting-lines',true)
                  edge.set_attribute('ABF','cut-depth',@gd.to_mm.round(2))
                  edge.set_attribute('ABF','cut-width',@gw.to_mm.round(2))
                  edge.set_attribute('ABF','closed-profile',true)
                  edge.set_attribute('ABF','machining-face','TOP')
                  edge.set_attribute('ABF','source-board','tam day')
                end
              end
              # Tạo/nhận diện trực tiếp Face kín của từng rãnh từ 4 đỉnh.
              # Không phụ thuộc classify_point trên Face lớn sau khi add_edges,
              # vì SketchUp có thể chưa chia Face theo cách dò điểm ở một số hình học.
              count.times do |i|
                y=@go+i*@spacing
                a0=Geom::Point3d.new(@ge,y,@h+@t)
                a1=Geom::Point3d.new(length-@ge,y,@h+@t)
                a2=Geom::Point3d.new(length-@ge,y+@gw,@h+@t)
                a3=Geom::Point3d.new(@ge,y+@gw,@h+@t)
                groove_face=bottom.entities.add_face(a0,a1,a2,a3)
                unless groove_face && groove_face.valid?
                  center=Geom::Point3d.new((@ge+length-@ge)*0.5,y+@gw*0.5,@h+@t)
                  groove_face=bottom.entities.grep(Sketchup::Face).find do |face|
                    next false unless face.valid?
                    bb=face.bounds
                    next false unless center.x>=bb.min.x-0.1.mm && center.x<=bb.max.x+0.1.mm &&
                                      center.y>=bb.min.y-0.1.mm && center.y<=bb.max.y+0.1.mm
                    face.vertices.all? { |vertex| (vertex.position.z-(@h+@t)).abs<=0.5.mm }
                  end
                end
                raise "Không tạo/nhận diện được mặt kín rãnh số #{i+1}. Kiểm tra chiều rộng, khoảng cách và vị trí rãnh." unless groove_face && groove_face.valid?
                groove_face.reverse! if groove_face.normal.z < 0
                groove_face.pushpull(-@gd)
              end
              top_faces=bottom.entities.grep(Sketchup::Face).select do |face|
                face.valid? && face.normal.z > 0.9 &&
                  (face.vertices.map { |vertex| vertex.position.z }.max - (@h+@t)).abs < 0.5.mm
              end
              raise 'Cutting Line chưa chia được Face gia công phía trên.' if top_faces.empty?
              top_faces.each do |face|
                face.set_attribute('ABF','machining-face',true)
                face.set_attribute('ABF','is-machining-face',true)
                face.set_attribute('ABF','board-name','tam day')
              end
            end
            # Giữ nguyên chiều pháp tuyến Face do SketchUp tạo; không reverse toàn bộ mặt,
            # tránh làm mặt tấm bị lộn trong/ngoài.
            if @h>1.mm
              front=root.entities.add_group;front.name='Xa_Chan_Truoc';front.layer=untagged;box.call(front,0,@sbf,0,length,@sbf+@t,@h);front.transform!(tr)
              by=depth-@sbb-@t
              rear=root.entities.add_group;rear.name='Xa_Chan_Sau';rear.layer=untagged;box.call(rear,0,by,0,length,by+@t,@h);rear.transform!(tr)
              y1=@sbf+@t;y2=by
              if y2-y1>5.mm && length>2*@t+10.mm
                left=root.entities.add_group;left.name='Xa_Chan_Trai';left.layer=untagged;box.call(left,0,y1,0,@t,y2,@h);left.transform!(tr)
                right=root.entities.add_group;right.name='Xa_Chan_Phai';right.layer=untagged;box.call(right,length-@t,y1,0,length,y2,@h);right.transform!(tr)
                if @nd>0
                  step=(length-@t)/(@nd+1).to_f
                  (1..@nd).each{|i|x=i*step;g=root.entities.add_group;g.name="Xa_Chia_Giua_#{i}";g.layer=untagged;box.call(g,x,y1,0,x+@t,y2,@h);g.transform!(tr)}
                end
              end
            end
            m.commit_operation
          rescue StandardError,ScriptError
            m.abort_operation
            raise
          end
        end
      end
      Sketchup.active_model.select_tool(klass.new(h,t,sd,bfb,sbf,sbb,nd,mode,go,ge,gw,gd,spacing,instance_name,layer_name))
      true
    rescue StandardError => e
      UI.messagebox("Không thể khởi chạy Tạo Đáy Rãnh Lùa & Xà Chân:\n#{e.message}")
      false
    end
  end
end
