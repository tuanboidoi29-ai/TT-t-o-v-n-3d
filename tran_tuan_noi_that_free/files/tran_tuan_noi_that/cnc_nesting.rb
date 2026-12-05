# encoding: UTF-8
require 'sketchup.rb'
require 'json'

module TranTuanNoiThat
  module CNCNesting
    extend self

    DICT = 'TT_CNC_WORKFLOW'.freeze
    PREVIEW_NAME = 'TT_CNC_NESTING_PREVIEW'.freeze

    def workflow
      TranTuanNoiThat::CNCWorkflow
    end

    def settings
      workflow.settings
    end

    def parts
      workflow.parts
    end

    # Guillotine 2D nesting for rectangular board parts.
    # Rotation is permitted only when grain direction explicitly allows it.
    def calculate_nesting(source_parts = parts, config = settings)
      width = Float(config['sheet_width_mm']) - 2.0 * Float(config['margin_mm'])
      height = Float(config['sheet_height_mm']) - 2.0 * Float(config['margin_mm'])
      raise ArgumentError, 'Khổ ván hữu dụng không hợp lệ.' unless width > 0 && height > 0

      gap = [Float(config['tool_diameter_mm']), 0.0].max
      items = source_parts.map do |part|
        workflow.validate_part!(part)
        l = Float(part['length_mm'])
        w = Float(part['width_mm'])
        raise ArgumentError, "Chi tiết #{part['name']} có kích thước vượt giới hạn." if l <= 0 || w <= 0
        grain = part['grain_direction'].to_s.upcase
        rotatable = %w[NONE ANY FREE].include?(grain)
        { 'part' => part, 'length' => l, 'width' => w, 'rotatable' => rotatable }
      end.sort_by { |item| -(item['length'] * item['width']) }

      sheets = []
      items.each do |item|
        candidates = []
        sheets.each_with_index do |sheet, si|
          sheet['free'].each_with_index do |free, fi|
            orientations = [[item['length'], item['width'], false]]
            orientations << [item['width'], item['length'], true] if item['rotatable'] && item['length'] != item['width']
            orientations.each do |pw, ph, rotated|
              rw = pw + gap
              rh = ph + gap
              next if rw > free['w'] + 0.0001 || rh > free['h'] + 0.0001
              leftover_h = free['h'] - rh
              leftover_w = free['w'] - rw
              score = [ [leftover_w, leftover_h].min, [leftover_w, leftover_h].max ]
              candidates << [score, si, fi, pw, ph, rotated, rw, rh]
            end
          end
        end

        if candidates.empty?
          orientations = [[item['length'], item['width'], false]]
          orientations << [item['width'], item['length'], true] if item['rotatable'] && item['length'] != item['width']
          fit = orientations.find { |pw, ph, _r| pw + gap <= width && ph + gap <= height }
          raise ArgumentError, "Chi tiết #{item['part']['name']} không lọt khổ ván hữu dụng #{width.round(1)} x #{height.round(1)} mm." unless fit
          sheets << { 'free' => [{ 'x' => 0.0, 'y' => 0.0, 'w' => width, 'h' => height }], 'placements' => [] }
          si = sheets.length - 1
          free = sheets[si]['free'][0]
          pw, ph, rotated = fit
          place(sheets[si], 0, free, item, pw, ph, rotated, gap)
        else
          chosen = candidates.min_by { |entry| entry[0] }
          _score, si, fi, pw, ph, rotated, _rw, _rh = chosen
          place(sheets[si], fi, sheets[si]['free'][fi], item, pw, ph, rotated, gap)
        end
      end

      result = {
        'schema_version' => 1,
        'units' => 'mm',
        'algorithm' => 'guillotine_rectangular_v1',
        'sheet_width_mm' => Float(config['sheet_width_mm']),
        'sheet_height_mm' => Float(config['sheet_height_mm']),
        'margin_mm' => Float(config['margin_mm']),
        'tool_gap_mm' => gap,
        'sheet_count' => sheets.length,
        'placements' => sheets.each_with_index.flat_map do |sheet, index|
          sheet['placements'].map { |p| p.merge('sheet' => index + 1) }
        end
      }
      validate_result!(result, width, height)
      result
    end

    def place(sheet, free_index, free, item, pw, ph, rotated, gap)
      sheet['free'].delete_at(free_index)
      x = free['x']
      y = free['y']
      used_w = pw + gap
      used_h = ph + gap
      right = { 'x' => x + used_w, 'y' => y, 'w' => free['w'] - used_w, 'h' => used_h }
      top = { 'x' => x, 'y' => y + used_h, 'w' => free['w'], 'h' => free['h'] - used_h }
      # Non-overlapping guillotine split; choose the split with the larger remaining free area.
      split_a = [right, { 'x' => x, 'y' => y + used_h, 'w' => free['w'], 'h' => free['h'] - used_h }]
      split_b = [{ 'x' => x + used_w, 'y' => y, 'w' => free['w'] - used_w, 'h' => free['h'] }, top]
      area_a = split_a.sum { |r| r['w'] * r['h'] }
      area_b = split_b.sum { |r| r['w'] * r['h'] }
      (area_a >= area_b ? split_a : split_b).each do |rect|
        sheet['free'] << rect if rect['w'] > 0.01 && rect['h'] > 0.01
      end
      sheet['placements'] << {
        'part_id' => item['part']['id'],
        'name' => item['part']['name'],
        'x_mm' => x, 'y_mm' => y,
        'length_mm' => pw, 'width_mm' => ph,
        'rotated' => rotated,
        'grain_direction' => item['part']['grain_direction'],
        'thickness_mm' => item['part']['thickness_mm'],
        'material' => item['part']['material'],
        'color_code' => item['part']['color_code']
      }
    end

    def validate_result!(result, usable_w, usable_h)
      placements = result['placements']
      placements.each do |p|
        x = p['x_mm']; y = p['y_mm']; w = p['length_mm']; h = p['width_mm']
        raise 'Nesting vượt biên khổ ván.' if x < -0.001 || y < -0.001 || x + w > usable_w + 0.001 || y + h > usable_h + 0.001
      end
      placements.group_by { |p| p['sheet'] }.each_value do |group|
        group.combination(2) do |a, b|
          overlap_x = [a['x_mm'] + a['length_mm'], b['x_mm'] + b['length_mm']].min - [a['x_mm'], b['x_mm']].max
          overlap_y = [a['y_mm'] + a['width_mm'], b['y_mm'] + b['width_mm']].min - [a['y_mm'], b['y_mm']].max
          raise 'Phát hiện chi tiết chồng lấn trong sơ đồ Nesting.' if overlap_x > 0.001 && overlap_y > 0.001
        end
      end
      true
    end

    def import_selection
      selection = Sketchup.active_model.selection.to_a
      instances = selection.select { |entity| entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance) }
      raise ArgumentError, 'Hãy chọn một hoặc nhiều Group/Component tấm ván trước.' if instances.empty?
      imported = []
      instances.each do |entity|
        next unless entity.valid?
        bounds = entity.bounds
        dims = [bounds.width.to_mm, bounds.height.to_mm, bounds.depth.to_mm].sort.reverse
        length_mm, width_mm, thickness_mm = dims
        next if length_mm <= 0.1 || width_mm <= 0.1 || thickness_mm <= 0.1
        material = entity.material ? entity.material.name.to_s : ''
        label = entity.name.to_s.strip
        label = entity.definition.name.to_s if label.empty? && entity.is_a?(Sketchup::ComponentInstance)
        label = "Tấm #{entity.persistent_id}" if label.empty?
        imported << workflow.add_part(
          'id' => "SU-#{entity.persistent_id}", 'source' => 'sketchup_selection_aabb',
          'name' => label, 'material' => material, 'color_code' => '',
          'thickness_mm' => thickness_mm, 'length_mm' => length_mm, 'width_mm' => width_mm,
          'grain_direction' => 'X',
          'geometry' => { 'method' => 'world_axis_aligned_bounds', 'source_persistent_id' => entity.persistent_id }
        )
      end
      raise ArgumentError, 'Không tìm thấy Group/Component có đủ 3 kích thước hợp lệ.' if imported.empty?
      imported.length
    end

    def run
      raise ArgumentError, 'Hàng đợi chưa có chi tiết. Hãy đưa chi tiết vào Unified Part Queue trước.' if parts.empty?
      result = calculate_nesting
      model = Sketchup.active_model
      model.start_operation('TT CNC - Tạo sơ đồ Nesting', true)
      begin
        old = model.entities.grep(Sketchup::Group).find { |g| g.name == PREVIEW_NAME }
        old.erase! if old && old.valid?
        preview = model.entities.add_group
        preview.name = PREVIEW_NAME
        result['placements'].each do |p|
          sheet_x = (p['sheet'] - 1) * (result['sheet_width_mm'] + 100.0)
          x = (sheet_x + result['margin_mm'] + p['x_mm']).mm
          y = (result['margin_mm'] + p['y_mm']).mm
          w = p['length_mm'].mm
          h = p['width_mm'].mm
          pts = [[x, y, 0], [x + w, y, 0], [x + w, y + h, 0], [x, y + h, 0]]
          face = preview.entities.add_face(pts)
          next unless face
          face.material = Sketchup::Color.new(170, 205, 225)
          face.back_material = face.material
          face.edges.each { |edge| edge.set_attribute(DICT, 'part_id', p['part_id']) }
          face.set_attribute(DICT, 'part_id', p['part_id'])
          face.set_attribute(DICT, 'part_name', p['name'])
          face.set_attribute(DICT, 'sheet', p['sheet'])
          face.set_attribute(DICT, 'rotated', p['rotated'])
        end
        preview.set_attribute(DICT, 'nesting_result', result)
        model.set_attribute(DICT, 'nesting_result', result)
        model.commit_operation
      rescue StandardError
        model.abort_operation
        raise
      end
      result
    end

    def model
      Sketchup.active_model
    end

    def show
      result = nil
      dialog = UI::HtmlDialog.new(
        dialog_title: 'TT CNC – AUTO NESTING',
        preferences_key: 'TT_CNC_Nesting',
        scrollable: true, resizable: true, width: 760, height: 620,
        style: UI::HtmlDialog::STYLE_DIALOG
      )
      html = <<~HTML
        <!doctype html><html lang="vi"><head><meta charset="utf-8"><style>
        body{font:14px Segoe UI,Arial;background:#f3f5f7;color:#263746;padding:18px}
        .card{background:#fff;border:1px solid #dce2e8;border-radius:9px;padding:14px;margin-bottom:12px}
        button{border:0;border-radius:7px;padding:11px 16px;background:#236b9b;color:#fff;cursor:pointer}
        .muted{color:#687581}.warn{background:#fff4dc;padding:10px;border-radius:7px}
        </style></head><body><h2>Auto Nesting – Xếp ván chữ nhật</h2>
        <div class="card"><p>Thuật toán Guillotine 2D · sắp xếp theo diện tích giảm dần · kiểm tra biên và chồng lấn.</p>
        <p class="muted">Chỉ xoay 90° khi Grain Direction là NONE / ANY / FREE. Các chi tiết khóa vân giữ nguyên hướng.</p>
        <p class="warn">Nhập Selection dùng Bounding Box theo trục thế giới; chỉ phù hợp tấm chữ nhật đặt vuông trục. Kiểm tra lại kích thước và vân gỗ trước khi gia công.</p><p id="queue" class="muted">Đang đọc hàng đợi…</p><button onclick="sketchup.import_selection()">LẤY CHI TIẾT ĐANG CHỌN</button> <button onclick="sketchup.run_nesting()">TẠO SƠ ĐỒ NESTING</button>
        <button onclick="sketchup.close_dialog()" style="background:#e3e9ee;color:#263746">Đóng</button></div>
        <div class="card"><div id="result" class="muted">Chưa tạo sơ đồ.</div></div>
        <script>
        function showQueue(n){document.getElementById('queue').textContent='Số chi tiết trong hàng đợi: '+n}
        function showResult(r){document.getElementById('result').textContent='Số tấm: '+r.sheet_count+' · Số chi tiết: '+r.placements.length+' · Xem nhóm TT_CNC_NESTING_PREVIEW trong mô hình.'}
        </script></body></html>
      HTML
      dialog.set_html(html)
      dialog.add_action_callback('import_selection') do |_ctx|
        begin
          count = import_selection
          dialog.execute_script("showQueue(#{parts.length})")
          UI.messagebox("Đã thêm/cập nhật #{count} chi tiết từ Selection. Kích thước lấy theo Bounding Box trục thế giới; cần kiểm tra trước khi gia công.")
        rescue StandardError => error
          UI.messagebox("Nhập Selection thất bại: #{error.class}: #{error.message}")
        end
      end
      dialog.add_action_callback('run_nesting') do |_ctx|
        begin
          result = run
          dialog.execute_script("showResult(#{result.to_json})")
          UI.messagebox("Đã tạo sơ đồ Nesting: #{result['placements'].length} chi tiết / #{result['sheet_count']} tấm. Đây là sơ đồ chữ nhật 2D, chưa phải đường chạy dao.")
        rescue StandardError => error
          UI.messagebox("Nesting chưa thực hiện: #{error.class}: #{error.message}")
        end
      end
      dialog.add_action_callback('close_dialog') { |_ctx| dialog.close }
      dialog.show
      dialog.execute_script("showQueue(#{parts.length})")
      true
    rescue StandardError => error
      UI.messagebox("Không mở được Auto Nesting: #{error.class}: #{error.message}")
      false
    end
  end
end
