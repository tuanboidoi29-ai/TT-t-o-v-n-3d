# encoding: UTF-8
# TRẦN TUẤN NỘI THẤT - TẠO TIẾP DIỆN
module TranTuanNoiThat
  module Contact
    extend self
    VERSION = '1.0.0'.freeze

    def offset_mm
      value = TranTuanNoiThat.setting('contact_offset_mm', 0.1).to_f
      value.finite? && value >= 0 ? value : 0.1
    end

    def instance_prefix
      value = TranTuanNoiThat.setting('contact_instance_prefix', 'ABF_').to_s.strip
      value.empty? ? 'ABF_' : value
    end

    def layer_name
      value = TranTuanNoiThat.setting('contact_layer_name', 'HANEN').to_s.strip
      value.empty? ? 'HANEN' : value
    end

    def save_settings(offset, prefix, layer)
      offset = offset.to_f
      raise 'OFFSET phải là số không âm.' unless offset.finite? && offset >= 0
      prefix = prefix.to_s.strip
      layer = layer.to_s.strip
      raise 'Instance prefix không được để trống.' if prefix.empty?
      raise 'Tên Tag/Layer không được để trống.' if layer.empty?
      TranTuanNoiThat.save_setting('contact_offset_mm', offset)
      TranTuanNoiThat.save_setting('contact_instance_prefix', prefix)
      TranTuanNoiThat.save_setting('contact_layer_name', layer)
      true
    end

    def show_settings
      if @dialog && @dialog.visible?
        @dialog.bring_to_front
        return
      end
      @dialog = UI::HtmlDialog.new(
        dialog_title: 'TRẦN TUẤN - CÀI ĐẶT TIẾP DIỆN',
        preferences_key: 'TranTuanNoiThat.Contact.Settings',
        scrollable: false, resizable: true, width: 430, height: 390,
        style: UI::HtmlDialog::STYLE_DIALOG
      )
      @dialog.set_html(settings_html)
      @dialog.add_action_callback('save_contact_settings') do |_ctx, json|
        begin
          data = JSON.parse(json)
          save_settings(data['offset'], data['prefix'], data['layer'])
          @dialog.execute_script("notice('Đã lưu cài đặt tiếp diện.', true)")
        rescue StandardError => error
          @dialog.execute_script("notice(#{JSON.generate(error.message)}, false)")
        end
      end
      @dialog.show
    end

    def settings_html
      <<~HTML
        <!doctype html><html lang="vi"><head><meta charset="utf-8"><style>
        *{box-sizing:border-box}body{margin:0;padding:20px;background:#111827;color:#eee;font:14px Arial}
        h2{margin:0 0 6px;color:#fb923c}p{color:#aab3c2;margin:0 0 18px}
        label{display:block;margin:14px 0 6px;font-weight:bold}input{width:100%;padding:10px;border:1px solid #475569;border-radius:7px;background:#0b1220;color:white}
        button{width:100%;margin-top:20px;padding:12px;border:0;border-radius:8px;background:#f97316;color:white;font-weight:bold}
        #msg{margin-top:12px;min-height:20px;color:#86efac}
        </style></head><body><h2>CÀI ĐẶT TẠO TIẾP DIỆN</h2><p>Thông số được lưu sau khi nhấn LƯU CÀI ĐẶT.</p>
        <label>OFFSET BIÊN DẠNG (mm)</label><input id="offset" type="number" min="0" step="0.1" value="#{offset_mm}">
        <label>INSTANCE PREFIX</label><input id="prefix" value="#{instance_prefix}">
        <label>TAGS / LAYER</label><input id="layer" value="#{layer_name}">
        <button onclick="save()">LƯU CÀI ĐẶT</button><div id="msg"></div>
        <script>
        function save(){sketchup.save_contact_settings(JSON.stringify({offset:Number(document.getElementById('offset').value),prefix:document.getElementById('prefix').value,layer:document.getElementById('layer').value}))}
        function notice(m,ok){document.getElementById('msg').style.color=ok?'#86efac':'#fca5a5';document.getElementById('msg').textContent=m}
        </script></body></html>
      HTML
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
        @shift_down = false
        @hover = nil
      end

      def activate
        update_status
      end

      def onKeyDown(key, _repeat, _flags, view)
        if key == VK_TAB
          Contact.show_settings
          return true
        elsif key == VK_SHIFT
          @shift_down = true
          update_status
          return true
        elsif key == VK_RETURN
          execute
          view.invalidate
          return true
        elsif key == VK_ESCAPE
          reset
          view.invalidate
          return true
        end
        false
      end

      def onKeyUp(key, _repeat, _flags, _view)
        @shift_down = false if key == VK_SHIFT
        update_status
      end

      def onMouseMove(_flags, x, y, view)
        @hover = picked_instance(view, x, y)
        view.tooltip = @hover ? (@hover.name.to_s.empty? ? @hover.typename : @hover.name) : 'Chọn Group/Component'
        view.invalidate
      end

      def onLButtonDown(_flags, x, y, view)
        item = picked_instance(view, x, y)
        unless item
          UI.beep
          return
        end
        if @reference.nil?
          @reference = item
        elsif item == @reference
          UI.beep
        elsif @shift_down
          @targets << item unless @targets.include?(item)
        else
          @targets << item unless @targets.include?(item)
        end
        update_status
        view.invalidate
      end

      def draw(view)
        return unless @hover && @hover.valid?
        view.drawing_color = @reference == @hover ? Sketchup::Color.new(255, 140, 40) : Sketchup::Color.new(40, 180, 255)
        view.line_width = 3
        view.draw_bounds(@hover.bounds)
      end

      def onCancel(_reason, view)
        reset
        view.invalidate
      end

      private

      def picked_instance(view, x, y)
        ph = view.pick_helper
        ph.do_pick(x, y)
        ph.count.times do |i|
          path = ph.path_at(i)
          next unless path
          candidate = path.reverse.find { |e| e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) }
          return candidate if candidate && candidate.valid?
        end
        nil
      rescue StandardError
        nil
      end

      def update_status
        if @reference.nil?
          Sketchup.status_text = 'TẠO TIẾP DIỆN | Click chọn khối A làm khối chuẩn.'
        else
          Sketchup.status_text = "TẠO TIẾP DIỆN | A: #{@reference.name} | Đã chọn #{@targets.length} khối B | Giữ SHIFT để chọn nhiều | ENTER tạo | TAB cài đặt | ESC xóa chọn."
        end
      end

      def reset
        @reference = nil
        @targets.clear
        update_status
      end

      def offset_contact_edges(target, edges, layer, reference)
        distance = Contact.offset_mm.mm
        if distance <= 0
          edges.each { |edge| edge.layer = layer }
          return
        end
        inverse = target.transformation.inverse
        ref_center = reference.bounds.center.transform(inverse)
        offsets = Hash.new { |hash, vertex| hash[vertex] = [] }
        edges.each do |edge|
          tangent = edge.end.position - edge.start.position
          next if tangent.length < 0.001
          tangent.normalize!
          face = edge.faces.find { |f| f.valid? }
          next unless face
          direction = tangent.cross(face.normal)
          next if direction.length < 0.001
          direction.normalize!
          midpoint = edge.start.position.offset(edge.end.position - edge.start.position, 0.5)
          toward_reference = ref_center - midpoint
          direction.reverse! if direction.dot(toward_reference) > 0
          offsets[edge.start] << direction
          offsets[edge.end] << direction
        end
        moved = {}
        offsets.each do |vertex, vectors|
          sum = Geom::Vector3d.new(0, 0, 0)
          vectors.each { |vector| sum += vector }
          next if sum.length < 0.001
          sum.normalize!
          moved[vertex] = vertex.position.offset(sum, distance)
        end
        edges.each do |edge|
          a = moved[edge.start]
          b = moved[edge.end]
          next unless a && b && a.distance(b) > 0.001
          shifted = target.definition.entities.add_line(a, b)
          if shifted
            shifted.layer = layer
            shifted.set_attribute('TT_CONTACT', 'created_by', 'TranTuanNoiThat')
            shifted.set_attribute('TT_CONTACT', 'reference_pid', reference.persistent_id)
            shifted.set_attribute('TT_CONTACT', 'offset_of', edge.persistent_id)
            shifted.set_attribute('TT_CONTACT', 'offset_mm', distance.to_mm)
          end
          edge.hidden = true
          edge.layer = layer
        end
      end

      def execute
        unless @reference && @reference.valid?
          UI.messagebox('Hãy click chọn khối A làm khối chuẩn trước.')
          return
        end
        targets = @targets.select { |x| x && x.valid? && x != @reference }
        if targets.empty?
          UI.messagebox('Hãy giữ SHIFT và chọn ít nhất một khối B tiếp xúc với A.')
          return
        end
        model = Sketchup.active_model
        layer = model.layers[Contact.layer_name] || model.layers.add(Contact.layer_name)
        prefix = Contact.instance_prefix
        success = 0
        failures = []
        model.start_operation('TRẦN TUẤN - TẠO TIẾP DIỆN', true)
        begin
          targets.each_with_index do |target, index|
            begin
              raise 'Khối B không còn hợp lệ.' unless target.valid?
              raise 'Chỉ hỗ trợ Group và Component.' unless target.respond_to?(:definition) && target.definition.respond_to?(:entities)
              if target.is_a?(Sketchup::ComponentInstance) && target.definition.instances.length > 1
                target.make_unique
              end
              target_entities = target.definition.entities
              before = target_entities.grep(Sketchup::Edge).map(&:persistent_id)
              reference_entities = @reference.definition.entities
              reference_faces = reference_entities.grep(Sketchup::Face)
              raise 'Khối A không có mặt hình học để tính tiếp diện.' if reference_faces.empty?
              target_entities.intersect_with(
                false,
                target.transformation,
                reference_entities,
                @reference.transformation,
                reference_faces
              )
              after = target_entities.grep(Sketchup::Edge)
              fresh = after.reject { |edge| before.include?(edge.persistent_id) }
              raise 'Không tìm thấy giao tuyến hình học. Hai khối có thể chỉ chạm tiếp tuyến hoặc không giao nhau.' if fresh.empty?
              offset_contact_edges(target, fresh, layer, @reference)
              fresh.each do |edge|
                edge.set_attribute('TT_CONTACT', 'created_by', 'TranTuanNoiThat')
                edge.set_attribute('TT_CONTACT', 'reference_pid', @reference.persistent_id)
                edge.set_attribute('TT_CONTACT', 'offset_mm', Contact.offset_mm)
              end
              original_name = target.name.to_s
              target.name = "#{prefix}#{original_name}" unless original_name.start_with?(prefix)
              target.set_attribute('TT_CONTACT', 'reference_pid', @reference.persistent_id)
              target.set_attribute('TT_CONTACT', 'layer_name', layer.name)
              target.set_attribute('TT_CONTACT', 'offset_mm', Contact.offset_mm)
              success += 1
            rescue StandardError => error
              failures << "#{index + 1}. #{error.message}"
            end
          end
          if success.zero?
            model.abort_operation
            UI.messagebox("Không tạo được tiếp diện.\n#{failures.join("\n")}")
          else
            model.commit_operation
            model.selection.clear
            targets.select(&:valid?).each { |item| model.selection.add(item) }
            message = "Đã tạo đường tiếp diện cho #{success}/#{targets.length} khối B.\nTag/Layer: #{layer.name}\nPrefix: #{prefix}\nOFFSET cài đặt: #{Contact.offset_mm} mm."
            message += "\n\nKhối chưa xử lý:\n#{failures.join("\n")}" unless failures.empty?
            UI.messagebox(message)
            reset
          end
        rescue StandardError => error
          model.abort_operation
          UI.messagebox("Lỗi tạo tiếp diện: #{error.message}")
        end
      end
    end
  end
end
