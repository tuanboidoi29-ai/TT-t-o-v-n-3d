# encoding: UTF-8
# TRẦN TUẤN NỘI THẤT - TẠO TIẾP DIỆN (FREE)
module TranTuanNoiThat
  module ContactProfile
    extend self
    def offset_mm
      v = Sketchup.read_default('TRẦN TUẤN NỘI THẤT', 'contact_profile_offset_mm', 0.1).to_f
      v.finite? && v >= 0 ? v : 0.1
    end
    def prefix
      v = Sketchup.read_default('TRẦN TUẤN NỘI THẤT', 'contact_profile_prefix', 'ABF_TD').to_s.strip
      v.empty? ? 'ABF_TD' : v
    end
    def tag_name
      v = Sketchup.read_default('TRẦN TUẤN NỘI THẤT', 'contact_profile_tag', 'HANEN').to_s.strip
      v.empty? ? 'HANEN' : v
    end
    def save(offset, name_prefix, tag)
      offset = Float(offset)
      raise 'OFFSET phải là số không âm.' unless offset.finite? && offset >= 0
      name_prefix = name_prefix.to_s.strip
      tag = tag.to_s.strip
      raise 'Instance ABF_TD không được để trống.' if name_prefix.empty?
      raise 'Tên Tag/Layer không được để trống.' if tag.empty?
      Sketchup.write_default('TRẦN TUẤN NỘI THẤT', 'contact_profile_offset_mm', offset)
      Sketchup.write_default('TRẦN TUẤN NỘI THẤT', 'contact_profile_prefix', name_prefix)
      Sketchup.write_default('TRẦN TUẤN NỘI THẤT', 'contact_profile_tag', tag)
      true
    end
    def settings
      if @dialog && @dialog.visible?
        @dialog.bring_to_front
        return
      end
      @dialog = UI::HtmlDialog.new(dialog_title: 'CÀI ĐẶT TẠO TIẾP DIỆN', preferences_key: 'TT.ContactProfile.Settings', width: 420, height: 350, resizable: true, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.set_html(<<~HTML)
        <!doctype html><html lang="vi"><meta charset="utf-8"><style>
        body{font:14px Arial;background:#111827;color:#f8fafc;padding:20px}h2{color:#fb923c}
        label{display:block;margin:15px 0 6px;font-weight:bold}input{width:100%;box-sizing:border-box;padding:10px;background:#0b1220;color:white;border:1px solid #475569;border-radius:6px}
        button{margin-top:20px;width:100%;padding:11px;background:#ea580c;color:white;border:0;border-radius:7px;font-weight:bold}#msg{margin-top:12px}
        </style><body><h2>TẠO TIẾP DIỆN</h2>
        <label>OFFSET BIÊN DẠNG (mm)</label><input id="offset" type="number" min="0" step="0.1" value="#{offset_mm}">
        <label>INSTANCE GROUP TIẾP DIỆN</label><input id="prefix" value="#{CGI.escapeHTML(prefix)}">
        <label>TAGS / LAYER</label><input id="tag" value="#{CGI.escapeHTML(tag_name)}">
        <button onclick="sketchup.save(JSON.stringify({offset:offset.value,prefix:prefix.value,tag:tag.value}))">LƯU CÀI ĐẶT</button><div id="msg"></div>
        <script>function notice(m,ok){msg.textContent=m;msg.style.color=ok?'#86efac':'#fca5a5'}</script>
        </body></html>
      HTML
      @dialog.add_action_callback('save') do |_ctx, json|
        begin
          data = JSON.parse(json)
          save(data['offset'], data['prefix'], data['tag'])
          @dialog.execute_script("notice('Đã lưu thông số.',true)")
        rescue StandardError => e
          @dialog.execute_script("notice(#{JSON.generate(e.message)},false)")
        end
      end
      @dialog.show
    end
    def activate
      Sketchup.active_model.select_tool(Tool.new)
    end
    class Tool
      VK_TAB = 9
      VK_RETURN = 13
      VK_ESCAPE = 27
      def initialize
        @reference = nil
        @hover = nil
        @targets = []
      end
      def activate; status; end
      def onKeyDown(key, _repeat, _flags, view)
        case key
        when VK_TAB
          ContactProfile.settings
          true
        when VK_RETURN
          create_profiles
          view.invalidate
          true
        when VK_ESCAPE
          @reference = nil
          status
          view.invalidate
          true
        else
          false
        end
      end
      def onKeyUp(key, _repeat, _flags, _view)
        status
      end
      def onMouseMove(_flags, x, y, view)
        @hover = picked(view, x, y)
        view.tooltip = @hover ? (@hover.name.to_s.empty? ? @hover.typename : @hover.name) : 'Chọn Group/Component'
        view.invalidate
      end
      def onLButtonDown(_flags, x, y, view)
        item = picked(view, x, y)
        unless item
          UI.beep
          return
        end

        # Click lần 1: chọn tấm chuẩn A.
        # Click lần 2: chọn tấm tiếp giáp để xác nhận và tạo ngay
        # cho toàn bộ các tấm tiếp giáp quanh tấm chuẩn.
        unless @reference && @reference.valid?
          @reference = item
          @targets = []
          status
          view.invalidate
          return
        end

        if item == @reference
          UI.beep
          Sketchup.status_text = 'Đã chọn tấm chuẩn A. Hãy click lần 2 vào một tấm tiếp giáp để tạo ngay.'
          return
        end

        @hover = item
        create_profiles
        view.invalidate
      end
      def draw(view)
        return unless @hover && @hover.valid?
        view.drawing_color = (@hover == @reference ? Sketchup::Color.new(255,145,40) : Sketchup::Color.new(40,180,255))
        view.line_width = 3
        view.line_stipple = ''
        bounds = @hover.bounds
        corners = 8.times.map { |i| bounds.corner(i) }
        # SketchUp::View không có draw_bounds; vẽ 12 cạnh của bounding box.
        lines = [
          0,1, 1,3, 3,2, 2,0,
          4,5, 5,7, 7,6, 6,4,
          0,4, 1,5, 2,6, 3,7
        ]
        lines.each_slice(2) { |a,b| view.draw(GL_LINES, [corners[a], corners[b]]) }
      rescue StandardError => e
        puts "[TT ContactProfile draw] #{e.class}: #{e.message}"
      end
      def onCancel(_reason, view)
        @reference = nil
        @targets.clear
        status
        view.invalidate
      end
      private
      def picked(view, x, y)
        ph = view.pick_helper
        ph.do_pick(x, y)

        # path_at có thể trả về Array hoặc InstancePath tùy phiên bản SketchUp.
        ph.count.times do |i|
          picked_path = ph.path_at(i)
          next unless picked_path
          path_items = picked_path.respond_to?(:to_a) ? picked_path.to_a : Array(picked_path)
          obj = path_items.reverse.find do |entity|
            (entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)) &&
              entity.valid?
          end
          return obj if obj
        end

        # Fallback: dò tất cả đối tượng được pick, kể cả khi path_at không có.
        if ph.respond_to?(:all_picked)
          ph.all_picked.each do |entity|
            return entity if (entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)) && entity.valid?
          end
        end

        best = ph.best_picked
        return best if (best.is_a?(Sketchup::Group) || best.is_a?(Sketchup::ComponentInstance)) && best.valid?
        nil
      rescue StandardError => e
        puts "[TT ContactProfile pick] #{e.class}: #{e.message}"
        nil
      end
      def status
        if @reference
          Sketchup.status_text = "TẠO TIẾP DIỆN | Đã chọn tấm chuẩn: #{@reference.name} | ENTER tự quét tấm tiếp giáp và tạo cạnh tiếp xúc | TAB cài đặt | Click chọn lại | ESC hủy"
        else
          Sketchup.status_text = 'TẠO TIẾP DIỆN | Click chọn khối A làm chuẩn | TAB cài đặt'
        end
      end
      def offset_edges(target, edges, layer)
        distance = ContactProfile.offset_mm.mm
        edges.each { |edge| edge.layer = layer }
        return if distance <= 0
        inverse = target.transformation.inverse
        center = @reference.bounds.center.transform(inverse)
        dirs = Hash.new { |h,k| h[k] = [] }
        edges.each do |edge|
          tangent = edge.end.position - edge.start.position
          next if tangent.length < 0.001
          tangent.normalize!
          face = edge.faces.find { |f| f.valid? }
          next unless face
          normal = face.normal
          direction = tangent.cross(normal)
          next if direction.length < 0.001
          direction.normalize!
          midpoint = edge.start.position.offset(edge.end.position - edge.start.position, 0.5)
          direction.reverse! if direction.dot(center - midpoint) > 0
          dirs[edge.start] << direction
          dirs[edge.end] << direction
        end
        moved = {}
        dirs.each do |vertex, vectors|
          sum = Geom::Vector3d.new(0,0,0)
          vectors.each { |v| sum += v }
          next if sum.length < 0.001
          sum.normalize!
          moved[vertex] = vertex.position.offset(sum, distance)
        end
        shifted_edges = []
        edges.each do |edge|
          a = moved[edge.start]
          b = moved[edge.end]
          next unless a && b && a.distance(b) > 0.001
          shifted = target.definition.entities.add_line(a,b)
          if shifted
            shifted.layer = layer
            shifted.set_attribute('TT_CONTACT_PROFILE','offset_of',edge.persistent_id)
            shifted_edges << shifted
          end
        end
        shifted_edges
      end
      # So sánh AABB trong hệ tọa độ thế giới, cho phép khe sai số nhỏ do số học hình học.
      def near_bounds?(a, b, tolerance = 0.5.mm)
        aa = a.bounds
        bb = b.bounds
        3.times.all? do |axis|
          aa.max[axis] + tolerance >= bb.min[axis] &&
            bb.max[axis] + tolerance >= aa.min[axis]
        end
      end

      # Tìm đoạn cạnh trùng nhau giữa hai tấm, kể cả khi hai mặt phẳng vuông góc.
      def touching_edge_edges(target, reference, entities)
        tol = 0.5.mm
        inv = target.transformation.inverse
        created = []
        a_edges = target.definition.entities.grep(Sketchup::Edge)
        b_edges = reference.definition.entities.grep(Sketchup::Edge)
        a_edges.each do |ae|
          a0 = ae.start.position.transform(target.transformation)
          a1 = ae.end.position.transform(target.transformation)
          av = a1 - a0
          next if av.length < 0.01.mm
          av.normalize!
          b_edges.each do |be|
            b0 = be.start.position.transform(reference.transformation)
            b1 = be.end.position.transform(reference.transformation)
            bv = b1 - b0
            next if bv.length < 0.01.mm
            bv.normalize!
            next if av.cross(bv).length > 0.001
            next if (b0-a0).cross(av).length > tol || (b1-a0).cross(av).length > tol
            t0 = (b0-a0).dot(av)
            t1 = (b1-a0).dot(av)
            lo = [0.0, [t0,t1].min].max
            hi = [a0.distance(a1), [t0,t1].max].min
            next if hi-lo < 0.1.mm
            p0 = a0.offset(av, lo).transform(inv)
            p1 = a0.offset(av, hi).transform(inv)
            edge = entities.add_line(p0,p1)
            created << edge if edge && edge.valid?
          end
        end
        created.uniq
      end

      # Nhận diện cạnh của tấm đích nằm trên mặt của tấm chuẩn (tiếp xúc cạnh-mặt).
      # Ví dụ: cạnh đáy tấm đứng nằm trên mặt trên của tấm ngang.
      def edge_on_face_edges(target, reference)
        tolerance = 0.5.mm
        inverse = reference.transformation.inverse
        target_tr = target.transformation
        target_edges = target.definition.entities.grep(Sketchup::Edge)
        ref_faces = reference.definition.entities.grep(Sketchup::Face)
        result = []

        target_edges.each do |edge|
          p0_world = edge.start.position.transform(target_tr)
          p1_world = edge.end.position.transform(target_tr)
          ref_faces.each do |face|
            plane = face.plane
            a, b, c, d = plane
            normal_length = Math.sqrt(a*a + b*b + c*c)
            next if normal_length < 1.0e-9

            p0 = p0_world.transform(inverse)
            p1 = p1_world.transform(inverse)
            dist0 = (a*p0.x + b*p0.y + c*p0.z + d).abs / normal_length
            dist1 = (a*p1.x + b*p1.y + c*p1.z + d).abs / normal_length
            next if dist0 > tolerance || dist1 > tolerance

            # Cả hai đầu mút phải nằm trong hoặc trên biên mặt chuẩn.
            # Như vậy không lấy cạnh chỉ cắt xuyên qua mặt.
            inside0 = face.classify_point(p0)
            inside1 = face.classify_point(p1)
            accepted = [
              Sketchup::Face::PointInside,
              Sketchup::Face::PointOnEdge,
              Sketchup::Face::PointOnVertex
            ]
            next unless accepted.include?(inside0) && accepted.include?(inside1)

            result << edge
            break
          end
        end
        result.uniq
      end

      # Tạo đường tiếp diện cho hai mặt phẳng áp sát nhau (không xuyên/giao nhau).
      # Thuật toán chiếu hai mặt đồng phẳng về mặt phẳng 2D rồi lấy vùng giao.
      def touching_face_edges(target, reference, entities)
        tolerance = 0.5.mm
        target_tr = target.transformation
        ref_tr = reference.transformation
        inverse = target_tr.inverse
        created = []
        target_faces = target.definition.entities.grep(Sketchup::Face)
        ref_faces = reference.definition.entities.grep(Sketchup::Face)

        target_faces.each do |tf|
          tp = tf.outer_loop.vertices.map { |v| v.position.transform(target_tr) }
          next if tp.length < 3
          normal = tf.normal.transform(target_tr)
          next if normal.length < 0.0001
          normal.normalize!
          origin = tp.first
          axis_x = tp[1] - origin
          next if axis_x.length < 0.0001
          axis_x.normalize!
          axis_y = normal.cross(axis_x)
          next if axis_y.length < 0.0001
          axis_y.normalize!
          target_2d = tp.map { |p| [((p-origin).dot(axis_x)), ((p-origin).dot(axis_y))] }

          ref_faces.each do |rf|
            rp = rf.outer_loop.vertices.map { |v| v.position.transform(ref_tr) }
            next if rp.length < 3
            rn = rf.normal.transform(ref_tr)
            next if rn.length < 0.0001
            rn.normalize!
            next if normal.dot(rn).abs < 0.999
            next if rp.any? { |p| (p-origin).dot(normal).abs > tolerance }

            ref_2d = rp.map { |p| [((p-origin).dot(axis_x)), ((p-origin).dot(axis_y))] }
            clipped = clip_contact_polygon(target_2d, ref_2d)
            next if clipped.length < 3
            clipped.each_with_index do |a, i|
              b = clipped[(i+1) % clipped.length]
              next if Math.sqrt((a[0]-b[0])**2 + (a[1]-b[1])**2) < 0.01.mm
              wa = origin.offset(axis_x, a[0]).offset(axis_y, a[1])
              wb = origin.offset(axis_x, b[0]).offset(axis_y, b[1])
              la = wa.transform(inverse)
              lb = wb.transform(inverse)
              edge = entities.add_line(la, lb)
              created << edge if edge && edge.valid?
            end
          end
        end
        created.uniq
      end

      # Sutherland-Hodgman; phù hợp với mặt ván phẳng dạng lồi (chữ nhật/đa giác lồi).
      def clip_contact_polygon(subject, clipper)
        return [] if subject.length < 3 || clipper.length < 3
        area = clipper.each_with_index.sum { |p, i| q=clipper[(i+1)%clipper.length]; p[0]*q[1]-q[0]*p[1] }
        sign = area >= 0 ? 1.0 : -1.0
        output = subject
        clipper.each_with_index do |a, i|
          b = clipper[(i+1) % clipper.length]
          input = output
          output = []
          break if input.empty?
          inside = lambda { |p| sign * ((b[0]-a[0])*(p[1]-a[1])-(b[1]-a[1])*(p[0]-a[0])) >= -0.01.mm }
          intersection = lambda do |p, q|
            dx1=q[0]-p[0]; dy1=q[1]-p[1]
            dx2=b[0]-a[0]; dy2=b[1]-a[1]
            den=dx1*dy2-dy1*dx2
            next p if den.abs < 1.0e-9
            t=((a[0]-p[0])*dy2-(a[1]-p[1])*dx2)/den
            [p[0]+t*dx1,p[1]+t*dy1]
          end
          previous = input[-1]
          input.each do |current|
            if inside.call(current)
              output << intersection.call(previous,current) unless inside.call(previous)
              output << current
            elsif inside.call(previous)
              output << intersection.call(previous,current)
            end
            previous = current
          end
        end
        output
      end

      # Tạo Group tiếp diện với toàn bộ line đồng phẳng cùng Face của tấm B.
      def create_coplanar_profile_group(entities, source_edges, layer)
        faces = entities.grep(Sketchup::Face)
        raise 'Tấm B không có Face phẳng để đặt tiếp diện.' if faces.empty?
        points = source_edges.flat_map { |edge| [edge.start.position, edge.end.position] }
        candidates = faces.map do |face|
          a,b,c,d = face.plane
          len = Math.sqrt(a*a+b*b+c*c)
          next if len < 1.0e-9
          distances = points.map { |p| (a*p.x+b*p.y+c*p.z+d) / len }
          # Ưu tiên Face có nhiều điểm gần mặt phẳng nhất, sau đó tổng khoảng cách nhỏ.
          near = distances.count { |v| v.abs <= 1.0.mm }
          [face, near, distances.map(&:abs).sum / distances.length]
        end.compact
        face = candidates.select { |item| item[1] >= 2 }
                         .max_by { |item| [item[1], -item[2]] }&.first
        raise 'Không xác định được Face gia công của tấm B để đặt đường tiếp diện đồng phẳng.' unless face
        a,b,c,d = face.plane
        len = Math.sqrt(a*a+b*b+c*c)
        raise 'Face gia công không hợp lệ.' if len < 1.0e-9
        normal = Geom::Vector3d.new(a/len,b/len,c/len)
        group = entities.add_group
        group.name = 'ABF_TD'
        group.layer = layer
        made = 0
        source_edges.each do |edge|
          pair = [edge.start.position, edge.end.position]
          projected = pair.map do |point|
            signed = (a*point.x+b*point.y+c*point.z+d) / len
            point.offset(normal.reverse, signed)
          end
          next if projected[0].distance(projected[1]) <= 0.001
          # Kiểm tra lại: hai đầu mút đường mới phải nằm trên đúng mặt phẳng Face.
          coplanar = projected.all? do |point|
            ((a*point.x+b*point.y+c*point.z+d) / len).abs <= 0.001.mm
          end
          next unless coplanar
          line = group.entities.add_line(projected[0], projected[1])
          if line
            line.layer = layer
            made += 1
          end
        end
        # Chỉ đánh dấu Face sau khi đã tạo được ít nhất một đường đồng phẳng.
        if made > 0
          face.set_attribute('TT_ABF', 'has_contact_profile', true)
          face.set_attribute('TT_ABF', 'profile_instance', 'ABF_TD')
          face.set_attribute('TT_ABF', 'profile_layer', 'ABF_TD')
          face.set_attribute('TT_ABF', 'profile_group_pid', group.persistent_id)
          group.set_attribute('TT_ABF', 'target_face_pid', face.persistent_id)
          group.set_attribute('TT_ABF', 'target_face_entity_id', face.entityID)
          group.set_attribute('TT_ABF', 'profile_instance', 'ABF_TD')
          group.set_attribute('TT_ABF', 'profile_layer', 'ABF_TD')
        end
        if made.zero?
          face.delete_attribute('TT_ABF')
          group.erase!
          raise 'Không tạo được đường tiếp diện trên Face của tấm B.'
        end

        # Xóa các cạnh tiếp diện rời đã được sao chép vào Group con.
        # Không xóa cạnh đang thuộc Face của tấm B để bảo toàn topology tấm.
        source_edges.each do |edge|
          next unless edge.valid?
          edge.erase! if edge.faces.empty?
        end
        group
      end

      def create_profiles
        unless @reference && @reference.valid?
          UI.messagebox('Hãy chọn khối A làm chuẩn.')
          return
        end
        model = Sketchup.active_model
        scope = model.active_entities
        targets = scope.to_a.select do |obj|
          (obj.is_a?(Sketchup::Group) || obj.is_a?(Sketchup::ComponentInstance)) &&
            obj.valid? && obj != @reference && near_bounds?(@reference, obj)
        end
        if targets.empty?
          UI.messagebox('Không tìm thấy tấm nào ở gần tấm chuẩn trong vùng làm việc hiện tại.')
          return
        end
        layer = model.layers['ABF_TD'] || model.layers.add('ABF_TD')
        success = 0
        errors = []
        model.start_operation('TẠO TIẾP DIỆN', true)
        begin
          targets.each_with_index do |target, index|
            begin
              target.make_unique if target.is_a?(Sketchup::ComponentInstance) && target.definition.instances.length > 1
              entities = target.definition.entities
              before = entities.grep(Sketchup::Edge).map(&:persistent_id)
              ref_entities = @reference.definition.entities
              raise 'Khối A không có hình học.' if ref_entities.to_a.empty?
              # Tấm được click lần 1 luôn là A (tham chiếu), không phụ thuộc
              # phương ngang/đứng. Tấm click lần 2 là B cần tạo biên dạng.
              # Nhận diện các dạng tiếp xúc theo hình học thực:
              # (1) cạnh-cạnh trùng nhau;
              # (2) cạnh B nằm trên mặt A;
              # (3) mặt B áp lên mặt A: lấy đường bao vùng chồng lấp
              #     để tạo biên dạng tiếp xúc theo hình dạng thực của A.
              # Không dùng intersect_with để tránh tạo giao tuyến ngoài ý muốn.
              fresh = touching_edge_edges(target, @reference, entities)
              fresh.concat(edge_on_face_edges(target, @reference))
              fresh.concat(touching_face_edges(target, @reference, entities))
              fresh = fresh.compact.select { |edge| edge.valid? }.uniq
              raise 'Không tìm thấy vùng tiếp xúc hình học giữa tấm B và tấm A tham chiếu.' if fresh.empty?
              shifted = offset_edges(target, fresh, layer) || []
              profile_edges = (fresh + shifted).compact.select { |edge| edge.valid? }.uniq
              unless profile_edges.empty?
                # Chọn Face của tấm B phù hợp nhất với các cạnh tiếp diện,
                # chiếu điểm lên mặt phẳng Face rồi tạo hình học mới trong Group con.
                profile_group = create_coplanar_profile_group(entities, profile_edges, layer)
                profile_group.set_attribute('TT_CONTACT_PROFILE', 'reference_pid', @reference.persistent_id)
                profile_group.set_attribute('TT_CONTACT_PROFILE', 'profile_group', true)
              end
              # Giữ nguyên tên Group/Component gốc của tấm B.
              # Thông tin tiếp diện được lưu bằng Attribute, không đổi target.name.
              target.set_attribute('TT_CONTACT_PROFILE','reference_pid',@reference.persistent_id)
              target.set_attribute('TT_CONTACT_PROFILE','offset_mm',ContactProfile.offset_mm)
              target.set_attribute('TT_CONTACT_PROFILE','tag',layer.name)
              success += 1
            rescue StandardError => e
              errors << "#{index+1}. #{e.message}"
            end
          end
          if success.zero?
            model.abort_operation
            UI.messagebox("Không tạo được tiếp diện.\n#{errors.join("\n")}")
          else
            model.commit_operation
            model.selection.clear
            targets.each { |x| model.selection.add(x) if x.valid? }
            UI.messagebox("Đã tạo tiếp diện cho #{success}/#{targets.length} tấm tiếp giáp.\nTag: #{layer.name}\nOFFSET: #{ContactProfile.offset_mm} mm." + (errors.empty? ? '' : "\n\nLỗi:\n#{errors.join("\n")}"))
            @reference = nil
            @targets.clear
            status
          end
        rescue StandardError => e
          model.abort_operation
          UI.messagebox("Lỗi tạo tiếp diện: #{e.message}")
        end
      end
    end
  end
end
