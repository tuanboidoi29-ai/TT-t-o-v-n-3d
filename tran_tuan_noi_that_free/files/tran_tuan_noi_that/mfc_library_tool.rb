# encoding: UTF-8
# TRẦN TUẤN NỘI THẤT - THƯ VIỆN VẬT LIỆU MFC
# Thư viện ảnh cài riêng; không nhúng ảnh vào RBZ.
require 'json'
require 'fileutils'
require 'cgi'

module TranTuanNoiThat
  module MFCLibrary
    extend self
    PREF = 'TranTuanNoiThat_MFC'.freeze
    INDEX = 'mfc_index.json'.freeze
    TEXTURE_W = 1220.mm
    TEXTURE_H = 2440.mm

    def folder
      Sketchup.read_default(PREF, 'library_folder', '').to_s
    end

    def choose_folder
      path = UI.select_directory(title: 'Chọn thư mục thư viện MFC đã giải nén', directory: folder.empty? ? nil : folder)
      return false unless path
      index = File.join(path, INDEX)
      raise "Không tìm thấy #{INDEX}. Hãy chọn đúng thư mục mfc_package." unless File.file?(index)
      data = JSON.parse(File.read(index, encoding: 'UTF-8'))
      raise 'Thư viện không có danh sách vật liệu hợp lệ.' unless data['items'].is_a?(Array)
      valid = data['items'].count { |x| File.file?(File.join(path, x['file'].to_s)) }
      raise 'Không tìm thấy ảnh MFC trong thư mục đã chọn.' if valid.zero?
      Sketchup.write_default(PREF, 'library_folder', path)
      UI.messagebox("Đã liên kết thư viện MFC: #{valid}/#{data['items'].length} ảnh.")
      show
      true
    rescue StandardError => e
      UI.messagebox("Không liên kết được thư viện MFC: #{e.message}")
      false
    end

    def items
      path = folder
      return [] if path.empty? || !File.file?(File.join(path, INDEX))
      data = JSON.parse(File.read(File.join(path, INDEX), encoding: 'UTF-8'))
      data['items'].select { |x| File.file?(File.join(path, x['file'].to_s)) }
    rescue StandardError => e
      puts "[TT MFC] #{e.class}: #{e.message}"
      []
    end

    def show
      if folder.empty? || !File.file?(File.join(folder, INDEX))
        return choose_folder
      end
      list = items
      raise 'Thư viện MFC đang trống hoặc đường dẫn không còn hợp lệ.' if list.empty?
      @dialog.close if @dialog && @dialog.visible?
      @dialog = UI::HtmlDialog.new(dialog_title: 'THƯ VIỆN VẬT LIỆU MFC',
        preferences_key: 'TranTuanNoiThat.MFC', width: 920, height: 700,
        min_width: 640, min_height: 480, resizable: true, scrollable: true,
        style: UI::HtmlDialog::STYLE_DIALOG)
      payload = list.map { |x| {code:x['code'], file:x['file']} }
      @dialog.set_html(html(payload))
      @dialog.add_action_callback('apply') do |_ctx, idx|
        item = list[idx.to_i]
        next unless item
        @dialog.close
        UI.start_timer(0, false) { apply_texture(item) }
      end
      @dialog.add_action_callback('change_folder') { |_ctx| @dialog.close; UI.start_timer(0,false) { choose_folder } }
      @dialog.set_on_closed { @dialog = nil }
      @dialog.show
      true
    rescue StandardError => e
      UI.messagebox("THƯ VIỆN MFC: #{e.message}")
      false
    end

    def apply_texture(item)
      model = Sketchup.active_model
      selection = model.selection
      target = selection.to_a.reverse.find { |e| e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) }
      raise 'Hãy chọn một Group hoặc Component đại diện cho tấm ván trước khi chọn mã MFC.' unless target
      path = File.join(folder, item['file'].to_s)
      raise 'Không tìm thấy ảnh vật liệu: ' + path unless File.file?(path)
      target.make_unique if target.is_a?(Sketchup::ComponentInstance)
      definition = target.definition
      bounds = definition.bounds
      dims = [bounds.width.to_f, bounds.height.to_f, bounds.depth.to_f]
      axis = dims.each_with_index.min_by { |v,i| v }[1]
      plane_axes = [0,1,2] - [axis]
      grain_axis = plane_axes.max_by { |i| dims[i] }
      cross_axis = (plane_axes - [grain_axis]).first
      axes = [X_AXIS, Y_AXIS, Z_AXIS]
      material_name = 'MFC ' + item['code'].to_s
      material = model.materials[material_name] || model.materials.add(material_name)
      material.texture = path
      material.texture.size = [TEXTURE_W, TEXTURE_H]
      model.start_operation('TRẦN TUẤN - Áp vật liệu MFC', true)
      count = 0
      definition.entities.grep(Sketchup::Face).each do |face|
        normal = face.normal.clone
        next if normal.length < 0.001
        normal.normalize!
        next unless normal.dot(axes[axis]).abs >= 0.98
        center = face.bounds.center
        origin = center.project_to_plane(face.plane)
        grain = axes[grain_axis]
        cross = axes[cross_axis]
        p1 = origin
        p2 = p1.offset(grain, TEXTURE_W)
        p3 = p1.offset(cross, TEXTURE_H)
        q1 = Geom::Point3d.new(0,0,0)
        q2 = Geom::Point3d.new(TEXTURE_W,0,0)
        q3 = Geom::Point3d.new(0,TEXTURE_H,0)
        face.material = material
        face.position_material(material, [p1,q1,p2,q2,p3,q3], true)
        face.back_material = material
        face.position_material(material, [p1,q1,p2,q2,p3,q3], false)
        count += 1
      end
      raise 'Không tìm thấy mặt chính phù hợp để áp vật liệu.' if count.zero?
      target.set_attribute('TT_MFC','code',item['code'].to_s)
      target.set_attribute('TT_MFC','texture_file',item['file'].to_s)
      target.set_attribute('TT_MFC','grain_axis',%w[X Y Z][grain_axis])
      target.set_attribute('TT_MFC','texture_width_mm',1220.0)
      target.set_attribute('TT_MFC','texture_height_mm',2440.0)
      model.commit_operation
      Sketchup.set_status_text("Đã áp MFC #{item['code']} · tự xoay vân theo cạnh dài · UV 1220 × 2440 mm · #{count} mặt.", SB_PROMPT)
    rescue StandardError => e
      model.abort_operation if model
      UI.messagebox("Không áp được vật liệu MFC: #{e.message}")
    end

    def html(list)
      cards = list.each_with_index.map do |x,i|
        src = 'file:///' + File.join(folder, x[:file]).tr('\\','/')
        "<button class='item' onclick='applyMFC(#{i})'><img loading='lazy' src=#{src.to_json}><b>#{CGI.escapeHTML(x[:code].to_s)}</b></button>"
      end.join
      <<~HTML
      <!doctype html><html lang="vi"><head><meta charset="utf-8"><style>
      *{box-sizing:border-box}body{margin:0;background:#eef3f8;color:#16324b;font:14px Arial}header{background:#123b60;color:white;padding:16px 20px;position:sticky;top:0}h2{margin:0 0 5px}.bar{padding:12px;display:flex;gap:10px;position:sticky;top:66px;background:#e6edf5}input{flex:1;padding:11px;border:1px solid #b8c8d8;border-radius:7px}.btn{padding:10px 14px;border:0;border-radius:7px;background:#1769aa;color:white}.grid{padding:12px;display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:12px}.item{background:white;border:1px solid #ccd8e4;border-radius:8px;padding:8px;text-align:left;cursor:pointer;color:#173b59}.item img{width:100%;height:112px;object-fit:cover;background:#ddd;border-radius:5px}.item b{display:block;margin-top:7px}
      </style></head><body><header><h2>THƯ VIỆN VẬT LIỆU MFC</h2>Chọn mã để áp ảnh vân lên tấm đang chọn · tự nhận diện chiều dài và xoay vân</header>
      <div class="bar"><input id="q" placeholder="Tìm mã MFC..." oninput="filterMFC()"><button class="btn" onclick="sketchup.change_folder()">Đổi thư mục</button></div>
      <div class="grid" id="grid">#{cards}</div>
      <script>function applyMFC(i){sketchup.apply(String(i))}function filterMFC(){var q=document.getElementById('q').value.toLowerCase();document.querySelectorAll('.item').forEach(function(e){e.style.display=e.innerText.toLowerCase().includes(q)?'':'none'})}</script></body></html>
      HTML
    end
  end
end
