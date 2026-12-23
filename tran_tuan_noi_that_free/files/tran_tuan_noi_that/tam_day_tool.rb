# encoding: UTF-8
# TẠO ĐÁY RÃNH LÙA & XÀ CHÂN - giữ workflow dựng 3 điểm của người dùng.
module TranTuanNoiThat
  module TamDay
    extend self

    def run
      labels = ['Chiều cao chân H (mm):','Độ dày ván T (mm):','Trừ hồi 2 bên trái/phải (mm):','Đáy thụt lùi mép trước (mm):','Lùi chân trước / sau (VD 0,0):','SL xà chia bên trong:','Kiểu rãnh lùa trên đáy:','Rãnh cách mép trước đáy (mm):','Rãnh cách 2 đầu trái/phải (mm):','Rộng x Sâu rãnh (VD 10x7):','Khoảng cách 2 rãnh (mm):']
      defaults = [100.0,17.5,17.5,0.0,'0,0',2,'Rãnh đôi cửa lùa (2 rãnh)',15.0,0.0,'10x7',25.0]
      lists = ['','','','','','', 'Không rãnh (Đáy trơn)|Rãnh đơn (1 rãnh)|Rãnh đôi cửa lùa (2 rãnh)','','','','']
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
      raise 'H và T phải lớn hơn 0.' if h <= 0 || t <= 0
      raise 'Các khoảng lùi/thông số rãnh không được âm.' if [sd,bfb,sbf,sbb,go,ge,gw,gd,spacing].any? { |v| v < 0 }
      raise 'Rộng và sâu rãnh phải lớn hơn 0.' if !mode.start_with?('Không') && (gw <= 0 || gd <= 0)

      klass = Class.new do
        def initialize(h,t,sd,bfb,sbf,sbb,nd,mode,go,ge,gw,gd,spacing)
          @h,@t,@sd,@bfb,@sbf,@sbb,@nd = h,t,sd,bfb,sbf,sbb,nd
          @mode,@go,@ge,@gw,@gd,@spacing = mode,go,ge,gw,gd,spacing
          @points=[]; @ip=Sketchup::InputPoint.new
          Sketchup.status_text='Click Điểm 1: Góc HỒI TRÁI ĐẰNG SAU...'
        end
        def onMouseMove(_f,x,y,v); @ip.pick(v,x,y); v.invalidate; end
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
            root=m.active_entities.add_group;root.name='Cum_Day_Xa_Chan'
            origin=p1.offset(l,@sd).offset(d,@bfb);tr=Geom::Transformation.axes(origin,l,d,up)
            box=lambda do |g,x1,y1,z1,x2,y2,z2|
              face=g.entities.add_face(Geom::Point3d.new(x1,y1,z1),Geom::Point3d.new(x2,y1,z1),Geom::Point3d.new(x2,y2,z1),Geom::Point3d.new(x1,y2,z1))
              raise 'Không tạo được mặt phôi.' unless face
              face.reverse! if face.normal.z<0
              face.pushpull(z2-z1)
            end
            bottom=root.entities.add_group
            bottom.name='ABF_TAM_DAY_RANH_LUA'
            board_tag=m.layers['ABF_TAM_DAY']||m.layers.add('ABF_TAM_DAY')
            bottom.layer=board_tag
            bottom.set_attribute('ABF','is-board',true)
            bottom.set_attribute('ABF','board-type','TAM_DAY_RANH_LUA')
            box.call(bottom,0,0,@h,length,depth,@h+@t)
            bottom.transform!(tr)

            # Gắn nhãn trực tiếp cho tấm đáy theo chuẩn ABF_Label.
            # Không xóa/recreate Layer cũ để tránh làm mất nhãn của các tấm khác.
            label_tag=m.layers['ABF_Label']||m.layers.add('ABF_Label')
            label_tag.visible=true
            board_index=1
            m.entities.each do |entity|
              next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
              value=entity.get_attribute('ABF','board-index').to_i
              board_index=[board_index,value+1].max if entity.get_attribute('ABF','is-board')==true
            end
            bottom.set_attribute('ABF','board-index',board_index)
            bottom.set_attribute('ABF','label-rotation',0)
            label=bottom.entities.add_group
            label.name='_ABF_Label'
            label.layer=label_tag
            base_height=10.mm
            label_text="#{board_index} - #{bottom.name}"
            label.entities.add_3d_text(label_text,TextAlignCenter,'Arial',false,false,base_height,0.0,0.0,true,0.0)
            raw_bounds=label.bounds
            raw_width=[raw_bounds.width,0.1.mm].max
            raw_height=[raw_bounds.height,0.1.mm].max
            scale_x=(length*0.65)/raw_width
            scale_y=(depth*0.35)/raw_height
            max_scale=22.mm/base_height
            label_scale=[scale_x,scale_y,max_scale].min
            label.entities.transform_entities(
              Geom::Transformation.translation(ORIGIN-raw_bounds.center),
              label.entities.to_a
            )
            label.entities.transform_entities(
              Geom::Transformation.scaling(label_scale),
              label.entities.to_a
            )
            label_origin=Geom::Point3d.new(length/2.0,depth/2.0,@h+@t+0.2.mm)
            label.transformation=Geom::Transformation.axes(
              label_origin,Geom::Vector3d.new(1,0,0),
              Geom::Vector3d.new(0,1,0),Geom::Vector3d.new(0,0,1)
            )
            label.set_attribute('ABF','is-label',true)
            label.set_attribute('ABF','board-index',board_index)
            label.set_attribute('ABF','label-width',label.bounds.width.to_f)
            label.set_attribute('ABF','label-height',label.bounds.height.to_f)
            label.set_attribute('ABF','label-scale',(base_height*label_scale).to_f)

            unless @mode.start_with?('Không')
              # Cutting Line được tạo TRỰC TIẾP trong entities của tấm đáy,
              # cùng cấp với Face. SketchUp sẽ chia Face mặt trên bằng 4 cạnh kín;
              # tuyệt đối không đặt trong Group con rời/coplanar.
              cut_tag=m.layers['ABF_cuttingLines']||m.layers.add('ABF_cuttingLines')
              bottom.set_attribute('ABF','has-cutting-lines',true)
              bottom.set_attribute('ABF','cutting-group-name','_ABF_cuttingLines')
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
                loop_edges.each do |edge|
                  edge.layer=cut_tag
                  edge.set_attribute('ABF','is-cutting-lines',true)
                  edge.set_attribute('ABF','cut-depth',@gd.to_mm.round(2))
                  edge.set_attribute('ABF','cut-width',@gw.to_mm.round(2))
                  edge.set_attribute('ABF','closed-profile',true)
                  edge.set_attribute('ABF','machining-face','TOP')
                  edge.set_attribute('ABF','source-board','ABF_TAM_DAY_RANH_LUA')
                end
              end
              top_faces=bottom.entities.grep(Sketchup::Face).select do |face|
                face.valid? && face.normal.z > 0.9 &&
                  (face.vertices.map { |vertex| vertex.position.z }.max - (@h+@t)).abs < 0.5.mm
              end
              raise 'Cutting Line chưa chia được Face gia công phía trên.' if top_faces.empty?
              top_faces.each do |face|
                face.set_attribute('ABF','machining-face',true)
                face.set_attribute('ABF','is-machining-face',true)
                face.set_attribute('ABF','board-name','ABF_TAM_DAY_RANH_LUA')
              end
            end
            if @h>1.mm
              front=root.entities.add_group;front.name='Xa_Chan_Truoc';box.call(front,0,@sbf,0,length,@sbf+@t,@h);front.transform!(tr)
              by=depth-@sbb-@t
              rear=root.entities.add_group;rear.name='Xa_Chan_Sau';box.call(rear,0,by,0,length,by+@t,@h);rear.transform!(tr)
              y1=@sbf+@t;y2=by
              if y2-y1>5.mm && length>2*@t+10.mm
                left=root.entities.add_group;left.name='Xa_Chan_Trai';box.call(left,0,y1,0,@t,y2,@h);left.transform!(tr)
                right=root.entities.add_group;right.name='Xa_Chan_Phai';box.call(right,length-@t,y1,0,length,y2,@h);right.transform!(tr)
                if @nd>0
                  step=(length-@t)/(@nd+1).to_f
                  (1..@nd).each{|i|x=i*step;g=root.entities.add_group;g.name="Xa_Chia_Giua_#{i}";box.call(g,x,y1,0,x+@t,y2,@h);g.transform!(tr)}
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
      Sketchup.active_model.select_tool(klass.new(h,t,sd,bfb,sbf,sbb,nd,mode,go,ge,gw,gd,spacing))
      true
    rescue StandardError => e
      UI.messagebox("Không thể khởi chạy Tạo Đáy Rãnh Lùa & Xà Chân:\n#{e.message}")
      false
    end
  end
end
