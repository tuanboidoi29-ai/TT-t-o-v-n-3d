# encoding: UTF-8
# THU VIEN MAU 3D - HTML preview + placement tool.
module TranTuanNoiThat
  module LibraryTemplates
    extend self

    SOCKETS = [
      ['Ổ cắm đơn vuông',86,86,38,1],['Ổ cắm đôi vuông',86,146,38,2],
      ['Ổ cắm ba vuông',86,206,38,3],['Ổ cắm đơn chữ nhật',120,80,38,1],
      ['Ổ cắm đôi chữ nhật',120,140,38,2],['Ổ cắm USB đơn',86,86,42,1],
      ['Ổ cắm USB đôi',86,146,42,2],['Ổ cắm Type-C',86,86,42,1],
      ['Ổ cắm đa năng',86,86,45,1],['Ổ cắm có công tắc',86,146,42,2],
      ['Công tắc đơn',86,86,32,0],['Công tắc đôi',86,146,32,0],
      ['Công tắc ba',86,206,32,0],['Công tắc bốn',86,266,32,0],
      ['Ổ cắm âm sàn',120,120,55,2],['Ổ cắm chống nước',100,100,50,1],
      ['Ổ cắm mạng LAN',86,86,35,0],['Ổ cắm TV',86,86,35,0],
      ['Ổ cắm kết hợp điện thoại',86,146,38,1],['Bộ ổ cắm công tắc',86,206,40,2]
    ].freeze

    def show
      if @dialog && @dialog.visible?
        @dialog.bring_to_front
        return
      end
      @dialog = UI::HtmlDialog.new(dialog_title: 'THƯ VIỆN MẪU 3D - TRẦN TUẤN',
        preferences_key: 'TT.LibraryTemplates', width: 1040, height: 760,
        min_width: 820, min_height: 600, resizable: true, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.set_html(html)
      @dialog.add_action_callback('place_socket') do |_ctx, idx, w, h, d|
        begin
          item = SOCKETS.fetch(idx.to_i)
          dims = [w.to_f, h.to_f, d.to_f]
          raise 'Kích thước phải lớn hơn 0.' unless dims.all? { |v| v > 0 && v < 10000 }
          definition = build_socket_definition(idx.to_i, *dims)
          @dialog.close
          @dialog = nil
          Sketchup.active_model.select_tool(PlacementTool.new(definition, item[0]))
        rescue StandardError => e
          @dialog.execute_script("notice(#{e.message.to_s.to_json})") if @dialog
        end
      end
      @dialog.show
    end

    def build_socket_definition(index, width_mm, height_mm, depth_mm)
      item = SOCKETS.fetch(index)
      width, height, depth = width_mm.mm, height_mm.mm, depth_mm.mm
      raise 'Mặt ổ cắm quá nhỏ để bố trí lỗ bắt vít.' if width < 45.mm || height < 45.mm || depth < 15.mm
      model = Sketchup.active_model
      definition = model.definitions.add("TT_LIB_SOCKET_#{index + 1}_#{Time.now.to_i}")
      ents = definition.entities

      housing = ents.add_group
      add_box(housing.entities, Geom::Point3d.new(0,0,0), width, height, depth)
      housing.material = library_material(model, 'TT_Library_Housing', [65,75,86])

      plate = ents.add_group
      plate_depth = 2.5.mm
      plate_ents = plate.entities
      add_rounded_prism(plate_ents, 0, 0, depth, width, height, plate_depth, 4.mm, 6)
      plate.material = library_material(model, 'TT_Library_Faceplate', [235,238,242])

      screw_r = 2.1.mm
      screw_offset = 7.mm
      [[width/2, screw_offset], [width/2, height-screw_offset]].each do |sx, sy|
        add_cylinder(plate_ents, Geom::Point3d.new(sx, sy, depth + plate_depth), screw_r, 1.2.mm, 24)
      end

      count = item[4]
      if count > 0
        module_w = [width * 0.72 / count, 34.mm].min
        count.times do |i|
          cx = width * (i + 1).to_f / (count + 1)
          cy = height * 0.53
          if item[0].include?('USB') || item[0].include?('Type-C') || item[0].include?('mạng') || item[0].include?('TV')
            add_rounded_prism(plate_ents, cx-module_w*0.24, cy-7.mm, depth+plate_depth-0.2.mm,
              module_w*0.48, 14.mm, 0.8.mm, 2.mm, 5)
          else
            hole_r = [[module_w*0.105, 3.2.mm].min, 1.8.mm].max
            add_cylinder(plate_ents, Geom::Point3d.new(cx-hole_r*1.65, cy, depth+plate_depth), hole_r, 1.4.mm, 24)
            add_cylinder(plate_ents, Geom::Point3d.new(cx+hole_r*1.65, cy, depth+plate_depth), hole_r, 1.4.mm, 24)
            add_rounded_prism(plate_ents, cx-2.mm, cy-11.mm, depth+plate_depth-0.1.mm,
              4.mm, 3.mm, 0.7.mm, 1.mm, 4)
          end
        end
      else
        rocker_w = [width * 0.58, 30.mm].min
        gap = 2.5.mm
        n = [[(height_mm / 60.0).ceil, 1].max, 4].min
        rocker_h = [((height - 2*screw_offset - (n-1)*gap) / n), 48.mm].min
        n.times do |i|
          ry = height/2 - (n*rocker_h + (n-1)*gap)/2 + i*(rocker_h+gap)
          add_rounded_prism(plate_ents, (width-rocker_w)/2, ry, depth+plate_depth,
            rocker_w, rocker_h, 1.2.mm, 3.mm, 6)
          add_rounded_prism(plate_ents, width/2-2.mm, ry+3.mm, depth+plate_depth+1.2.mm,
            4.mm, 1.mm, 0.3.mm, 0.4.mm, 4)
        end
      end

      definition.name = item[0]
      definition.description = "Thiết bị điện âm tường · #{width_mm} x #{height_mm} x #{depth_mm} mm · vỏ, mặt che, vít và module"
      definition
    end

    def library_material(model, name, rgb)
      mat = model.materials[name] || model.materials.add(name)
      mat.color = Sketchup::Color.new(*rgb)
      mat
    end

    def add_box(entities, origin, width, height, depth)
      x,y,z=origin.x,origin.y,origin.z
      pts=[[x,y,z],[x+width,y,z],[x+width,y+height,z],[x,y+height,z]]
      face=entities.add_face(pts.map{|a| Geom::Point3d.new(*a)})
      raise 'Không tạo được mặt khối hộp.' unless face
      face.reverse! if face.normal.z < 0
      face.pushpull(depth)
    end

    def add_rounded_prism(entities, x, y, z, width, height, thickness, radius, segments=6)
      r = [[radius, width/2.0].min, height/2.0].min
      centers = [[x+width-r,y+r,180,270],[x+width-r,y+height-r,270,360],
                 [x+r,y+height-r,0,90],[x+r,y+r,90,180]]
      pts=[]
      centers.each do |cx,cy,a1,a2|
        segments.times do |i|
          angle=(a1+(a2-a1)*i.to_f/(segments-1))*Math::PI/180.0
          pts << Geom::Point3d.new(cx+r*Math.cos(angle),cy+r*Math.sin(angle),z)
        end
      end
      face=entities.add_face(pts)
      raise 'Không tạo được mặt bo góc.' unless face
      face.reverse! if face.normal.z < 0
      face.pushpull(thickness)
      face
    end

    # Khoét chi tiết từ mặt trên xuống trong tấm mặt.
    def add_cylinder(entities, center, radius, depth, segments=24)
      circle=entities.add_circle(center, Z_AXIS, radius, segments)
      face=entities.add_face(circle)
      return unless face
      face.reverse! if face.normal.z < 0
      face.pushpull(-depth)
      face
    end

    # Preview chính là Component 3D tạm trong model, được cập nhật vị trí theo con trỏ.
    class PlacementTool
      def initialize(definition, label)
        @definition, @label = definition, label
        @ip = Sketchup::InputPoint.new
        @placed = false
      end

      def activate
        @model = Sketchup.active_model
        @model.start_operation('Đặt mẫu thư viện 3D - ' + @label, true)
        @instance = @model.active_entities.add_instance(@definition, Geom::Transformation.new)
        @instance.name = @label
        @instance.make_unique
        Sketchup.status_text = 'Di chuyển chuột để xem trước mẫu 3D · Click trái để đặt · ESC để hủy'
        @model.active_view.invalidate
      rescue StandardError => e
        @model.abort_operation if @model
        UI.messagebox("Không thể tạo xem trước: #{e.message}")
      end

      def onMouseMove(_flags, x, y, view)
        @ip.pick(view, x, y)
        if @instance && @instance.valid?
          transform = placement_transform(view, x, y)
          @instance.transformation = transform if transform
        end
        view.invalidate
      end

      # Pick đúng Face dưới con trỏ, kể cả Face nằm trong Group/Component lồng nhau.
      # PickHelper#transformation_at trả transform từ hệ tọa độ Face về active_entities.
      def placement_transform(view, x, y)
        ph = view.pick_helper
        ph.do_pick(x, y)
        face = nil
        path_transform = nil
        picked_index = nil
        ph.count.times do |i|
          candidate = ph.leaf_at(i)
          if candidate.is_a?(Sketchup::Face) && candidate.valid?
            face = candidate
            path_transform = ph.transformation_at(i)
            picked_index = i
            break
          end
        end

        if face && path_transform
          local_normal = face.normal
          normal = local_normal.transform(path_transform)
          normal.normalize!
          ray_origin, ray_direction = view.pickray(x, y)
          plane_point = face.vertices.first.position.transform(path_transform)
          hit = Geom.intersect_line_plane([ray_origin, ray_direction], [plane_point, normal])
          origin = hit || (@ip.valid? ? @ip.position : ray_origin)
          @target_face = face
          @target_path = ph.path_at(picked_index)
          @target_normal = normal
          return oriented_transform(origin, normal)
        end

        if @ip.valid?
          @target_face = @ip.face
          @target_path = (@ip.instance_path ? @ip.instance_path.to_a : [])
          return Geom::Transformation.translation(@ip.position)
        end
        nil
      rescue StandardError
        @ip.valid? ? Geom::Transformation.translation(@ip.position) : nil
      end

      # Trục +Z phía trước của mẫu luôn vuông góc và hướng ra khỏi mặt được nhận diện.
      def oriented_transform(origin, normal)
        up = Z_AXIS
        up = Y_AXIS if normal.parallel?(up)
        xaxis = up.cross(normal)
        xaxis.normalize!
        yaxis = normal.cross(xaxis)
        yaxis.normalize!
        Geom::Transformation.axes(origin, xaxis, yaxis, normal)
      rescue StandardError
        Geom::Transformation.translation(origin)
      end

      def draw(view)
        @ip.draw(view) if @ip && @ip.valid?
      end

      def onLButtonDown(_flags, x, y, view)
        @ip.pick(view, x, y)
        return unless @instance && @instance.valid?
        transform = placement_transform(view, x, y)
        return unless transform
        @instance.transformation = transform
        @placed = true
        @model.selection.clear
        @model.selection.add(@instance)
        @model.commit_operation
        Sketchup.status_text = 'Đã đặt mẫu: ' + @label
        @model.select_tool(nil)
        view.invalidate
      end

      def onCancel(_reason, view)
        unless @placed
          @model.abort_operation if @model
          Sketchup.status_text = 'Đã hủy đặt mẫu 3D'
        end
        view.invalidate if view
      end

      def deactivate(view)
        view.invalidate if view
      end
    end

    def html
      cards=SOCKETS.each_with_index.map do |v,i|
        "<button class='item' id='item#{i}' onclick='choose(#{i})'><b>#{i+1}. #{v[0]}</b><small>#{v[1]} × #{v[2]} × #{v[3]} mm</small></button>"
      end.join
      <<~HTML
      <!doctype html><html lang="vi"><meta charset="utf-8"><style>
      *{box-sizing:border-box}body{margin:0;background:#edf2f7;color:#172334;font:14px Arial}
      header{padding:17px 20px;background:linear-gradient(110deg,#102e4c,#176b83);color:white}
      h2{margin:0 0 5px;font-size:20px}.sub{opacity:.86}
      .layout{display:grid;grid-template-columns:minmax(0,1.25fr) minmax(310px,.85fr);gap:14px;padding:14px}
      .catalog{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px;max-height:590px;overflow:auto}
      .item{background:white;border:1px solid #cbd5e1;border-radius:9px;padding:11px;text-align:left;cursor:pointer;color:#172334;min-height:62px}
      .item:hover,.item.active{border:2px solid #16834d;background:#f0fff6}
      small{display:block;color:#64748b;margin-top:6px}
      .panel{background:white;padding:14px;border:1px solid #d3dce6;border-radius:11px;align-self:start;position:sticky;top:8px}
      .preview{height:245px;background:linear-gradient(145deg,#f8fafc,#e5edf5);border:1px solid #dce5ee;border-radius:9px;display:flex;align-items:center;justify-content:center;margin:10px 0}
      #previewSvg{width:95%;height:95%}.dims{display:grid;grid-template-columns:repeat(3,1fr);gap:8px;margin-top:14px}
      input{width:100%;padding:9px;border:1px solid #cbd5e1;border-radius:6px;margin-top:5px}
      label{font-size:11px;color:#64748b;font-weight:bold}
      .go{margin-top:14px;width:100%;padding:13px;background:#16794b;color:white;border:0;border-radius:8px;font-weight:bold;cursor:pointer}
      #msg{display:block;color:#16794b;margin-top:9px;min-height:18px;font-size:12px}
      .tip{font-size:12px;line-height:1.5;color:#64748b;margin-top:10px}
      @media(max-width:850px){.layout{grid-template-columns:1fr}.panel{position:static}.catalog{max-height:260px}}
      </style>
      <header><h2>THƯ VIỆN MẪU 3D · THIẾT BỊ ĐIỆN</h2><div class="sub">Chọn mẫu để xem hình 3D minh họa và chỉnh kích thước trước khi đặt vào mô hình</div></header>
      <main class="layout"><section class="catalog">#{cards}</section>
      <section class="panel"><b id="selected">Chọn một mẫu trong danh sách</b>
      <div class="preview"><svg id="previewSvg" viewBox="0 0 360 230" xmlns="http://www.w3.org/2000/svg">
        <ellipse cx="180" cy="194" rx="105" ry="14" fill="#cbd5e1"/>
        <path d="M85 70 L180 35 L275 70 L180 105 Z" fill="#f8fafc" stroke="#64748b" stroke-width="2"/>
        <path d="M85 70 L180 105 L180 185 L85 150 Z" fill="#cbd5e1" stroke="#64748b" stroke-width="2"/>
        <path d="M180 105 L275 70 L275 150 L180 185 Z" fill="#94a3b8" stroke="#64748b" stroke-width="2"/>
        <path d="M105 73 L180 47 L255 73 L180 99 Z" fill="#26384b" stroke="#0f172a" stroke-width="2"/>
        <circle cx="180" cy="72" r="16" fill="#e2e8f0" stroke="#0f172a" stroke-width="3"/>
        <circle cx="180" cy="72" r="7" fill="#64748b"/>
      </svg></div>
      <div class="dims"><div><label>RỘNG (mm)</label><input id="w" type="number" value="86" min="1"></div>
      <div><label>CAO (mm)</label><input id="h" type="number" value="86" min="1"></div>
      <div><label>SÂU (mm)</label><input id="d" type="number" value="38" min="1"></div></div>
      <button class="go" onclick="apply()">ÁP DỤNG · ĐẶT MẪU THEO CHUỘT</button>
      <span id="msg">Sau khi áp dụng, di chuyển chuột và click để đặt mẫu.</span>
      <div class="tip">Mẫu xem trước trong khung bên trên. Khi đặt, Component 3D thật sẽ bám theo điểm bắt dính SketchUp dưới con trỏ. Click trái để xác nhận · ESC để hủy.</div>
      </section></main>
      <script>
      const data=#{JSON.generate(SOCKETS)};let current=-1;
      const $=id=>document.getElementById(id);
      function choose(i){current=i;document.querySelectorAll('.item').forEach((e,n)=>e.classList.toggle('active',n===i));let x=data[i];$('selected').textContent=x[0];$('w').value=x[1];$('h').value=x[2];$('d').value=x[3];$('msg').textContent='';drawPreview(x)}
      function drawPreview(x){
        const svg=$('previewSvg');const w=Number($('w').value)||x[1],h=Number($('h').value)||x[2],d=Number($('d').value)||x[3];
        const scale=Math.min(180/Math.max(w,h),100/Math.max(d,1));const a=Math.max(42,w*scale),b=Math.max(42,h*scale),z=Math.max(12,d*scale);
        const x0=180-a/2,y0=112-b/2;
        let sockets='';const n=x[4];if(n>0){for(let k=0;k<n;k++){const cx=x0+a*(k+1)/(n+1);sockets+=`<circle cx="${cx}" cy="${y0+b*.52}" r="${Math.min(a,b)*.13}" fill="#e8eef4" stroke="#101f30" stroke-width="3"/><circle cx="${cx}" cy="${y0+b*.52}" r="${Math.min(a,b)*.055}" fill="#64748b"/>`}}else{sockets=`<rect x="${x0+a*.32}" y="${y0+b*.27}" width="${a*.36}" height="${b*.46}" rx="5" fill="#dce5ed" stroke="#101f30" stroke-width="3"/>`}
        svg.innerHTML=`<ellipse cx="180" cy="202" rx="${a*.72}" ry="9" fill="#cbd5e1"/><path d="M${x0} ${y0} l${z} ${-z*.45} h${a} l${-z} ${z*.45} Z" fill="#f8fafc" stroke="#334155" stroke-width="2"/><path d="M${x0} ${y0} v${b} l${z} ${z*.45} v${-b} Z" fill="#b9c7d5" stroke="#334155" stroke-width="2"/><path d="M${x0+z} ${y0+z*.45} h${a} v${b} h${-a} Z" fill="#33485e" stroke="#1e293b" stroke-width="2"/><rect x="${x0+3}" y="${y0+3}" width="${a-6}" height="${b-6}" rx="4" fill="#27394d" stroke="#0f172a" stroke-width="2"/>${sockets}`;
      }
      ['w','h','d'].forEach(id=>$(id).addEventListener('input',()=>{if(current>=0)drawPreview(data[current])}));
      function apply(){if(current<0){$('msg').textContent='Hãy chọn mẫu trước';return}if([$ ('w').value,$('h').value,$('d').value].some(v=>Number(v)<=0)){$('msg').textContent='Kích thước phải lớn hơn 0';return}sketchup.place_socket(current,$('w').value,$('h').value,$('d').value)}
      </script></html>
      HTML
    end
  end
end
