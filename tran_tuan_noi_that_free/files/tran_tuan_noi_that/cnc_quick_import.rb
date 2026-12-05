# encoding: UTF-8
require 'sketchup.rb'
require 'json'

module TranTuanNoiThat
  module CNCQuickImport
    extend self

    DICT = 'TT_CNC_IMPORT'.freeze
    UNIT_SCALE = { 0 => 1.0, 1 => 25.4, 2 => 304.8, 4 => 1.0, 5 => 10.0, 6 => 1000.0, 8 => 0.001 }.freeze

    def read_pairs(path)
      raw = File.read(path, mode: 'r:BOM|UTF-8')
      lines = raw.gsub("\r\n", "\n").gsub("\r", "\n").split("\n")
      lines.pop while lines.last && lines.last.strip.empty?
      raise ArgumentError, 'DXF không đúng định dạng cặp group-code/value.' if lines.length < 2
      raise ArgumentError, 'DXF phải là tệp ASCII DXF.' unless lines.length.even?
      pairs = []
      lines.each_slice(2) do |code, value|
        next if code.nil? || value.nil?
        pairs << [Integer(code.strip), value.strip]
      rescue ArgumentError
        raise ArgumentError, "Group code DXF không hợp lệ: #{code.inspect}"
      end
      pairs
    end

    def units_scale(pairs)
      index = pairs.index { |code, value| code == 9 && value == '$INSUNITS' }
      return [1.0, 'mm_assumed'] unless index
      unit = nil
      pairs[(index + 1)..-1].to_a.each do |code, value|
        if code == 70
          unit = Integer(value) rescue nil
          break
        end
        break if code == 9
      end
      [UNIT_SCALE.fetch(unit, 1.0), unit ? "INSUNITS_#{unit}" : 'mm_assumed']
    end

    def parse(path)
      pairs = read_pairs(path)
      scale, units = units_scale(pairs)
      entities_index = pairs.index { |code, value| code == 2 && value.upcase == 'ENTITIES' }
      raise ArgumentError, 'DXF không có SECTION ENTITIES.' unless entities_index
      end_index = (entities_index + 1...pairs.length).find { |i| pairs[i][0] == 0 && pairs[i][1].upcase == 'ENDSEC' }
      raise ArgumentError, 'DXF thiếu ENDSEC.' unless end_index
      records = []
      current = nil
      pairs[(entities_index + 1)...end_index].each do |code, value|
        if code == 0
          records << current if current
          current = { 'type' => value.upcase, 'pairs' => [] }
        elsif current
          current['pairs'] << [code, value]
        end
      end
      records << current if current
      parsed = []
      parse_warnings = []
      index = 0
      while index < records.length
        record = records[index]
        if record['type'] == 'POLYLINE'
          header = record['pairs']
          layer = val(header, 8, '0')
          vertices = []
          index += 1
          while index < records.length && records[index]['type'] != 'SEQEND'
            vertex_record = records[index]
            if vertex_record['type'] == 'VERTEX'
              vp = vertex_record['pairs']
              vertices << [num(vp, 10) * scale, num(vp, 20) * scale, num(vp, 30) * scale]
            else
              parse_warnings << "Layer #{layer}: bỏ qua thực thể #{vertex_record['type']} nằm trong POLYLINE."
            end
            index += 1
          end
          if vertices.length >= 2
            parsed << { 'type' => 'LWPOLYLINE', 'layer' => layer, 'vertices' => vertices,
                        'closed' => (num(header, 70).to_i & 1) == 1, 'warnings' => [] }
          else
            parse_warnings << "Layer #{layer}: POLYLINE không đủ đỉnh nên đã bỏ qua."
          end
        elsif record['type'] == 'VERTEX' || record['type'] == 'SEQEND'
          parse_warnings << "DXF có #{record['type']} không thuộc POLYLINE; đã bỏ qua."
        else
          begin
            item = parse_entity(record, scale)
            parsed << item if item
            parse_warnings << "Layer #{val(record['pairs'], 8, '0')}: bỏ qua thực thể #{record['type']} không hợp lệ hoặc chưa hỗ trợ." unless item
          rescue StandardError => error
            parse_warnings << "Layer #{val(record['pairs'], 8, '0')}: lỗi #{record['type']}: #{error.message}"
          end
        end
        index += 1
      end
      raise ArgumentError, 'Không tìm thấy LINE, LWPOLYLINE/POLYLINE, CIRCLE hoặc ARC hợp lệ.' if parsed.empty?
      parsed = remove_duplicate_geometry(parsed, parse_warnings)
      { 'units' => units, 'scale' => scale, 'entities' => parsed,
        'warnings' => (parse_warnings + parsed.flat_map { |e| e['warnings'] || [] }).uniq }
    end

    def val(pairs, code, default = nil)
      pair = pairs.find { |c, _v| c == code }
      pair ? pair[1] : default
    end

    def num(pairs, code, default = 0.0)
      Float(val(pairs, code, default.to_s))
    rescue StandardError
      default.to_f
    end

    def parse_entity(record, scale)
      p = record['pairs']
      type = record['type']
      layer = val(p, 8, '0')
      z = num(p, 30, 0.0) * scale
      warnings = []
      case type
      when 'LINE'
        { 'type' => 'LINE', 'layer' => layer, 'start' => [num(p,10)*scale,num(p,20)*scale,z], 'end' => [num(p,11)*scale,num(p,21)*scale,num(p,31, z/scale)*scale], 'warnings' => warnings }
      when 'CIRCLE'
        radius = num(p,40) * scale
        return nil unless radius > 0
        { 'type' => type, 'layer' => layer, 'center' => [num(p,10)*scale,num(p,20)*scale,z], 'radius' => radius, 'warnings' => warnings }
      when 'ARC'
        radius = num(p,40) * scale
        return nil unless radius > 0
        { 'type' => type, 'layer' => layer, 'center' => [num(p,10)*scale,num(p,20)*scale,z], 'radius' => radius, 'start_angle' => num(p,50), 'end_angle' => num(p,51), 'warnings' => warnings }
      when 'LWPOLYLINE'
        vertices = []
        current = nil
        p.each do |code, value|
          if code == 10
            vertices << current if current
            current = [Float(value)*scale, 0.0, z]
          elsif code == 20 && current
            current[1] = Float(value)*scale
          elsif code == 30 && current
            current[2] = Float(value)*scale
          elsif code == 42 && Float(value).abs > 0.000001
            warnings << "Layer #{layer}: có bulge/polyline cong; bản nhập này giữ dây cung thẳng, cần xử lý cung riêng."
          end
        end
        vertices << current if current
        closed = (num(p,70).to_i & 1) == 1
        return nil if vertices.length < 2
        { 'type' => type, 'layer' => layer, 'vertices' => vertices, 'closed' => closed, 'warnings' => warnings }
      when 'POLYLINE'
        # Legacy POLYLINE is handled as a record group by the next parser revision.
        nil
      else
        nil
      end
    rescue StandardError => error
      nil
    end

    # Remove zero-length LINEs and exact duplicate LINE segments before SketchUp creation.
    # Coordinates are quantized to 0.001 mm to absorb insignificant DXF floating noise.
    def remove_duplicate_geometry(items, warnings)
      seen = {}
      result = []
      items.each do |item|
        if item['type'] == 'LINE'
          a = item['start'].map { |v| (v.to_f * 1000).round }
          b = item['end'].map { |v| (v.to_f * 1000).round }
          if a == b
            warnings << "Layer #{item['layer']}: đã loại LINE có chiều dài bằng 0."
            next
          end
          key = [a, b].sort
          if seen[key]
            warnings << "Layer #{item['layer']}: đã loại LINE trùng lặp."
            next
          end
          seen[key] = true
        elsif item['type'] == 'LWPOLYLINE'
          points = item['vertices']
          cleaned = []
          points.each do |point|
            q = point.map { |v| (v.to_f * 1000).round }
            cleaned << point unless cleaned.last && cleaned.last.map { |v| (v.to_f * 1000).round } == q
          end
          if item['closed'] && cleaned.length > 2 &&
             cleaned.first.map { |v| (v.to_f * 1000).round } == cleaned.last.map { |v| (v.to_f * 1000).round }
            cleaned.pop
          end
          item['vertices'] = cleaned
          if cleaned.length < 2
            warnings << "Layer #{item['layer']}: đã loại polyline không đủ đỉnh sau khi làm sạch."
            next
          end
        end
        result << item
      end
      result
    end

    def layer_depth(layer)
      match = layer.to_s.match(/(?:^|_)(?:KERF|VGROOVE|V_GROOVE|CUT|DRILL)_?Z(\d+(?:[._]\d+)?)/i)
      match ? match[1].tr('_', '.').to_f : nil
    end

    def layer_kind(layer)
      name = layer.to_s.upcase
      return 'EDGE_BANDING' if name =~ /ABF|EB_\d+/
      return 'KERF' if name.include?('KERF')
      return 'V_GROOVE' if name.include?('VGROOVE') || name.include?('V_GROOVE')
      return 'DRILL' if name.include?('DRILL') || name.include?('HOLE')
      return 'CUT_OUT' if name.include?('CUT')
      'GEOMETRY'
    end

    def point(coords)
      Geom::Point3d.new(coords[0].mm, coords[1].mm, coords[2].mm)
    end

    def import_file(path)
      data = parse(path)
      model = Sketchup.active_model
      model.start_operation('TT CNC - Quick Import DXF', true)
      begin
        root = model.entities.add_group
        root.name = "TT_DXF_#{File.basename(path, '.*')}"
        root.set_attribute(DICT, 'source_file', path)
        root.set_attribute(DICT, 'units', data['units'])
        root.set_attribute(DICT, 'entity_count', data['entities'].length)
        layer_groups = {}
        data['entities'].each do |item|
          layer = item['layer'].to_s
          group = layer_groups[layer] ||= begin
            g = root.entities.add_group
            g.name = layer.empty? ? '0' : layer
            g.set_attribute(DICT, 'layer', layer)
            g.set_attribute(DICT, 'kind', layer_kind(layer))
            depth = layer_depth(layer)
            g.set_attribute(DICT, 'depth_mm', depth) if depth
            g
          end
          entities = group.entities
          case item['type']
          when 'LINE'
            entities.add_line(point(item['start']), point(item['end']))
          when 'LWPOLYLINE'
            pts = item['vertices'].map { |v| point(v) }
            edges = entities.add_edges(pts)
            if item['closed'] && pts.length >= 3 && pts.map(&:z).max - pts.map(&:z).min < 0.001
              face = entities.add_face(pts)
              face.reverse! if face && face.normal.z < 0
            end
          when 'CIRCLE'
            center = point(item['center'])
            edges = entities.add_circle(center, Z_AXIS, item['radius'].mm, 48)
            entities.add_face(edges) if edges && edges.length >= 3
          when 'ARC'
            center = point(item['center'])
            start_a = item['start_angle'].degrees
            end_a = item['end_angle'].degrees
            sweep = (end_a - start_a) % 360.0
            sweep = 360.0 if sweep <= 0.0001
            xaxis = Geom::Vector3d.new(1,0,0)
            normal = Z_AXIS
            entities.add_arc(center, xaxis, normal, item['radius'].mm, start_a, start_a + sweep, 24)
          end
        end
        root.set_attribute(DICT, 'warnings', data['warnings'])
        model.commit_operation
        { 'group' => root, 'count' => data['entities'].length, 'layers' => layer_groups.keys, 'warnings' => data['warnings'], 'units' => data['units'] }
      rescue StandardError
        model.abort_operation
        raise
      end
    end

    def show
      dialog = UI::HtmlDialog.new(dialog_title: 'TT CNC – QUICK IMPORT DXF / ABF', preferences_key: 'TT_CNC_QuickImport', scrollable: true, resizable: true, width: 700, height: 520, style: UI::HtmlDialog::STYLE_DIALOG)
      html = <<~HTML
        <!doctype html><html lang="vi"><head><meta charset="utf-8"><style>
        body{font:14px Segoe UI,Arial;background:#f3f5f7;color:#263746;padding:18px}
        .card{background:white;border:1px solid #dce2e8;border-radius:9px;padding:14px;margin-bottom:12px}
        button{border:0;border-radius:7px;padding:11px 16px;background:#236b9b;color:white;cursor:pointer}
        .muted{color:#687581}.warn{background:#fff4dc;padding:10px;border-radius:7px}
        </style></head><body><h2>Quick Import DXF / ABF</h2>
        <div class="card"><p>Đọc DXF ASCII: LINE, LWPOLYLINE, POLYLINE/VERTEX, CIRCLE, ARC; giữ Layer, phân loại ABF/KERF/V-GROOVE/DRILL/CUT, đọc Z và tự loại LINE trùng/độ dài 0.</p>
        <p class="warn">Đơn vị lấy từ $INSUNITS; nếu DXF không khai báo sẽ giả định mm. Polyline có bulge hiện nhập theo dây cung thẳng. Chưa xử lý XLSX/CSV tem, block INSERT, SPLINE và lỗ khoan theo quy ước riêng của từng xưởng.</p>
        <button onclick="sketchup.import_dxf()">CHỌN VÀ NHẬP DXF</button></div>
        <div class="card"><div id="result" class="muted">Chưa nhập tệp.</div></div>
        <script>function showResult(r){document.getElementById('result').textContent='Đã nhập '+r.count+' đối tượng · Layer: '+r.layers.join(', ')+' · Đơn vị: '+r.units+(r.warnings.length?' · Cảnh báo: '+r.warnings.join(' | '):'')}</script>
        </body></html>
      HTML
      dialog.set_html(html)
      dialog.add_action_callback('import_dxf') do |_ctx|
        path = UI.openpanel('Chọn file DXF', nil, 'DXF Files|*.dxf||')
        next unless path
        begin
          result = import_file(path)
          dialog.execute_script("showResult(#{result.reject { |k,_| k == 'group' }.to_json})")
          UI.messagebox("Đã nhập DXF: #{result['count']} thực thể, #{result['layers'].length} Layer. Kiểm tra đơn vị, Layer và chiều sâu trước khi đưa sang CAM.")
        rescue StandardError => error
          UI.messagebox("Quick Import thất bại: #{error.class}: #{error.message}")
        end
      end
      dialog.show
      true
    rescue StandardError => error
      UI.messagebox("Không mở được Quick Import: #{error.class}: #{error.message}")
      false
    end
  end
end
