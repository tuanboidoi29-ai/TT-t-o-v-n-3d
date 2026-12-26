# encoding: UTF-8
require 'sketchup.rb'

module TranTuanNoiThat
  module LedGrooveTool
    extend self
    @offset_side = 30.0
    @offset_front = 30.0
    @width = 10.0
    @cutter_diameter = 6.0
    @name = 'ABF_'
    @tag_name = 'HANEN'
    @preview = true
    @led_color = 'Trắng'
    @brightness = 80

    def activate
      model = Sketchup.active_model
      # Không bắt buộc chọn Group trước: Tool tự lấy Group cha từ InstancePath
      # khi người dùng rê chuột lên Face của tấm.
      @owner = nil
      # Nap lai lan luot toan bo thong so da luu tu cac lan su dung truoc.
      @offset_side = Sketchup.read_default('TranTuanNoiThat_LED', 'offset_side', @offset_side).to_f
      @offset_front = Sketchup.read_default('TranTuanNoiThat_LED', 'offset_front', @offset_front).to_f
      @width = Sketchup.read_default('TranTuanNoiThat_LED', 'width', @width).to_f
      @cutter_diameter = Sketchup.read_default('TranTuanNoiThat_LED', 'cutter_diameter', @cutter_diameter).to_f
      @name = Sketchup.read_default('TranTuanNoiThat_LED', 'instance_name', @name).to_s
      @tag_name = Sketchup.read_default('TranTuanNoiThat_LED', 'tag_name', @tag_name).to_s
      @preview = Sketchup.read_default('TranTuanNoiThat_LED', 'preview', @preview) == true
      @led_color = Sketchup.read_default('TranTuanNoiThat_LED', 'led_color', @led_color).to_s
      @brightness = Sketchup.read_default('TranTuanNoiThat_LED', 'brightness', @brightness).to_i
      @settings = [@offset_side,@offset_front,@width,@cutter_diameter,@name,@tag_name,@preview ? 'Bật' : 'Tắt',@led_color,@brightness]
      labels = ['Cách 2 mép bên (mm):','Cách mép trước (mm):','Rộng rãnh LED (mm):','Đường kính dao CNC (mm) - bo 4 góc R=0.75*(D/2):','Tên Instance Group Cutting Line:','Layer / Tag (mặc định HANEN):','Mô phỏng LED:','Màu LED:','Cường độ sáng (%):']
      lists = ['', '', '', '', '', '', 'Bật|Tắt', 'Trắng|Vàng|Xanh dương|Đỏ|Xanh lá', '']
      a = UI.inputbox(labels,@settings,lists,'TẠO TIẾP DIỆN RÃNH LED')
      return unless a
      @offset_side,@offset_front,@width,@cutter_diameter = a[0].to_f,a[1].to_f,a[2].to_f,a[3].to_f
      @name = a[4].to_s.strip; @name = 'ABF_' if @name.empty?; @name = "ABF_#{@name}" unless @name.start_with?('ABF_')
      @tag_name = a[5].to_s.strip
      @preview = a[6] == 'Bật'; @led_color = a[7]; @brightness = [[a[8].to_i,0].max,100].min
      raise 'Thông số khoảng cách, chiều rộng và đường kính dao phải lớn hơn 0.' if [@offset_side,@offset_front,@width,@cutter_diameter].any? { |v| v <= 0 }
      raise 'Tên Instance và Tag không được để trống.' if @name.empty? || @tag_name.empty?
      # Luu ngay cac gia tri hop le vao SketchUp Preferences de lan sau tu nap lai.
      {
        'offset_side'=>@offset_side,
        'offset_front'=>@offset_front,
        'width'=>@width,
        'cutter_diameter'=>@cutter_diameter,
        'instance_name'=>@name,
        'tag_name'=>@tag_name,
        'preview'=>@preview,
        'led_color'=>@led_color,
        'brightness'=>@brightness
      }.each { |key,value| Sketchup.write_default('TranTuanNoiThat_LED',key,value) }
      @ip = Sketchup::InputPoint.new
      @face = nil
      @edge = nil
      model.select_tool(Tool.new)
    rescue StandardError => e
      UI.messagebox('RÃNH LED: ' + e.message)
    end

    def led_material(model)
      colors = {'Trắng'=>[255,255,235],'Vàng'=>[255,190,40],'Xanh dương'=>[40,130,255],'Đỏ'=>[255,40,40],'Xanh lá'=>[40,255,100]}
      rgb = colors[@led_color] || colors['Trắng']
      material = model.materials['TT_LED_PREVIEW'] || model.materials.add('TT_LED_PREVIEW')
      factor = @brightness / 100.0
      material.color = Sketchup::Color.new(*(rgb.map { |v| (v*factor).to_i }))
      material
    end

    class Tool
      # Helpers dung XYZ thuần de tranh SketchUp tu ep kieu Vector3d ngam.
      def tt_vec(x,y,z)
        Geom::Vector3d.new(x.to_f,y.to_f,z.to_f)
      end
      def tt_add(a,b)
        tt_vec(a.x+b.x,a.y+b.y,a.z+b.z)
      end
      def tt_sub(a,b)
        tt_vec(a.x-b.x,a.y-b.y,a.z-b.z)
      end
      def tt_scale(v,k)
        tt_vec(v.x*k.to_f,v.y*k.to_f,v.z*k.to_f)
      end
      def tt_dot(a,b)
        a.x*b.x+a.y*b.y+a.z*b.z
      end
      def tt_cross(a,b)
        tt_vec(a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x)
      end
      def tt_point(origin,*vectors)
        x=origin.x; y=origin.y; z=origin.z
        vectors.each { |v| x+=v.x; y+=v.y; z+=v.z }
        Geom::Point3d.new(x,y,z)
      end
      def activate
        Sketchup.status_text = 'RÃNH LED: Rê chuột lên BẤT KỲ mặt nào của đối tượng; mặt được nhận diện sẽ sáng lên. Click để tạo rãnh.'
      end
      def entities_for(instance)
        instance.is_a?(Sketchup::Group) ? instance.entities : instance.definition.entities
      end
      def contains_face?(instance,face)
        entities=entities_for(instance)
        return true if entities.to_a.include?(face)
        entities.each do |entity|
          next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
          return true if contains_face?(entity,face)
        end
        false
      rescue StandardError
        false
      end
      def detect_face_and_front_edge(view,x,y)
        # Dung PickHelper.path_at de lay day du InstancePath cua Face,
        # on dinh hon InputPoint#instance_path tren mot so ban SketchUp.
        picker=view.pick_helper
        picker.do_pick(x,y)
        face=nil
        path_items=[]
        picked_path=nil
        picker.count.times do |index|
          candidate_path=picker.path_at(index)
          next unless candidate_path
          items=candidate_path.to_a
          candidate_face=items.reverse.find { |item| item.is_a?(Sketchup::Face) }
          next unless candidate_face && candidate_face.valid?
          face=candidate_face
          path_items=items
          picked_path=candidate_path
          break
        end
        unless face
          ip=Sketchup::InputPoint.new
          ip.pick(view,x,y)
          return [nil,nil,nil] unless ip.valid? && ip.face
          face=ip.face
          picked_path=(ip.instance_path rescue nil)
          path_items=(picked_path.to_a rescue [])
        end
        @last_instance_path=Sketchup::InstancePath.new(path_items) unless path_items.empty?
        @last_path_items=path_items
        path_transform=path_items.empty? ? Geom::Transformation.new : Sketchup::InstancePath.new(path_items).transformation
        owner_index=path_items.rindex { |item| item.is_a?(Sketchup::Group) || item.is_a?(Sketchup::ComponentInstance) }
        owner=owner_index ? path_items[owner_index] : nil
        LedGrooveTool.instance_variable_set(:@owner,owner)
        best_edge=nil
        best_distance=nil
        face.edges.each do |edge|
          a=view.screen_coords(edge.start.position.transform(path_transform))
          b=view.screen_coords(edge.end.position.transform(path_transform))
          dx=b.x-a.x; dy=b.y-a.y
          denom=dx*dx+dy*dy
          next if denom<0.001
          t=[[(x-a.x)*dx+(y-a.y)*dy,0.0].max/denom,1.0].min
          px=a.x+t*dx; py=a.y+t*dy
          distance=Math.sqrt((x-px)**2+(y-py)**2)
          if best_distance.nil? || distance<best_distance
            best_distance=distance
            best_edge=edge
          end
        end
        [face,best_edge,@last_instance_path]
      rescue StandardError
        [nil,nil,nil]
      end
      # Tinh hinh hoc preview tu canh bien thuc cua Face; toa do local cua Face.
      # Tao 4 phuong an ranh, moi phuong an song song voi mot canh bien
      # (trai/phai/truoc/sau), tat ca nam tren cung mat Face.
      def groove_geometries(face, selected_edge)
        edges=face.outer_loop.edges
        raise 'Hay dua chuot vao mot canh bien cua Face.' unless selected_edge && edges.include?(selected_edge)
        raise "Face tham chieu phai co dung 4 canh bien (hien co #{edges.length})." unless edges.length==4
        pts=face.outer_loop.vertices.map { |v| v.position }
        raise 'Face khong du 4 dinh.' unless pts.length==4
        normal=tt_vec(face.normal.x,face.normal.y,face.normal.z)
        origin=pts.first
        data=edges.map do |edge|
          a=edge.start.position; b=edge.end.position
          vec=tt_vec(b.x-a.x,b.y-a.y,b.z-a.z)
          vec=tt_sub(vec,tt_scale(normal,tt_dot(vec,normal)))
          raise 'Canh bien Face co chieu dai bang 0.' if vec.length<=0.001
          vec.normalize!
          [edge,vec,a,b,a.distance(b)]
        end
        width=LedGrooveTool.instance_variable_get(:@width).mm
        inset=LedGrooveTool.instance_variable_get(:@offset_front).mm
        raise 'Chieu rong/cach mep ranh khong hop le.' if width<=0 || inset<0
        # Mat chu nhat hop le: tao 4 duong song song 4 canh, lui vao trong
        # theo phap tuyen mat Face va chieu dai giua hai goc.
        result=[]
        item=data.find { |entry| entry[0] == selected_edge }
        raise 'Khong nhan dien duoc canh dang hover.' unless item
        edge,dir,a,b,len=item
          inward=tt_cross(normal,dir)
          # Xac dinh huong lui vao trong bang tam Face.
          center=Geom::Point3d.new(pts.inject(0.0) { |sum,p| sum+p.x }/pts.length,
                                   pts.inject(0.0) { |sum,p| sum+p.y }/pts.length,
                                   pts.inject(0.0) { |sum,p| sum+p.z }/pts.length)
          mid=Geom::Point3d.new((a.x+b.x)/2.0,(a.y+b.y)/2.0,(a.z+b.z)/2.0)
          toward=tt_vec(center.x-mid.x,center.y-mid.y,center.z-mid.z)
          inward=tt_scale(inward,-1.0) if tt_dot(inward,toward)<0
          groove_start=tt_point(a,tt_scale(dir,inset),tt_scale(inward,inset))
          groove_end=tt_point(b,tt_scale(dir,-inset),tt_scale(inward,inset))
          p3=tt_point(groove_end,tt_scale(inward,width))
          p4=tt_point(groove_start,tt_scale(inward,width))
        result << [groove_start,groove_end,p3,p4]
        result
      end

      # Tao duong bao chu nhat bo 4 goc theo ban kinh dao R=D/2.
      # Moi goc la mot cung 90 do duoc chia thanh cac doan thang CNC lien tuc.
      def rounded_perimeter(points, radius)
        raise 'Khong du 4 dinh de bo goc.' unless points && points.length==4
        normal=tt_vec(0,0,0)
        # Mat phang da duoc xac dinh boi cac canh; dung phap tuyen Face.
        face=@face
        normal=tt_vec(face.normal.x,face.normal.y,face.normal.z)
        r=radius.to_f
        corners=[]
        4.times do |i|
          prev=points[(i-1)%4]; cur=points[i]; nxt=points[(i+1)%4]
          v1=tt_vec(prev.x-cur.x,prev.y-cur.y,prev.z-cur.z); v1.normalize!
          v2=tt_vec(nxt.x-cur.x,nxt.y-cur.y,nxt.z-cur.z); v2.normalize!
          l1=prev.distance(cur); l2=nxt.distance(cur)
          # R dao = D/2. Moi goc dung nua duong tron (cung 90 do),
          # khong duoc tu dong doi R thanh nua canh cua duong bao.
          # Chi chan khi cung bo vuot qua chieu dai canh ke.
          raise 'Ban kinh dao (D/2) vuot qua chieu dai canh duong bao.' if r>=l1 || r>=l2
          t1=tt_point(cur,tt_scale(v1,r))
          t2=tt_point(cur,tt_scale(v2,r))
          bis=tt_add(v1,v2)
          raise 'Khong tinh duoc tam bo goc.' if bis.length<0.000001
          bis.normalize!
          # Tam cung nam tren phan giua goc trong.
          denom=Math.sqrt([0.0,(1.0+tt_dot(v1,v2))*0.5].max)
          raise 'Goc bo khong hop le.' if denom<0.000001
          center=tt_point(cur,tt_scale(bis,r/denom))
          corners << [center,t1,t2]
        end
        result=[]
        corners.each do |center,p_start,p_end|
          va=tt_vec(p_start.x-center.x,p_start.y-center.y,p_start.z-center.z)
          vb=tt_vec(p_end.x-center.x,p_end.y-center.y,p_end.z-center.z)
          a1=Math.atan2(tt_dot(tt_cross(normal,va),normal),tt_dot(va,vb)) rescue 0.0
          # Goc cung nho nhat 90 do, noi suy theo truc phap tuyen.
          steps=6
          0.upto(steps) do |j|
            t=j.to_f/steps
            v=tt_add(tt_scale(va,1.0-t),tt_scale(vb,t))
            v.normalize!
            result << tt_point(center,tt_scale(v,r))
          end
        end
        result
      end
      def onMouseMove(_f,x,y,view)
        @hover_face,@hover_edge,@hover_point=detect_face_and_front_edge(view,x,y)
        @hover_transform=(@last_instance_path.transformation rescue Geom::Transformation.new)
        view.invalidate
      end
      def draw(view)
        return unless @hover_face && @hover_face.valid?
        tr=@hover_transform || Geom::Transformation.new
        face_pts=@hover_face.outer_loop.vertices.map { |v| v.position.transform(tr) }
        view.drawing_color=Sketchup::Color.new(0,220,255,45)
        view.draw(GL_POLYGON,face_pts) if face_pts.length>=3
        begin
          if @hover_edge && @hover_edge.valid?
            groove_sets=groove_geometries(@hover_face,@hover_edge)
            view.drawing_color=Sketchup::Color.new(255,70,0)
          view.line_width=3
          groove_sets.each do |groove_pts|
              view.draw(GL_LINE_LOOP,groove_pts.map { |p| p.transform(tr) })
            end
          end
        rescue StandardError
        end
        # Hien thi du 4 canh bien cua Face tham chieu; khong chi to canh gan chuot.
        if @hover_edge && @hover_edge.valid?
          view.drawing_color=Sketchup::Color.new(255,150,0)
          view.line_width=3
          a=@hover_edge.start.position.transform(tr); b=@hover_edge.end.position.transform(tr)
          view.draw(GL_LINES,[a,b])
        end
      rescue StandardError
      end
      def onLButtonDown(_f,x,y,view)
        face,edge,_point=detect_face_and_front_edge(view,x,y)
        unless face && edge
          UI.messagebox('Hãy rê chuột trực tiếp lên một mặt Face của đối tượng cần tạo rãnh, sau đó click.')
          return
        end
        @face=face
        @edge=edge
        create_groove
        @face=nil
        @edge=nil
        Sketchup.status_text='Đã tạo rãnh LED. Rê chuột lên vị trí khác trên mặt tấm và click để tạo tiếp.'
        view.invalidate
      rescue StandardError => e
        UI.messagebox('RÃNH LED: '+e.message)
      end
      def create_groove
        model = Sketchup.active_model
        owner = LedGrooveTool.instance_variable_get(:@owner)
        face = @face
        raise 'Không nhận diện được Face thuộc đối tượng.' unless face && face.valid?
        # Tạo Group rãnh ngay trong Entities sở hữu Face để tọa độ local khớp,
        # kể cả khi Face nằm trong Group/Component lồng bên trong Group cha.
        # Face#parent trả về ComponentDefinition hoặc Model, KHÔNG phải
        # Sketchup::Entities. Lấy collection Entities từ đối tượng cha.
        face_parent = face.parent
        path_items = (@last_path_items || [])
        owner_index = path_items.rindex { |item| item.is_a?(Sketchup::Group) || item.is_a?(Sketchup::ComponentInstance) }
        owner = owner_index ? path_items[owner_index] : nil
        raise 'Không xác định được Group tấm tham chiếu từ InstancePath.' unless owner && owner.valid?
        # Đưa Group CNC vào đúng Entities của Instance tấm đang được trỏ,
        # không thêm vào Model hoặc Definition dùng chung ngoài ý muốn.
        owner_entities = owner.is_a?(Sketchup::Group) ? owner.entities : owner.definition.entities
        raise 'Không lấy được Entities của Group tấm tham chiếu.' unless owner_entities && owner_entities.respond_to?(:add_group)
        # InstancePath đầy đủ: Face-local -> World. Prefix tới owner:
        # Owner-local -> World. Hiệu hai ma trận đưa Face-local -> Owner-local.
        full_path = Sketchup::InstancePath.new(path_items)
        owner_path = Sketchup::InstancePath.new(path_items[0..owner_index])
        face_to_world = full_path.transformation
        owner_to_world = owner_path.transformation
        face_to_owner = owner_to_world.inverse * face_to_world
        # Giong cach gom duong ranhlua tren tam day:
        # giu nguyen Group tam tham chieu; tao Group con chua Cutting Line
        # truc tiep trong Entities cua Face. Ten Group con lay tu cai dat.
        # Ten Instance Group duong CNC LED co dinh theo quy uoc ABF.
        # Group nay duoc tao truc tiep trong Entities cua tam tham chieu,
        # nen nam ben trong Group/Component chua Face va duoc nhan dien ABF.
        configured_instance_name='ABF_'
        groove_sets=groove_geometries(face,@edge)
        raise 'Khong tao duoc duong CNC tren mat Face tham chieu.' unless groove_sets.length==1 && groove_sets[0].length==4
        # Chuyen diem tu Face-local sang he toa do cua Group tam tham chieu.
        # Chieu chinh tung diem ve dung mat phang Face trong he toa do local
        # cua Entities chua Face. Khong dung toa do viewport/world de ghi vao
        # Group con, tranh hien tuong duong CNC bi roi xuong duoi mat tam.
        plane=face.plane
        pn=tt_vec(plane[0],plane[1],plane[2])
        plen=pn.length
        raise 'Mat Face tham chieu co phap tuyen khong hop le.' if plen < 1.0e-9
        pn.normalize!
        pd=plane[3].to_f / plen
        groove_sets=groove_sets.map do |set|
          set.map do |point|
            distance=tt_dot(pn,tt_vec(point.x,point.y,point.z))+pd
            tt_point(point,tt_scale(pn,-distance))
          end
        end
        groove_sets.flatten.each do |point|
          residual=tt_dot(pn,tt_vec(point.x,point.y,point.z))+pd
          raise 'Cutting Line khong dong phang voi Face tham chieu.' if residual.abs > 0.001
        end
        # Chuyen diem da duoc ep dong phang tu Face-local sang he toa do Group tam.
        groove_sets=groove_sets.map { |set| set.map { |point| point.transform(face_to_owner) } }
        model.start_operation('Tạo rãnh LED',true)
        begin
          tag=model.layers['HANEN'] || model.layers.add('HANEN')
          tag.visible=true
          # Khong thay doi bat ky attribute/material/tag nao cua Face tam tham chieu.
          # Tao Group con CNC trong Group tam tham chieu, theo cung cau truc
          # ABF_RANH cua cong cu tam day ranhlua. Duong nam dong phang voi Face.
          cnc_group=owner_entities.add_group
          cnc_group.name=configured_instance_name
          cnc_group.layer=model.layers[0]
          cnc_group.set_attribute('ABF','cutting-layer','HANEN')
          cnc_group.set_attribute('ABF','is-led-groove',true)
          cnc_group.set_attribute('ABF','is-cutting-line-group',true)
          cnc_group.set_attribute('ABF','instance-name',configured_instance_name)
          cnc_group.set_attribute('ABF','coplanar-with-reference-face',true)
          # Face ma nguoi dung click la mat TOP gia cong cua lan tao CNC nay,
          # bat ke huong hinh hoc cua Face trong mo hinh. Chi ghi metadata tren
          # Group CNC; tuyet doi khong sua Face hay thuoc tinh Group tam.
          top_normal=face.normal.transform(face_to_owner)
          top_normal.normalize!
          cnc_group.set_attribute('ABF','machining-face','TOP')
          cnc_group.set_attribute('ABF','machining-face-role','TOP')
          cnc_group.set_attribute('ABF','top-face-selected-by-user',true)
          cnc_group.set_attribute('ABF','top-face-normal-owner',top_normal.to_a)
          cnc_group.set_attribute('ABF','reference-face-persistent-id',face.persistent_id)
          cnc_group.set_attribute('ABF','toolpath_type','LED_GROOVE')
          cnc_group.set_attribute('ABF','led-width-mm',LedGrooveTool.instance_variable_get(:@width))
          groove_edges=[]
          groove_sets.each do |points|
            perimeter=rounded_perimeter(points,(LedGrooveTool.instance_variable_get(:@cutter_diameter).to_f * 0.375).mm)
            perimeter.each_with_index do |point,idx|
              edge=cnc_group.entities.add_line(point,perimeter[(idx+1)%perimeter.length])
              raise "Khong tao duoc Cutting Line canh #{idx+1}." unless edge && edge.valid?
              groove_edges << edge
            end
          end
          # Duong bao bo goc co nhieu doan thang noi tiep (khong con chi 4 Edge).
          # So Edge phai bang so diem tren perimeter, va moi dinh co bac dung 2.
          perimeter_points=rounded_perimeter(groove_sets.first,(LedGrooveTool.instance_variable_get(:@cutter_diameter).to_f * 0.375).mm)
          tolerance=0.1.mm
          raise 'Cutting Line khong du diem tao duong bao.' unless perimeter_points && perimeter_points.length>=8
          raise 'Khong tao du duong Cutting Line bo goc.' unless groove_edges.length==perimeter_points.length
          perimeter_points.each_with_index do |p_start,idx|
            p_end=perimeter_points[(idx+1)%perimeter_points.length]
            raise 'Cutting Line co canh dai bang 0.' if p_start.distance(p_end)<=tolerance
          end
          # Kiem tra tung cap Edge lien tiep va diem cuoi noi lai diem dau.
          connected=groove_edges.each_with_index.all? do |edge,idx|
            next_edge=groove_edges[(idx+1)%groove_edges.length]
            edge.end.position.distance(next_edge.start.position)<=tolerance
          end
          raise 'Cutting Line phai la mot duong bao kin lien tuc.' unless connected
          groove_edges.each do |edge|
            edge.layer=tag
            edge.set_attribute('ABF','layer-name','HANEN')
            edge.set_attribute('ABF','coplanar-with-reference-face',true)
            edge.set_attribute('ABF','object-name',configured_instance_name)
            edge.set_attribute('ABF','instance-name',configured_instance_name)
            edge.set_attribute('ABF','is-cutting-line',true)
            edge.set_attribute('ABF','toolpath_type','LED_GROOVE')
            edge.set_attribute('ABF','led-width-mm',LedGrooveTool.instance_variable_get(:@width))
          end
          cnc_group.set_attribute('ABF','cutting-line-count',groove_edges.length)
          cnc_group.set_attribute('ABF','perimeter-vertex-count',perimeter_points.length)
          cnc_group.set_attribute('ABF','closed-perimeter',true)
          cnc_group.set_attribute('ABF','perimeter-loop-count',1)
          cnc_group.set_attribute('ABF','cutter-diameter-mm',LedGrooveTool.instance_variable_get(:@cutter_diameter))
          cnc_group.set_attribute('ABF','corner-radius-mm',LedGrooveTool.instance_variable_get(:@cutter_diameter).to_f*0.375)
          # Khong tao khoi solid cho mo phong LED trong model.
          # Group CNC chi chua 4 Cutting Line; preview LED se hien thi tren viewport,
          # tranh tao thanh mot thanh/khuc vat the 3D sai hinh dang.
          groove_edges.each { |edge| edge.set_attribute('ABF','led-preview-enabled',LedGrooveTool.instance_variable_get(:@preview)) }
          model.commit_operation
        rescue StandardError
          begin
            model.abort_operation
          rescue StandardError
            # Bo qua neu operation da dong; Model SketchUp khong co operation?.
          end
          raise
        end
      end
      def onKeyDown(key,_repeat,_flags,view)
        if key==9
          LedGrooveTool.activate
        elsif key==27
          @face=nil; @edge=nil
          Sketchup.status_text='RÃNH LED: Click một cạnh của mặt tấm để tự nhận diện Face.'
        end
        view.invalidate
      end
    end
  end
end
