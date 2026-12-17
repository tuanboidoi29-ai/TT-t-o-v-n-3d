# encoding: UTF-8
require 'sketchup.rb'
require 'json'

module TranTuanNoiThat
  module RoomCAD
    extend self

    def close
      @dialog.close if @dialog
      @dialog = nil
    rescue StandardError
      @dialog = nil
    end

    def open
      if @dialog && @dialog.visible?
        @dialog.bring_to_front
        return true
      end
      @model = Sketchup.active_model
      @context = @model.active_entities
      @edit = @model.edit_transform
      @dialog = UI::HtmlDialog.new(
        dialog_title: 'TT ROOM CAD — Thiết kế mặt bằng phòng',
        preferences_key: 'TT_ROOM_CAD_V1',
        scrollable: true, resizable: true, width: 1120, height: 820,
        style: UI::HtmlDialog::STYLE_DIALOG
      )
      @dialog.set_html(RoomCADUI.html)
      @dialog.add_action_callback('create_plan') { |_ctx, payload| create_plan(JSON.parse(payload)) }
      @dialog.add_action_callback('close') { close }
      @dialog.set_on_closed { @dialog = nil }
      @dialog.show
      true
    rescue StandardError => e
      UI.messagebox("Không mở được TT ROOM CAD: #{e.class}: #{e.message}")
      false
    end

    def num(v, min, max, label)
      n = Float(v.to_s.tr(',', '.'))
      raise "#{label} phải từ #{min} đến #{max} mm." unless n.finite? && n >= min && n <= max
      n
    end

    def create_plan(data)
      raise 'Model hoặc ngữ cảnh chỉnh sửa đã thay đổi. Mở lại TT ROOM CAD.' unless Sketchup.active_model == @model && @model.active_entities == @context
      rooms = Array(data['rooms'])
      lines = Array(data['lines'])
      raise 'Hãy vẽ ít nhất một phòng hoặc một đoạn vách.' if rooms.empty? && lines.empty?
      raise 'Tối đa 100 phòng và 300 đoạn vách trong một lượt.' if rooms.length > 100 || lines.length > 300
      thickness = num(data['thickness'], 50, 500, 'Dày tường')
      height = num(data['height'], 100, 10000, 'Cao tường')
      base = num(data['base'] || 0, -10000, 10000, 'Cao độ chân')
      segments = []
      rooms.each do |room|
        x1 = num(room['x1'], -100000, 100000, 'Tọa độ X')
        y1 = num(room['y1'], -100000, 100000, 'Tọa độ Y')
        x2 = num(room['x2'], -100000, 100000, 'Tọa độ X')
        y2 = num(room['y2'], -100000, 100000, 'Tọa độ Y')
        raise 'Kích thước phòng phải lớn hơn 100 mm.' if (x2-x1).abs < 100 || (y2-y1).abs < 100
        name = room['name'].to_s.strip[0, 60]
        segments.concat([[[x1,y1],[x2,y1],name],[[x2,y1],[x2,y2],name],[[x2,y2],[x1,y2],name],[[x1,y2],[x1,y1],name]])
      end
      lines.each do |line|
        a = line['a']; b = line['b']
        raise 'Đoạn vách không hợp lệ.' unless a.is_a?(Array) && b.is_a?(Array) && a.length == 2 && b.length == 2
        ax = num(a[0], -100000, 100000, 'X đầu'); ay = num(a[1], -100000, 100000, 'Y đầu')
        bx = num(b[0], -100000, 100000, 'X cuối'); by = num(b[1], -100000, 100000, 'Y cuối')
        raise 'Đoạn vách quá ngắn.' if Math.hypot(bx-ax, by-ay) < 100
        raise 'Bản đầu hỗ trợ vách ngang/dọc; hãy bật khóa vuông góc khi vẽ.' if (ax-bx).abs > 1.0 && (ay-by).abs > 1.0
        segments << [[ax,ay],[bx,by],line['name'].to_s[0,60]]
      end
      segments = dedupe_segments(segments)
      raise 'Không có đoạn tường hợp lệ.' if segments.empty?
      @model.start_operation('TT ROOM CAD — Dựng mặt bằng', true)
      begin
        root = @context.add_group
        root.name = 'TT ROOM CAD — Mặt bằng'
        root.set_attribute('TT_ROOM_CAD','version','1.0')
        root.set_attribute('TT_ROOM_CAD','wall_thickness_mm',thickness)
        root.set_attribute('TT_ROOM_CAD','wall_height_mm',height)
        root.set_attribute('TT_ROOM_CAD','room_count',rooms.length)
        tag = @model.layers['TT_ROOM_CAD'] || @model.layers.add('TT_ROOM_CAD')
        root.layer = tag
        segments.each_with_index do |seg, i|
          a,b,label = seg
          dx = b[0]-a[0]; dy = b[1]-a[1]; len = Math.hypot(dx,dy)
          nx = -dy/len*thickness/2.0; ny = dx/len*thickness/2.0
          pts = [[a[0]+nx,a[1]+ny],[b[0]+nx,b[1]+ny],[b[0]-nx,b[1]-ny],[a[0]-nx,a[1]-ny]]
          g = root.entities.add_group
          g.name = label.to_s.empty? ? "Tường #{i+1}" : "Tường #{i+1} — #{label}"
          face = g.entities.add_face(pts.map { |p| Geom::Point3d.new(p[0].mm,p[1].mm,base.mm) })
          raise "Không tạo được mặt tường #{i+1}." unless face
          face.reverse! if face.normal.z < 0
          face.pushpull(height.mm)
          g.set_attribute('TT_ROOM_CAD','thickness_mm',thickness)
          g.set_attribute('TT_ROOM_CAD','room_label',label.to_s)
        end
        @model.selection.clear
        @model.selection.add(root)
        @model.commit_operation
      rescue StandardError
        @model.abort_operation
        raise
      end
      @model.active_view.zoom(root)
      @dialog.execute_script("setStatus(#{JSON.generate("Đã dựng #{segments.length} đoạn tường trong một Group. Ctrl+Z hoàn tác. Các góc giao có thể chồng khối; bản đầu chưa tự bo góc hoặc khoét cửa.")})") if @dialog
      true
    rescue StandardError => e
      @model.abort_operation if @model && @model.active_operation
      @dialog.execute_script("setStatus(#{JSON.generate("Lỗi: #{e.message}")})") if @dialog
      false
    end

    def dedupe_segments(items)
      seen = {}
      items.each_with_object([]) do |(a,b,label), out|
        p1 = a.map { |v| (v.to_f * 10).round }
        p2 = b.map { |v| (v.to_f * 10).round }
        key = [p1,p2].sort
        next if seen[key]
        seen[key] = true
        out << [a,b,label]
      end
    end
  end
end
