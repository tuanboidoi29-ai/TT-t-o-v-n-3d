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
      v = Sketchup.read_default('TRẦN TUẤN NỘI THẤT', 'contact_profile_prefix', 'ABF_').to_s.strip
      v.empty? ? 'ABF_' : v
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
      raise 'Instance ABF_ không được để trống.' if name_prefix.empty?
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
        <label>INSTANCE ABF_</label><input id="prefix" value="#{CGI.escapeHTML(prefix)}">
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
      VK_SHIFT = 16
      VK_TAB = 9
      VK_RETURN = 13
      VK_ESCAPE = 27
      def initialize
        @reference = nil
        @targets = []
        @shift = false
        @hover = nil
      end
      def activate; status; end
      def onKeyDown(key, _repeat, _flags, view)
        case key
        when VK_SHIFT
          @shift = true
          status
          true
        when VK_TAB
          ContactProfile.settings
          true
        when VK_RETURN
          create_profiles
          view.invalidate
          true
        when VK_ESCAPE
          @reference = nil
          @targets.clear
          status
          view.invalidate
          true
        else
          false
        end
      end
      def onKeyUp(key, _repeat, _flags, _view)
        @shift = false if key == VK_SHIFT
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
        if @reference.nil?
          @reference = item
        elsif @shift
          @targets << item unless item == @reference || @targets.include?(item)
        else
          UI.beep
        end
        status
        view.invalidate
      end
      def draw(view)
        return unless @hover && @hover.valid?
        view.drawing_color = (@hover == @reference ? Sketchup::Color.new(255,145,40) : Sketchup::Color.new(40,180,255))
        view.line_width = 3
        view.draw_bounds(@hover.bounds)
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
        ph.do_pick(x,y)
        ph.count.times do |i|
          path = ph.path_at(i)
          next unless path
          obj = path.reverse.find { |e| (e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)) && e.valid? }
          return obj if obj
        end
        nil
      rescue StandardError
        nil
      end
      def status
        if @reference
          Sketchup.status_text = "TẠO TIẾP DIỆN | A: #{@reference.name} | B đã chọn: #{@targets.length} | SHIFT+Click chọn B | ENTER tạo | TAB cài đặt | ESC hủy"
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
        edges.each do |edge|
          a = moved[edge.start]
          b = moved[edge.end]
          next unless a && b && a.distance(b) > 0.001
          shifted = target.definition.entities.add_line(a,b)
          if shifted
            shifted.layer = layer
            shifted.set_attribute('TT_CONTACT_PROFILE','offset_of',edge.persistent_id)
          end
        end
      end
      def create_profiles
        unless @reference && @reference.valid?
          UI.messagebox('Hãy chọn khối A làm chuẩn.')
          return
        end
        targets = @targets.select { |x| x && x.valid? && x != @reference }
        if targets.empty?
          UI.messagebox('Giữ SHIFT và click chọn ít nhất một khối B tiếp xúc với A.')
          return
        end
        model = Sketchup.active_model
        layer = model.layers[ContactProfile.tag_name] || model.layers.add(ContactProfile.tag_name)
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
              raise 'Khối A không có hình học.' if ref_entities.empty?
              entities.intersect_with(false, target.transformation, entities, @reference.transformation, false, ref_entities)
              fresh = entities.grep(Sketchup::Edge).reject { |e| before.include?(e.persistent_id) }
              raise 'Không tìm thấy giao tuyến giữa khối A và B.' if fresh.empty?
              offset_edges(target, fresh, layer)
              target.name = "#{ContactProfile.prefix}#{target.name}" unless target.name.to_s.start_with?(ContactProfile.prefix)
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
            UI.messagebox("Đã tạo tiếp diện cho #{success}/#{targets.length} khối B.\nTag: #{layer.name}\nOFFSET: #{ContactProfile.offset_mm} mm." + (errors.empty? ? '' : "\n\nLỗi:\n#{errors.join("\n")}"))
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
