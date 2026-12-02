# encoding: UTF-8
# THU VIEN MAU 3D - dot 1: 20 mau o cam am tuong.
# Hinh hoc duoc tao truc tiep trong SketchUp, don vi mm.
module TranTuanNoiThat
  module LibraryTemplates
    extend self
    CATEGORIES = [
      ['dien','Thiết bị điện','socket'],
      ['quat','Quạt','fan'],
      ['tranh','Tranh','picture'],
      ['bep','Bếp','cooktop'],
      ['tu_lanh','Tủ lạnh','fridge'],
      ['den','Đèn','lamp'],
      ['may_tinh','Máy tính','computer'],
      ['sach','Sách','books'],
      ['gia_treo','Giá treo quần áo','rack'],
      ['chau_rua','Chậu rửa','sink'],
      ['noi_com','Nồi cơm điện','rice_cooker'],
      ['may_rua_bat','Máy rửa bát','dishwasher'],
      ['lo_vi_song','Lò vi sóng','microwave']
    ].freeze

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
        preferences_key: 'TT.LibraryTemplates', width: 920, height: 680,
        min_width: 720, min_height: 520, resizable: true, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.set_html(html)
      @dialog.add_action_callback('insert_socket') do |_ctx, idx, w, h, d|
        begin
          insert_socket(idx.to_i, w.to_f, h.to_f, d.to_f)
          @dialog.execute_script("notice('Đã tạo mẫu 3D trong mô hình.')")
        rescue StandardError => e
          @dialog.execute_script("notice(#{e.message.to_s.to_json})")
        end
      end
      @dialog.show
    end

    def insert_socket(index, width=nil, height=nil, depth=nil)
      item = SOCKETS.fetch(index)
      width = (width && width > 0 ? width : item[1]).mm
      height = (height && height > 0 ? height : item[2]).mm
      depth = (depth && depth > 0 ? depth : item[3]).mm
      raise 'Kích thước phải lớn hơn 0.' unless width > 0 && height > 0 && depth > 0
      model = Sketchup.active_model
      model.start_operation('Thư viện 3D - '+item[0], true)
      begin
        definition = model.definitions.add("TT_LIB_SOCKET_#{index+1}_#{Time.now.to_i}")
        ents = definition.entities
        body = ents.add_group
        add_box(body.entities, Geom::Point3d.new(0,0,0), width, height, depth)
        body.material = model.materials['TT_Library_White'] || model.materials.add('TT_Library_White')
        body.material.color = Sketchup::Color.new(235,238,242)
        trim = ents.add_group
        rim = 3.mm
        add_box(trim.entities, Geom::Point3d.new(-rim,-rim,depth), width+2*rim, height+2*rim, 3.mm)
        trim.material = model.materials['TT_Library_Frame'] || model.materials.add('TT_Library_Frame')
        trim.material.color = Sketchup::Color.new(45,55,68)
        count = item[4]
        if count > 0
          count.times do |i|
            cx = width * (i+1).to_f/(count+1)
            circle = ents.add_circle(Geom::Point3d.new(cx,height/2,depth+3.mm), Z_AXIS, [width,height].min*0.17, 32)
            face = ents.add_face(circle)
            face.reverse! if face && face.normal.z < 0
            face.pushpull(-2.mm) if face
          end
        else
          # Cong tac / module phu: nut nhan noi tren mat truoc
          ents.add_circle(Geom::Point3d.new(width/2,height/2,depth+3.mm),Z_AXIS,[width,height].min*0.19,32)
          f=ents.add_face(ents.grep(Sketchup::Edge).last(32).map(&:start))
          f.pushpull(2.mm) if f
        end
        definition.name = item[0]
        definition.description = "Thư viện thiết bị điện âm tường · #{width.to_mm.round(1)} x #{height.to_mm.round(1)} x #{depth.to_mm.round(1)} mm"
        instance = model.active_entities.add_instance(definition, Geom::Transformation.new)
        instance.name = item[0]
        model.selection.clear
        model.selection.add(instance)
        model.commit_operation
        instance
      rescue StandardError
        model.abort_operation
        raise
      end
    end

    def add_box(entities, origin, width, height, depth)
      x,y,z=origin.x,origin.y,origin.z
      pts=[[x,y,z],[x+width,y,z],[x+width,y+height,z],[x,y+height,z]]
      face=entities.add_face(pts.map{|a| Geom::Point3d.new(*a)})
      face.reverse! if face.normal.z < 0
      face.pushpull(depth)
    end

    def html
      cards=SOCKETS.each_with_index.map do |v,i|
        "<button class='item' onclick='choose(#{i})'><b>#{i+1}. #{v[0]}</b><small>#{v[1]} × #{v[2]} × #{v[3]} mm</small></button>"
      end.join
      <<~HTML
      <!doctype html><html lang="vi"><meta charset="utf-8"><style>
      *{box-sizing:border-box}body{margin:0;background:#eef2f6;color:#172334;font:14px Arial}
      header{padding:18px;background:#12385d;color:white}h2{margin:0 0 5px}.wrap{padding:16px}
      .grid{display:grid;grid-template-columns:repeat(4,1fr);gap:9px}.item{background:white;border:1px solid #ccd6e2;border-radius:8px;padding:12px;text-align:left;cursor:pointer;color:#172334;min-height:72px}
      .item:hover,.item.active{border:2px solid #17844e;background:#f1fff6}small{display:block;color:#64748b;margin-top:7px}
      .panel{background:white;padding:14px;border:1px solid #ccd6e2;border-radius:9px;margin-top:14px}
      input{width:100%;padding:9px;border:1px solid #cbd5e1;border-radius:6px}label{font-size:12px;color:#64748b}
      .dims{display:grid;grid-template-columns:repeat(3,1fr);gap:10px}.go{margin-top:12px;padding:12px 18px;background:#16794b;color:white;border:0;border-radius:7px;font-weight:bold;cursor:pointer}
      #msg{margin-left:10px;color:#16794b}
      </style><header><h2>THƯ VIỆN THIẾT BỊ ĐIỆN ÂM TƯỜNG</h2><div>Đợt 1 · 20 mẫu 3D tham số · Chọn mẫu, chỉnh kích thước và tạo Component</div></header>
      <main class="wrap"><div class="grid">#{cards}</div><section class="panel"><b id="selected">Chọn một mẫu để chỉnh thông số</b>
      <div class="dims" style="margin-top:12px"><div><label>RỘNG (mm)</label><input id="w" type="number" value="86"></div><div><label>CAO (mm)</label><input id="h" type="number" value="86"></div><div><label>SÂU (mm)</label><input id="d" type="number" value="38"></div></div>
      <button class="go" onclick="apply()">ÁP DỤNG / TẠO COMPONENT</button><span id="msg"></span></section></main>
      <script>
      const data=#{JSON.generate(SOCKETS)};let current=-1;
      function choose(i){current=i;document.querySelectorAll('.item').forEach((e,n)=>e.classList.toggle('active',n===i));let x=data[i];document.getElementById('selected').textContent=x[0];w.value=x[1];h.value=x[2];d.value=x[3];msg.textContent=''}
      function apply(){if(current<0){msg.textContent='Hãy chọn mẫu trước';return}sketchup.insert_socket(current,w.value,h.value,d.value)}
      function notice(t){msg.textContent=t}
      </script></html>
      HTML
    end
  end
end
