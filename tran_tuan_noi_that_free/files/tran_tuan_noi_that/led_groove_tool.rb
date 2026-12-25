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
        return [nil,nil,nil] unless owner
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
        # Quet toan bo canh bao Face, phan loai truc canh dai/canh ngan.
        # Cutting Line luon chay theo truc canh dai cua tam, bat ke nguoi dung
        # click gan canh dai hay canh ngan.
        edge_vectors = face.edges.map do |candidate|
          a = candidate.start.position
          b = candidate.end.position
          vec = Geom::Vector3d.new(b.x-a.x,b.y-a.y,b.z-a.z)
          vec = vec - normal * vec.dot(normal)
          [candidate,vec,vec.length]
        end.select { |entry| entry[2] > 0.001 }
        raise 'Khong quet duoc canh dai/canh ngan cua tam.' if edge_vectors.empty?
        longest_edge = edge_vectors.max_by { |entry| entry[2] }
        shortest_edge = edge_vectors.min_by { |entry| entry[2] }
        front_vec = longest_edge[1]
        front_vec.normalize!
        side_vec = normal.cross(front_vec)
        raise 'Không xác định được phương vuông góc mặt tấm.' if side_vec.length < 0.001
        side_vec.normalize!
        origin = pts.first
        center = Geom::Point3d.new(
          pts.map(&:x).inject(:+) / pts.length.to_f,
          pts.map(&:y).inject(:+) / pts.length.to_f,
          pts.map(&:z).inject(:+) / pts.length.to_f
        )
        # Huong side_vec tu canh dang duoc click vao phia trong tam.
        edge_mid = Geom::Point3d.new(
          (@edge.start.position.x + @edge.end.position.x) / 2.0,
          (@edge.start.position.y + @edge.end.position.y) / 2.0,
          (@edge.start.position.z + @edge.end.position.z) / 2.0
        )
        side_vec = side_vec * -1 if (center-edge_mid).dot(side_vec) < 0
        coords = pts.map { |p| v=p-origin; [v.dot(front_vec),v.dot(side_vec)] }
        min_u,max_u=coords.map(&:first).minmax
        min_v,max_v=coords.map(&:last).minmax
        width = max_v-min_v
        length = max_u-min_u
        off_side = LedGrooveTool.instance_variable_get(:@offset_side).mm
        off_front = LedGrooveTool.instance_variable_get(:@offset_front).mm
        groove_w = LedGrooveTool.instance_variable_get(:@width).mm
        raise 'Khoảng cách 2 mép hoặc cách mép trước/rộng rãnh vượt kích thước Face.' if off_side*2 >= length || off_front+groove_w >= width
        # Cạnh được click là mép trước: lùi vào trong theo side_vec;
        # chừa khoảng cách đều hai đầu theo front_vec.
        u0=min_u+off_side
        u1=max_u-off_side
        v0=min_v+off_front
        v1=v0+groove_w
        points=[[u0,v0],[u1,v0],[u1,v1],[u0,v1]].map { |u,v| origin + (front_vec * u) + (side_vec * v) }
        model.start_operation('Tạo rãnh LED',true)
        begin
          tag=model.layers[LedGrooveTool.instance_variable_get(:@tag_name)] || model.layers.add(LedGrooveTool.instance_variable_get(:@tag_name))
          tag.visible=true
          group=owner_entities.add_group
          group.name=LedGrooveTool.instance_variable_get(:@name)
          group.layer=model.layers[0]
          group.set_attribute('ABF','is-led-groove',true)
          group.set_attribute('ABF','machining-face','SELECTED_FACE')
          group.set_attribute('ABF','long-edge-mm',longest_edge[2].to_mm)
          group.set_attribute('ABF','short-edge-mm',shortest_edge[2].to_mm)
          group.set_attribute('ABF','cutting-axis','LONG_EDGE')
          group.set_attribute('ABF','led-beam-direction','FACE_NORMAL')
          group.set_attribute('ABF','instance-name',group.name)
          edges=group.entities.add_edges(points+[points[0]])
          raise 'Không tạo đủ 4 cạnh Cutting Line.' unless edges.length==4 && edges.all?(&:valid?)
          edges.each do |edge|
            edge.layer=tag
            edge.set_attribute('ABF','object-name',group.name)
            edge.set_attribute('ABF','is-cutting-line',true)
            edge.set_attribute('ABF','led-width-mm',LedGrooveTool.instance_variable_get(:@width))
          end
          if LedGrooveTool.instance_variable_get(:@preview)
            # LED glow: tao cac lop sang mo rong tren mat tam va nhich ra
            # khoi be mat theo phap tuyen de tranh z-fighting. Day la hieu ung
            # phat sang hien thi, khong thay doi kich thuoc/tinh chat tam.
            base_material = LedGrooveTool.led_material(model)
            normal_out = Geom::Vector3d.new(normal.x, normal.y, normal.z)
            # Chieu sang ra phia ngoai mat tam; 3 lop halo co do rong/alpha giam dan.
            glow_specs = [
              [groove_w * 3.8, 18, 'TT_LED_GLOW_OUTER'],
              [groove_w * 2.6, 34, 'TT_LED_GLOW_MID'],
              [groove_w * 1.7, 62, 'TT_LED_GLOW_INNER']
            ]
            rgb = base_material.color
            glow_specs.each do |glow_width, alpha, mat_name|
              half = glow_width / 2.0
              glow_v0 = v0 + groove_w / 2.0 - half
              glow_v1 = v0 + groove_w / 2.0 + half
              glow_pts = [
                [u0, glow_v0], [u1, glow_v0],
                [u1, glow_v1], [u0, glow_v1]
              ].map do |u, v|
                origin + (front_vec * u) + (side_vec * v) + (normal_out * 0.6.mm)
              end
              mat = model.materials[mat_name] || model.materials.add(mat_name)
              mat.color = rgb
              mat.alpha = alpha / 100.0
              glow_face = group.entities.add_face(glow_pts)
              raise 'Khong tao duoc lop anh sang LED.' unless glow_face
              glow_face.material = mat
              glow_face.back_material = mat
              glow_face.set_attribute('ABF','led-preview',true)
              glow_face.set_attribute('ABF','led-glow-layer',mat_name)
            end
            # Loi LED o giua ranh, cung duoc dua ra ngoai mat tam de nhin thay.
            core_pts = points.map { |pt| pt + (normal_out * 0.9.mm) }
            core = group.entities.add_face(core_pts)
            raise 'Khong the tao loi sang LED.' unless core
            core.material = base_material
            core.back_material = base_material
            core.set_attribute('ABF','led-preview',true)
            core.set_attribute('ABF','led-glow-core',true)

            # Tao chum sang 3D di ra khoi mat tam theo phap tuyen.
            # Chan chum hep tai ranh LED, mieng chum mo rong o phia ngoai.
            beam_depth = 18.mm
            beam_half_width = groove_w * 1.35
            beam_base = [
              origin + (front_vec * u0) + (side_vec * (v0 + groove_w / 2.0 - 0.8.mm)) + (normal_out * 1.1.mm),
              origin + (front_vec * u1) + (side_vec * (v0 + groove_w / 2.0 - 0.8.mm)) + (normal_out * 1.1.mm),
              origin + (front_vec * u1) + (side_vec * (v0 + groove_w / 2.0 + 0.8.mm)) + (normal_out * 1.1.mm),
              origin + (front_vec * u0) + (side_vec * (v0 + groove_w / 2.0 + 0.8.mm)) + (normal_out * 1.1.mm)
            ]
            beam_top = [
              beam_base[0] + (side_vec * -beam_half_width) + (normal_out * beam_depth),
              beam_base[1] + (side_vec * -beam_half_width) + (normal_out * beam_depth),
              beam_base[2] + (side_vec * beam_half_width) + (normal_out * beam_depth),
              beam_base[3] + (side_vec * beam_half_width) + (normal_out * beam_depth)
            ]
            beam_mat = model.materials['TT_LED_LIGHT_BEAM'] || model.materials.add('TT_LED_LIGHT_BEAM')
            beam_mat.color = base_material.color
            beam_mat.alpha = 0.16
            beam_faces = [
              [beam_base[0], beam_base[1], beam_top[1], beam_top[0]],
              [beam_base[1], beam_base[2], beam_top[2], beam_top[1]],
              [beam_base[2], beam_base[3], beam_top[3], beam_top[2]],
              [beam_base[3], beam_base[0], beam_top[0], beam_top[3]],
              beam_top
            ].map { |face_pts| group.entities.add_face(face_pts) }
            raise 'Khong tao duoc the hien chum sang LED.' if beam_faces.any?(&:nil?)
            beam_faces.each do |beam_face|
              beam_face.material = beam_mat
              beam_face.back_material = beam_mat
              beam_face.set_attribute('ABF','led-preview',true)
              beam_face.set_attribute('ABF','led-light-beam',true)
            end
          end
          model.commit_operation
        rescue StandardError
          model.abort_operation if model.operation?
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
