# encoding: UTF-8
require 'sketchup.rb'

module TranTuanNoiThat
  module LedGrooveTool
    extend self
    @offset_side = 30.0
    @offset_front = 30.0
    @width = 10.0
    @name = 'ABF_RANH_LED'
    @tag_name = 'RANH LED'
    @preview = true
    @led_color = 'Trắng'
    @brightness = 80

    def activate
      model = Sketchup.active_model
      # Không bắt buộc chọn Group trước: Tool tự lấy Group cha từ InstancePath
      # khi người dùng rê chuột lên Face của tấm.
      @owner = nil
      @settings = [@offset_side,@offset_front,@width,@name,@tag_name,@preview ? 'Bật' : 'Tắt',@led_color,@brightness]
      labels = ['Cách 2 mép bên (mm):','Cách mép trước (mm):','Rộng rãnh LED (mm):','Tên Instance Group Cutting Line:','Layer / Tag:','Mô phỏng LED:','Màu LED:','Cường độ sáng (%):']
      lists = ['', '', '', '', '', 'Bật|Tắt', 'Trắng|Vàng|Xanh dương|Đỏ|Xanh lá', '']
      a = UI.inputbox(labels,@settings,lists,'TẠO TIẾP DIỆN RÃNH LED')
      return unless a
      @offset_side,@offset_front,@width = a[0].to_f,a[1].to_f,a[2].to_f
      @name = a[3].to_s.strip; @name = "ABF_#{@name}" unless @name.start_with?('ABF_')
      @tag_name = a[4].to_s.strip
      @preview = a[5] == 'Bật'; @led_color = a[6]; @brightness = [[a[7].to_i,0].max,100].min
      raise 'Thông số khoảng cách và chiều rộng phải lớn hơn 0.' if [@offset_side,@offset_front,@width].any? { |v| v <= 0 }
      raise 'Tên Instance và Tag không được để trống.' if @name.empty? || @tag_name.empty?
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
        ip=Sketchup::InputPoint.new
        ip.pick(view,x,y)
        return [nil,nil,nil] unless ip.valid? && ip.face
        # Nhận diện trực tiếp Face dưới con trỏ, không yêu cầu chọn Group cha
        # và không giới hạn Face phải thuộc Group được chọn trước đó.
        face=ip.face
        path = (ip.instance_path.to_a rescue [])
        owner = path.reverse.find { |item| item.is_a?(Sketchup::Group) || item.is_a?(Sketchup::ComponentInstance) }
        # Cho phep Face nam truc tiep trong Model (khong Group) hoac trong
        # Group/Component; khong chan thao tac khi instance_path khong co owner.
        LedGrooveTool.instance_variable_set(:@owner,owner)
        best_edge=nil
        best_distance=nil
        face.edges.each do |edge|
          a=view.screen_coords(edge.start.position)
          b=view.screen_coords(edge.end.position)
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
        [face,best_edge,ip.position]
      rescue StandardError
        [nil,nil,nil]
      end
      def onMouseMove(_f,x,y,view)
        @hover_face,@hover_edge,@hover_point=detect_face_and_front_edge(view,x,y)
        view.invalidate
      end
      def draw(view)
        return unless @hover_face && @hover_face.valid?
        pts=@hover_face.outer_loop.vertices.map { |v| v.position }
        view.drawing_color=Sketchup::Color.new(0,220,255,75)
        view.draw(GL_POLYGON,pts) if pts.length>=3
        if @hover_edge && @hover_edge.valid?
          view.drawing_color=Sketchup::Color.new(255,80,0)
          view.line_width=4
          view.draw(GL_LINES,[@hover_edge.start.position,@hover_edge.end.position])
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
        owner_entities =
          if face_parent.is_a?(Sketchup::ComponentDefinition) || face_parent.is_a?(Sketchup::Model)
            face_parent.entities
          elsif face_parent.respond_to?(:entities)
            face_parent.entities
          end
        raise 'Không lấy được vùng hình học chứa Face (parent không có Entities).' unless owner_entities && owner_entities.respond_to?(:add_group)
        pts = face.outer_loop.vertices.map { |v| v.position }
        raise 'Face không đủ đỉnh.' if pts.length < 4
        # Chuẩn hóa rõ kiểu Vector3d để tránh lỗi Point3d/Vector3d
        # khi xử lý Face nằm trong Group hoặc Component.
        normal = Geom::Vector3d.new(face.normal.x, face.normal.y, face.normal.z)
        # Lap he truc tu 4 canh bien Face: truc dai va truc ngan.
        # Chon canh dai lam truc chay CNC; truc ngan la huong dat ranh.
        edge_vectors = face.outer_loop.edges.map do |candidate|
          pa=candidate.start.position; pb=candidate.end.position
          vec=Geom::Vector3d.new(pb.x-pa.x,pb.y-pa.y,pb.z-pa.z)
          vec=tt_sub(vec,tt_scale(normal,tt_dot(vec,normal)))
          [candidate,vec,vec.length]
        end.select { |entry| entry[2] > 0.001 }
        raise 'Khong doc duoc canh bien Face.' if edge_vectors.length < 4
        longest_edge=edge_vectors.max_by { |entry| entry[2] }
        shortest_edge=edge_vectors.min_by { |entry| entry[2] }
        front_vec=longest_edge[1]
        front_vec.normalize!
        side_vec=tt_cross(normal,front_vec)
        raise 'Khong xac dinh duoc truc ngang cua tam.' if side_vec.length < 0.001
        side_vec.normalize!
        origin=pts.first
        coords=pts.map { |p| v=tt_vec(p.x-origin.x,p.y-origin.y,p.z-origin.z); [tt_dot(v,front_vec),tt_dot(v,side_vec)] }
        min_u,max_u=coords.map(&:first).minmax
        min_v,max_v=coords.map(&:last).minmax
        length=max_u-min_u
        width=max_v-min_v
        off_side=LedGrooveTool.instance_variable_get(:@offset_side).mm
        off_front=LedGrooveTool.instance_variable_get(:@offset_front).mm
        groove_w=LedGrooveTool.instance_variable_get(:@width).mm
        raise 'Kich thuoc/cach mep vuot qua mat tam.' if off_side*2 >= length || off_front+groove_w >= width
        # Ranh chay doc theo canh dai, dat song song canh dai va cach mep ngan.
        u0=min_u+off_side
        u1=max_u-off_side
        v0=min_v+off_front
        v1=v0+groove_w
        # Chieu tung diem ve dung mat phang Face truoc khi tao Cutting Line.
        # CNC edges nam tren mat tam; chi khoi tia LED duoc phep lech khoi mat.
        points=[[u0,v0],[u1,v0],[u1,v1],[u0,v1]].map do |u,v|
          raw=tt_point(origin,tt_scale(front_vec,u),tt_scale(side_vec,v))
          delta=tt_vec(raw.x-origin.x,raw.y-origin.y,raw.z-origin.z)
          signed=tt_dot(delta,normal)
          Geom::Point3d.new(
            raw.x-normal.x*signed,
            raw.y-normal.y*signed,
            raw.z-normal.z*signed
          )
        end
        plane_errors=points.map do |pt|
          tt_dot(tt_vec(pt.x-origin.x,pt.y-origin.y,pt.z-origin.z),normal).abs
        end
        raise 'Cutting Line khong dong phang voi mat Face.' if plane_errors.any? { |d| d > 0.001.mm }
        model.start_operation('Tạo rãnh LED',true)
        begin
          tag=model.layers[LedGrooveTool.instance_variable_get(:@tag_name)] || model.layers.add(LedGrooveTool.instance_variable_get(:@tag_name))
          tag.visible=true
          # Group CNC rieng, dat truc tiep trong Entities dang chua Face
          # (Group/Component cua tam), khong dua len root Model.
          # Toa do 4 diem giu nguyen tren mat phang Face, khong dich khoi mat.
          group=owner_entities.add_group
          group.name=LedGrooveTool.instance_variable_get(:@name)
          group.layer=model.layers[0]
          group.set_attribute('ABF','is-led-groove',true)
          group.set_attribute('ABF','is-cutting-line-group',true)
          group.set_attribute('ABF','machining-face','SELECTED_FACE')
          group.set_attribute('ABF','long-edge-mm',longest_edge[2].to_mm)
          group.set_attribute('ABF','short-edge-mm',shortest_edge[2].to_mm)
          group.set_attribute('ABF','cutting-axis','LONG_EDGE')
          group.set_attribute('ABF','led-beam-direction','FACE_NORMAL')
          group.set_attribute('ABF','instance-name',group.name)
          # Tao 4 Edge rieng trong Group CNC, sau do kiem tra lai so luong
          # va do dai; khong tao Face de tranh lam kin mat tam.
          # Tao tung canh rieng bang add_line de API khong tu gop canh
          # khong lien tiep; moi doan la mot Cutting Line CNC doc lap.
          groove_edges=[]
          4.times do |idx|
            edge=group.entities.add_line(points[idx],points[(idx+1)%4])
            raise "Khong tao duoc canh Cutting Line so #{idx+1}." unless edge && edge.valid?
            groove_edges << edge
          end
          raise "Khong tao du 4 Cutting Line (tao duoc #{groove_edges.length}/4)." unless groove_edges.length==4
          groove_edges.each do |edge|
            edge.layer=tag
            edge.set_attribute('ABF','object-name',group.name)
            edge.set_attribute('ABF','is-cutting-line',true)
            edge.set_attribute('ABF','toolpath_type','LED_GROOVE')
            edge.set_attribute('ABF','led-width-mm',LedGrooveTool.instance_variable_get(:@width))
          end
          group.set_attribute('ABF','cutting-line-count',groove_edges.length)
          if LedGrooveTool.instance_variable_get(:@preview)
            # Chum LED la lang 3D mo rong theo phap tuyen mat tam.
            # Chi tao mot khoi chum duy nhat, tranh cac Face halo trung mat
            # lam SketchUp tu dong ghep/xoa Face va rollback ca Cutting Line.
            base_material = LedGrooveTool.led_material(model)
            normal_out = Geom::Vector3d.new(normal.x,normal.y,normal.z)
            beam_depth = 30.mm
            beam_half_width = [groove_w * 1.5, 8.mm].max
            mid_v = v0 + groove_w / 2.0
            base_half = [groove_w * 0.22, 0.8.mm].max
            # Truc chum LED lech 45 do so voi phap tuyen mat tam:
            # vua vuong goc voi ranh, vua huong ra ngoai khong gian.
            # Tao vector tia bang toa do XYZ tuong minh, khong dung phep
            # cong/tru Vector3d de tranh loi convert Vector3d tren SketchUp 2022.
            angle = 45.0 * Math::PI / 180.0
            c45 = Math.cos(angle)
            s45 = Math.sin(angle)
            ray_dir = Geom::Vector3d.new(
              normal_out.x*c45 + side_vec.x*s45,
              normal_out.y*c45 + side_vec.y*s45,
              normal_out.z*c45 + side_vec.z*s45
            )
            ray_dir.normalize!
            beam_base = [
              tt_point(origin,tt_scale(front_vec,u0),tt_scale(side_vec,mid_v-base_half),tt_scale(normal_out,0.8.mm)),
              tt_point(origin,tt_scale(front_vec,u1),tt_scale(side_vec,mid_v-base_half),tt_scale(normal_out,0.8.mm)),
              tt_point(origin,tt_scale(front_vec,u1),tt_scale(side_vec,mid_v+base_half),tt_scale(normal_out,0.8.mm)),
              tt_point(origin,tt_scale(front_vec,u0),tt_scale(side_vec,mid_v+base_half),tt_scale(normal_out,0.8.mm))
            ]
            beam_top = beam_base.each_with_index.map do |base_point,index|
              side_sign = (index < 2 ? -1.0 : 1.0)
              dx = side_vec.x * beam_half_width * side_sign + ray_dir.x * beam_depth
              dy = side_vec.y * beam_half_width * side_sign + ray_dir.y * beam_depth
              dz = side_vec.z * beam_half_width * side_sign + ray_dir.z * beam_depth
              Geom::Point3d.new(base_point.x+dx,base_point.y+dy,base_point.z+dz)
            end
            beam_mat = model.materials['TT_LED_LIGHT_BEAM'] || model.materials.add('TT_LED_LIGHT_BEAM')
            beam_mat.color = base_material.color
            beam_mat.alpha = 0.42
            # Mo phong anh sang nam trong Group rieng, khong chen Face
            # vao Group CNC; Group CNC chi chua dung 4 Cutting Line.
            led_preview_group=owner_entities.add_group
            led_preview_group.name=group.name + '_LED_PREVIEW'
            beam_faces = [
              [beam_base[0],beam_base[1],beam_top[1],beam_top[0]],
              [beam_base[1],beam_base[2],beam_top[2],beam_top[1]],
              [beam_base[2],beam_base[3],beam_top[3],beam_top[2]],
              [beam_base[3],beam_base[0],beam_top[0],beam_top[3]],
              beam_top
            ].map { |face_pts| led_preview_group.entities.add_face(face_pts) }
            raise 'Khong tao duoc khoi chum sang LED 3D.' if beam_faces.any?(&:nil?)
            led_preview_group.set_attribute('ABF','is-led-preview-group',true)\n            beam_faces.each do |beam_face|
              beam_face.material = beam_mat
              beam_face.back_material = beam_mat
              beam_face.set_attribute('ABF','led-preview',true)
              beam_face.set_attribute('ABF','led-light-beam',true)
            end
            beam_edges = led_preview_group.entities.add_edges(beam_base + beam_top + [beam_base[0]])
            beam_edges.each { |beam_edge| beam_edge.layer = model.layers[0] if beam_edge.valid? }
          end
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
