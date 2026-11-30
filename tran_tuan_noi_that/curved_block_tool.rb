# encoding: UTF-8
require 'sketchup.rb'

module TranTuanNoiThat
  module CurvedBlock
    extend self

    DEFAULTS = {
      'radius' => 120.0, 'panel_thickness' => 17.5,
      'rib_thickness' => 50.0, 'rib_width' => 80.0,
      'long_ribs' => 4, 'cross_ribs' => 4,
      'height' => 300.0, 'segments' => 32,
      'auto_notch' => true, 'preview' => true,
      'name' => 'ABF_HANEBOCONG', 'tag' => 'BOCONG'
    }.freeze

    def value(key)
      TranTuanNoiThat.setting("curved_block_#{key}", DEFAULTS[key])
    end

    def settings
      DEFAULTS.keys.each_with_object({}) { |k,h| h[k] = value(k) }
    end

    def show_settings
      keys = %w[radius panel_thickness rib_thickness rib_width long_ribs cross_ribs height segments auto_notch preview name tag]
      prompts = ['Bán kính cung R (mm)', 'Dày tấm cong (mm)', 'Dày sườn đứng (mm)', 'Rộng sườn (mm)', 'Sườn dọc (số lượng)', 'Sườn ngang (số lượng)', 'Chiều cao khối (mm)', 'Độ mịn cung (đoạn)', 'Tự tạo khấc âm/dương', 'Hiện Preview', 'Tên Group/Component', 'Tag']
      defaults = keys.map { |k| value(k) }
      lists = ['', '', '', '', '', '', '', '', 'true|false', 'true|false', '', '']
      result = UI.inputbox(prompts, defaults, lists, 'CÀI ĐẶT VẼ CỤC BO CONG')
      return false unless result
      keys.each_with_index do |k,i|
        v = result[i]
        v = (i == 8 || i == 9) ? (v.to_s == 'true') : ((i <= 7) ? v.to_f : v.to_s)
        raise "Thông số #{prompts[i]} không hợp lệ." if i <= 7 && !(v > 0)
        raise 'Số lượng sườn phải từ 1 đến 20.' if (i == 4 || i == 5) && !(v.to_i.between?(1,20))
        TranTuanNoiThat.save_setting("curved_block_#{k}", v)
      end
      UI.messagebox('Đã lưu cài đặt Vẽ Cục Bo Cong.')
      true
    rescue StandardError => e
      UI.messagebox("Không lưu được cài đặt: #{e.message}")
      false
    end

    def activate
      Sketchup.active_model.select_tool(Tool.new)
    end

    class Tool
      def initialize
        @state = 0
        @flip = false
        @ip = Sketchup::InputPoint.new
      end

      def activate
        Sketchup.status_text = 'VẼ CỤC BO CONG: Click P1, click P2, di chuyển chuột để chọn phía vồng rồi click tạo. SHIFT đảo bên · TAB cài đặt.'
      end

      def onMouseMove(flags, x, y, view)
        @ip.pick(view, x, y)
        @cursor = @ip.position if @ip.valid?
        view.invalidate
      end

      def onLButtonDown(flags, x, y, view)
        @ip.pick(view, x, y)
        return unless @ip.valid?
        p = @ip.position
        if @state == 0
          @p1 = p
          @state = 1
        elsif @state == 1
          @p2 = p
          @state = 2
        else
          create_geometry(@cursor || p)
          @state = 0
          @p1 = @p2 = nil
        end
        view.invalidate
      rescue StandardError => e
        UI.messagebox("Vẽ Cục Bo Cong: #{e.message}")
      end

      def onKeyDown(key, repeat, flags, view)
        if key == VK_SHIFT
          @flip = !@flip
          view.invalidate
        elsif key == VK_TAB
          CurvedBlock.show_settings
          view.invalidate
        elsif key == VK_ESCAPE
          @state = 0
          @p1 = @p2 = nil
          view.invalidate
        end
      end

      def draw(view)
        return unless value_preview? && @p1 && @p2
        if @state == 1 && @cursor
          view.drawing_color = Sketchup::Color.new(40,160,255,180)
          view.draw(GL_LINE_STRIP, [@p1,@cursor])
        elsif @state >= 2
          pts = arc_points(@cursor || @p2)
          view.drawing_color = Sketchup::Color.new(40,160,255,220)
          view.draw(GL_LINE_STRIP, pts)
        end
      rescue
      end

      def value_preview?
        CurvedBlock.value('preview') != false
      end

      def arc_points(mouse_point)
        a = @p1
        b = @p2
        dx = b.x-a.x; dy = b.y-a.y
        chord = Math.sqrt(dx*dx+dy*dy)
        return [a,b] if chord < 1.mm
        nx = -dy/chord; ny = dx/chord
        mx = (a.x+b.x)/2.0; my=(a.y+b.y)/2.0
        side = ((mouse_point.x-mx)*nx + (mouse_point.y-my)*ny) >= 0 ? 1.0 : -1.0
        side *= -1.0 if @flip
        r = CurvedBlock.value('radius').to_f.mm
        r = [r, chord/2.0 + 0.1.mm].max
        sag = r - Math.sqrt([r*r - chord*chord/4.0, 0.01].max)
        sag *= side
        cx = mx + nx*(sag-r*side)
        cy = my + ny*(sag-r*side)
        start = Math.atan2(a.y-cy,a.x-cx)
        finish = Math.atan2(b.y-cy,b.x-cx)
        if side > 0
          finish += 2*Math::PI while finish < start
        else
          finish -= 2*Math::PI while finish > start
        end
        count = [[CurvedBlock.value('segments').to_i,8].max,128].min
        (0..count).map do |i|
          t = start + (finish-start)*i.to_f/count
          Geom::Point3d.new(cx+r*Math.cos(t),cy+r*Math.sin(t),a.z)
        end
      end

      def create_geometry(mouse_point)
        model = Sketchup.active_model
        ents = model.active_entities
        pts = arc_points(mouse_point)
        return if pts.length < 3
        height = CurvedBlock.value('height').to_f.mm
        panel_t = CurvedBlock.value('panel_thickness').to_f.mm
        rib_t = CurvedBlock.value('rib_thickness').to_f.mm
        rib_w = CurvedBlock.value('rib_width').to_f.mm
        model.start_operation('Vẽ Cục Bo Cong', true)
        group = ents.add_group
        group.name = CurvedBlock.value('name').to_s
        group.layer = model.layers.add(CurvedBlock.value('tag').to_s)
        ge = group.entities
        # Tấm cong: dải mặt đứng theo cung, có bề dày hướng tâm.
        pts.each_cons(2) do |p,q|
          v = q-p
          len = v.length
          next if len < 0.01.mm
          tangent = v.normalize
          normal = Geom::Vector3d.new(-tangent.y,tangent.x,0)
          normal.length = panel_t
          p2 = p.offset(normal)
          q2 = q.offset(normal)
          face = ge.add_face(p,q,q.offset(Z_AXIS,height),p.offset(Z_AXIS,height))
          face.reverse! if face && face.normal.z < 0
          side = ge.add_face(p2,q2,q2.offset(Z_AXIS,height),p2.offset(Z_AXIS,height))
          ge.add_face(p,q,p2,q2)
          ge.add_face(p.offset(Z_AXIS,height),q.offset(Z_AXIS,height),q2.offset(Z_AXIS,height),p2.offset(Z_AXIS,height))
        end
        # Sườn ngang dạng tấm đứng theo phương bán kính, phân bố dọc cung.
        cross_count = [[CurvedBlock.value('cross_ribs').to_i,1].max,20].min
        (1..cross_count).each do |i|
          idx = ((pts.length-1)*i.to_f/(cross_count+1)).round
          p = pts[idx]
          q = pts[[idx+1,pts.length-1].min]
          tangent = q-p
          tangent.length = rib_w
          base = p.offset(tangent.reverse, rib_w/2.0)
          top = base.offset(Z_AXIS,height)
          add_box_from_axes(ge, base, tangent, Z_AXIS, rib_t, height, rib_w)
        end
        # Sườn dọc phân bố theo chiều cao, chạy theo cung.
        long_count = [[CurvedBlock.value('long_ribs').to_i,1].max,20].min
        (1..long_count).each do |i|
          z = height*i.to_f/(long_count+1)
          pts.each_cons(2) do |p,q|
            pz = p.offset(Z_AXIS,z)
            qz = q.offset(Z_AXIS,z)
            vec = q-p
            normal = Geom::Vector3d.new(-vec.y,vec.x,0)
            normal.length = rib_t
            ge.add_face(pz,qz,qz.offset(normal),pz.offset(normal))
          end
        end
        group.set_attribute('TT_CurvedBlock','radius_mm',CurvedBlock.value('radius').to_f)
        group.set_attribute('TT_CurvedBlock','auto_notch',CurvedBlock.value('auto_notch') ? true : false)
        model.commit_operation
        model.selection.clear
        model.selection.add(group)
      rescue StandardError
        model.abort_operation
        raise
      end

      def add_box_from_axes(entities, origin, axis_x, axis_z, thickness, height, width)
        # Dùng hai mặt song song và mặt nối; tránh gọi boolean nặng.
        x = axis_x.clone
        x.length = width
        y = Geom::Vector3d.new(-x.y,x.x,0)
        y.length = thickness
        z = axis_z.clone
        z.length = height
        p0=origin
        p1=p0.offset(x); p2=p1.offset(y); p3=p0.offset(y)
        [p0,p1,p2,p3].each do |p|
          top=p.offset(z)
          entities.add_face(p,p1,p1.offset(z),top) if p==p0
        end
        entities.add_face(p0,p1,p2,p3)
        entities.add_face(p0.offset(z),p1.offset(z),p2.offset(z),p3.offset(z))
      end
    end
  end
end
