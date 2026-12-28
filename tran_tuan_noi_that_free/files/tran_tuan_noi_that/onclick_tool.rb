# encoding: UTF-8
# TRẦN TUẤN NỘI THẤT - ONCLICK
# Liên kết chuyển động nhiều Group/Component, thao tác click để mở/đóng.
require 'sketchup.rb'
require 'json'

module TranTuanNoiThat
  module OnClick
    extend self
    DICT = 'TT_ONCLICK'.freeze
    KEY = 'links_v1'.freeze

    def links
      raw = Sketchup.active_model.get_attribute(DICT, KEY, '[]').to_s
      value = JSON.parse(raw)
      value.is_a?(Array) ? value : []
    rescue StandardError
      []
    end

    def save_links(value)
      Sketchup.active_model.set_attribute(DICT, KEY, JSON.generate(value))
    end

    def selected_instances
      Sketchup.active_model.selection.to_a.select do |e|
        (e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)) && e.valid?
      end
    end

    def configure
      instances = selected_instances
      if instances.length < 2
        UI.messagebox('Hãy chọn ít nhất 2 Group/Component trong SketchUp trước khi mở ONCLICK.')
        return false
      end
      current = links
      ids = instances.map(&:persistent_id)
      old = current.find { |g| (g['members'] || []).map { |m| m['pid'].to_i }.sort == ids.sort }
      members = instances.map do |e|
        saved = old && (old['members'] || []).find { |m| m['pid'].to_i == e.persistent_id }
        {
          'pid' => e.persistent_id,
          'name' => e.name.to_s.empty? ? e.definition.name.to_s : e.name.to_s,
          'kind' => (saved || {})['kind'] || 'rotate',
          'axis' => (saved || {})['axis'] || 'x',
          'angle' => (saved || {})['angle'] || 90.0,
          'distance' => (saved || {})['distance'] || 300.0,
          'duration' => (saved || {})['duration'] || 0.5,
          'direction' => (saved || {})['direction'] || 1
        }
      end
      @editing_members = members
      show_dialog
    end

    def show_dialog
      @dialog.close if @dialog && @dialog.visible?
      @dialog = UI::HtmlDialog.new(
        dialog_title: 'ONCLICK - LIÊN KẾT CHUYỂN ĐỘNG',
        preferences_key: 'TT_ONCLICK_SETTINGS',
        width: 650, height: 570, resizable: true,
        style: UI::HtmlDialog::STYLE_DIALOG
      )
      @dialog.add_action_callback('save') do |_ctx, payload|
        begin
          data = JSON.parse(payload.to_s)
          raise 'Cần ít nhất 2 đối tượng.' unless data.is_a?(Array) && data.length >= 2
          data.each do |m|
            m['axis'] = 'x' unless %w[x y z].include?(m['axis'].to_s)
            m['kind'] = 'slide' if m['kind'].to_s == 'slide'
            m['kind'] = 'rotate' unless m['kind'] == 'slide'
            m['angle'] = [[Float(m['angle']), -360.0].max, 360.0].min
            m['distance'] = [[Float(m['distance']), 0.0].max, 5000.0].min
            m['duration'] = [[Float(m['duration']), 0.1].max, 10.0].min
            m['direction'] = m['direction'].to_i < 0 ? -1 : 1
          end
          list = links
          pids = data.map { |m| m['pid'].to_i }.sort
          list.reject! { |g| (g['members'] || []).map { |m| m['pid'].to_i }.sort == pids }
          list << { 'id' => "link_#{Time.now.to_i}", 'members' => data, 'opened' => false }
          save_links(list)
          @dialog.close
          UI.messagebox('Đã lưu nhóm liên kết ONCLICK. Chọn công cụ ONCLICK rồi click vào một đối tượng trong nhóm để chạy.')
        rescue StandardError => error
          UI.messagebox("Không lưu được cấu hình ONCLICK: #{error.message}")
        end
      end
      rows = (@editing_members || []).map do |m|
        <<~ROW
          <tr data-pid="#{m['pid']}">
            <td>#{CGI.escapeHTML(m['name'].to_s)}</td>
            <td><select class="kind"><option value="rotate" #{m['kind']=='rotate' ? 'selected' : ''}>Xoay</option><option value="slide" #{m['kind']=='slide' ? 'selected' : ''}>Trượt</option></select></td>
            <td><select class="axis"><option value="x" #{m['axis']=='x' ? 'selected' : ''}>X</option><option value="y" #{m['axis']=='y' ? 'selected' : ''}>Y</option><option value="z" #{m['axis']=='z' ? 'selected' : ''}>Z</option></select></td>
            <td><input class="angle" type="number" value="#{m['angle']}" step="1"></td>
            <td><input class="distance" type="number" value="#{m['distance']}" step="1"></td>
            <td><input class="duration" type="number" value="#{m['duration']}" step="0.1"></td>
            <td><select class="direction"><option value="1" #{m['direction'].to_i >= 0 ? 'selected' : ''}>+</option><option value="-1" #{m['direction'].to_i < 0 ? 'selected' : ''}>−</option></select></td>
          </tr>
        ROW
      end.join
      html = <<~HTML
        <!doctype html><html><head><meta charset="utf-8"><style>
        body{font:13px Arial;padding:14px;color:#222}h2{margin:0 0 8px}
        p{color:#555}table{border-collapse:collapse;width:100%;font-size:12px}
        th,td{border:1px solid #ddd;padding:6px;text-align:center}th{background:#eee}
        input,select{width:65px;padding:5px}td:first-child{text-align:left;max-width:140px;word-break:break-word}
        button{margin-top:14px;padding:9px 18px;background:#1769aa;color:white;border:0;border-radius:4px;cursor:pointer}
        </style></head><body>
        <h2>ONCLICK · Nhóm chuyển động liên kết</h2>
        <p>Mỗi đối tượng có kiểu chuyển động, trục, góc xoay, khoảng trượt, thời gian và chiều riêng. Giá trị khoảng trượt tính bằng mm.</p>
        <table><thead><tr><th>Đối tượng</th><th>Kiểu</th><th>Trục</th><th>Góc °</th><th>Trượt mm</th><th>Giây</th><th>Chiều</th></tr></thead><tbody>#{rows}</tbody></table>
        <button onclick="save()">LƯU LIÊN KẾT</button>
        <script>
        function save(){
          const data=[...document.querySelectorAll('tbody tr')].map(r=>({
            pid:Number(r.dataset.pid),name:r.cells[0].innerText,
            kind:r.querySelector('.kind').value,axis:r.querySelector('.axis').value,
            angle:Number(r.querySelector('.angle').value),distance:Number(r.querySelector('.distance').value),
            duration:Number(r.querySelector('.duration').value),direction:Number(r.querySelector('.direction').value)
          }));
          window.sketchup.save(JSON.stringify(data));
        }
        </script></body></html>
      HTML
      @dialog.set_html(html)
      @dialog.show
    end

    def activate
      @tool = Tool.new
      Sketchup.active_model.select_tool(@tool)
      @tool
    end

    def find_instance(pid)
      Sketchup.active_model.find_entity_by_persistent_id(pid.to_i)
    rescue StandardError
      nil
    end

    def toggle_for(entity)
      return unless entity
      group = links.find { |g| (g['members'] || []).any? { |m| m['pid'].to_i == entity.persistent_id } }
      unless group
        UI.messagebox('Đối tượng này chưa nằm trong nhóm liên kết ONCLICK. Hãy chọn các đối tượng và mở Cài đặt ONCLICK.')
        return
      end
      return if @animating
      animate(group)
    end

    def animate(group)
      model = Sketchup.active_model
      members = (group['members'] || []).filter_map do |m|
        e = find_instance(m['pid'])
        next unless e && e.valid? && (e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance))
        { entity: e, data: m, start: e.transformation, bounds: e.bounds }
      end
      return if members.empty?
      opening = !group['opened']
      max_duration = members.map { |x| x[:data]['duration'].to_f }.max
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @animating = true
      model.start_operation('ONCLICK - Chuyển động liên kết', true)
      timer = nil
      timer = UI.start_timer(0.016, true) do
        begin
          elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          done = elapsed >= max_duration
          members.each do |item|
            e = item[:entity]
            d = item[:data]
            duration = [d['duration'].to_f, 0.1].max
            t = [[elapsed / duration, 0.0].max, 1.0].min
            t = t * t * (3.0 - 2.0 * t)
            t = 1.0 - t if !opening
            if d['kind'] == 'slide'
              vector = axis_vector(d['axis'], item[:start]) * (d['distance'].to_f * d['direction'].to_i * t)
              e.transformation = Geom::Transformation.translation(vector) * item[:start]
            else
              bb = item[:bounds]
              pivot = Geom::Point3d.new((bb.min.x+bb.max.x)/2.0,(bb.min.y+bb.max.y)/2.0,(bb.min.z+bb.max.z)/2.0)
              axis = axis_vector(d['axis'], item[:start])
              angle = d['angle'].to_f * d['direction'].to_i * t * Math::PI / 180.0
              e.transformation = Geom::Transformation.rotation(pivot, axis, angle) * item[:start]
            end
          end
          model.active_view.invalidate
          if done
            UI.stop_timer(timer) if timer
            group['opened'] = opening
            save_links(links.map { |g| g['id'] == group['id'] ? group : g })
            model.commit_operation
            @animating = false
          end
        rescue StandardError => error
          UI.stop_timer(timer) if timer
          model.abort_operation
          @animating = false
          puts "[TT ONCLICK animation] #{error.class}: #{error.message}"
        end
      end
    rescue StandardError => error
      model.abort_operation rescue nil
      @animating = false
      UI.messagebox("ONCLICK: #{error.message}")
    end

    def axis_vector(axis, tr)
      local = case axis.to_s
      when 'y' then Geom::Vector3d.new(0,1,0)
      when 'z' then Geom::Vector3d.new(0,0,1)
      else Geom::Vector3d.new(1,0,0)
      end
      v = local.transform(tr)
      v.normalize!
      v
    end

    class Tool
      def activate
        Sketchup.set_status_text('ONCLICK: rê chuột để nhận diện đối tượng trong nhóm · click để mở/đóng · ESC thoát')
      end
      def picked_instance(ph)
        path = ph.path_at(0) if ph.respond_to?(:path_at)
        Array(path).reverse.find do |item|
          item.is_a?(Sketchup::Group) || item.is_a?(Sketchup::ComponentInstance)
        end
      rescue StandardError
        item = ph.best_picked
        item if item.is_a?(Sketchup::Group) || item.is_a?(Sketchup::ComponentInstance)
      end
      def onMouseMove(_flags, x, y, view)
        ph = view.pick_helper
        ph.do_pick(x,y)
        @hover = picked_instance(ph)
        view.invalidate
      rescue StandardError
        @hover = nil
      end
      def draw(view)
        return unless @hover && @hover.valid?
        view.drawing_color = Sketchup::Color.new(30,150,255,180)
        view.line_width = 3
        view.draw_bounds(@hover.bounds)
      rescue StandardError
      end
      def onLButtonDown(_flags, x, y, view)
        ph = view.pick_helper
        ph.do_pick(x,y)
        entity = picked_instance(ph) || @hover
        TranTuanNoiThat::OnClick.toggle_for(entity)
      end
      def onCancel(_reason, _view)
        Sketchup.active_model.select_tool(nil)
      end
    end
  end
end
