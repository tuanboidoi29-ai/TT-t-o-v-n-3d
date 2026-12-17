# encoding: UTF-8
require 'net/http'
require 'uri'
# HỖ TRỢ THIẾT KẾ - MVP dựng tủ áo theo thông số đã xác nhận.
# Bộ phân tích hiện là local parser; chưa giả lập kết nối mô hình AI bên ngoài.
module TranTuanNoiThat
  module DesignAssist
    extend self

    PREF = 'TranTuanNoiThat.DesignAssist'.freeze

    def show
      if @dialog && @dialog.visible?
        @dialog.bring_to_front
        return
      end
      @dialog = UI::HtmlDialog.new(
        dialog_title: 'TRẦN TUẤN - HỖ TRỢ THIẾT KẾ',
        preferences_key: PREF,
        scrollable: true,
        resizable: true,
        width: 760,
        height: 760,
        style: UI::HtmlDialog::STYLE_DIALOG
      )
      @dialog.set_html(dialog_html)
      @dialog.add_action_callback('analyze') do |_ctx, request|
        prompt = request.to_s.strip
        if prompt.empty?
          notify('Vui lòng nhập mô tả thiết kế.', 'error')
          next
        end
        @dialog.execute_script("window.ttDesignBusy()")
        Thread.new do
          begin
            result = analyze_with_ai(prompt)
            UI.start_timer(0, false) do
              if @dialog && @dialog.visible?
                @last_proposal = result
                @dialog.execute_script("window.ttDesignResult(#{JSON.generate(result)})")
              end
            end
          rescue StandardError => error
            message = error.message.to_s
            UI.start_timer(0, false) { notify("AI không phân tích được: #{message}", 'error') if @dialog && @dialog.visible? }
          end
        end
      end
      @dialog.add_action_callback('create_model') do |_ctx|
        begin
          raise 'Chưa có đề xuất hợp lệ. Hãy phân tích yêu cầu trước.' unless @last_proposal && @last_proposal[:ready]
          create_wardrobe(@last_proposal)
          notify('Đã tạo Group tủ và các chi tiết riêng. Có thể Undo bằng Ctrl+Z.', 'ok')
        rescue StandardError => error
          notify("Không tạo được mô hình: #{error.message}", 'error')
        end
      end
      @dialog.show
    end

    def analyze_with_ai(text)
      api_key = ENV['OPENAI_API_KEY'].to_s.strip
      raise 'Chưa cấu hình OPENAI_API_KEY trên Windows. Hãy thêm khóa API vào biến môi trường rồi mở lại SketchUp.' if api_key.empty?

      previous = @last_proposal ? JSON.generate(@last_proposal) : 'Chưa có phương án trước.'
      instructions = <<~PROMPT
        Bạn là trợ lý thiết kế nội thất sản xuất cho xưởng đồ gỗ Việt Nam.
        Phân tích yêu cầu tiếng Việt và chỉ trả về một JSON object hợp lệ, không Markdown.
        Schema: {"ready":boolean,"product":"tên sản phẩm","product_type":"wardrobe hoặc unsupported","dimensions":{"width":number|null,"depth":number|null,"height":number|null,"thickness":number},"missing":["thông tin cần hỏi"],"plan":["bước/phương án"],"note":"ghi chú giới hạn và giả định"}.
        Tuyệt đối không tự bịa kích thước hoặc tự biến giả định thành số liệu đã xác nhận.
        Kích thước đầu ra dùng mm. Chỉ đặt ready=true khi sản phẩm là tủ áo và cả rộng, sâu, cao đều được người dùng nêu rõ hoặc xác nhận trước đó.
        Độ dày mặc định 17.5 mm nếu người dùng không nêu độ dày. Nếu thiếu kích thước, đặt ready=false và hỏi đúng thông tin còn thiếu.
        Nếu yêu cầu là loại nội thất khác, product_type=unsupported, ready=false và giải thích chưa hỗ trợ dựng hình loại đó.
        Phương án cần hướng đến sản xuất, không phải hình minh họa trang trí. Không tuyên bố đã kiểm định tiêu chuẩn nếu chưa có dữ liệu.
        Phương án MVP hiện chỉ dựng được tủ áo dạng thùng cơ bản gồm hai hông, nóc, đáy, hậu; không tự thêm cánh, ngăn kéo, phụ kiện nếu chưa có module dựng tương ứng.
        Phương án trước (chỉ dùng làm ngữ cảnh, không coi là xác nhận mới): #{previous}
      PROMPT

      uri = URI('https://api.openai.com/v1/responses')
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = 20
      http.read_timeout = 120
      request = Net::HTTP::Post.new(uri.request_uri)
      request['Authorization'] = "Bearer #{api_key}"
      request['Content-Type'] = 'application/json'
      request['Accept'] = 'application/json'
      request.body = JSON.generate({
        model: 'gpt-6.3-astra',
        instructions: instructions,
        input: text,
        store: false,
        text: { format: { type: 'json_object' } }
      })
      response = http.request(request)
      payload = JSON.parse(response.body.to_s) rescue {}
      unless response.code.to_i.between?(200, 299)
        detail = payload.dig('error', 'message') || "HTTP #{response.code}"
        raise "OpenAI API: #{detail}"
      end

      output_text = payload['output_text'].to_s
      if output_text.empty?
        chunks = Array(payload['output']).flat_map { |item| Array(item['content']) }
        output_text = chunks.select { |item| item['type'] == 'output_text' }.map { |item| item['text'].to_s }.join("\\n")
      end
      raise 'API không trả về nội dung phân tích.' if output_text.strip.empty?
      parsed = JSON.parse(output_text)
      dims = parsed['dimensions'].is_a?(Hash) ? parsed['dimensions'] : {}
      width = dims['width'] || dims['width_mm']
      depth = dims['depth'] || dims['depth_mm']
      height = dims['height'] || dims['height_mm']
      thickness = dims['thickness'] || dims['thickness_mm'] || 17.5
      width = Float(width) rescue nil
      depth = Float(depth) rescue nil
      height = Float(height) rescue nil
      thickness = Float(thickness) rescue 17.5
      missing = Array(parsed['missing']).map(&:to_s)
      type = parsed['product_type'].to_s
      supported = type == 'wardrobe'
      dims_ok = [width, depth, height].all? { |v| v && v > 0 } &&
                width <= 6000 && depth <= 2000 && height <= 4000 && thickness > 0 && thickness < 100
      ready = parsed['ready'] == true && supported && dims_ok && missing.empty?
      unless supported
        missing << 'Hiện bản dựng tự động mới hỗ trợ tủ áo dạng thùng cơ bản.'
      end
      unless dims_ok
        missing << 'Cần xác nhận lại kích thước rộng, sâu, cao và độ dày hợp lệ.'
      end
      {
        ready: ready,
        status: ready ? 'ĐÃ PHÂN TÍCH · CHỜ DUYỆT' : 'CẦN BỔ SUNG / CHƯA HỖ TRỢ',
        request: text,
        product: parsed['product'].to_s.empty? ? 'NỘI THẤT' : parsed['product'].to_s,
        product_type: type,
        dimensions: { width: width, depth: depth, height: height, thickness: thickness },
        missing: missing.uniq,
        plan: Array(parsed['plan']).map(&:to_s),
        note: parsed['note'].to_s + ' · Phân tích bởi OpenAI Responses API.'
      }
    rescue JSON::ParserError => error
      raise "Không đọc được JSON từ AI: #{error.message}"
    end

    def analyze_request(text)
      clean = text.to_s.strip
      raise 'Vui lòng nhập mô tả thiết kế.' if clean.empty?
      nums = clean.scan(/\d+(?:[.,]\d+)?/).map { |v| v.tr(',', '.').to_f }
      width = dimension_from(clean, ['rộng', 'ngang', 'width', 'w'])
      depth = dimension_from(clean, ['sâu', 'sâu', 'depth', 'd'])
      height = dimension_from(clean, ['cao', 'height', 'h'])
      if nums.length >= 3 && (!width || !depth || !height)
        width ||= nums[0]
        depth ||= nums[1]
        height ||= nums[2]
      end
      missing = []
      missing << 'Chiều rộng tủ (mm)' unless width && width > 0
      missing << 'Chiều sâu tủ (mm)' unless depth && depth > 0
      missing << 'Chiều cao tủ (mm)' unless height && height > 0
      dims_ok = missing.empty? && width <= 6000 && depth <= 2000 && height <= 4000
      missing << 'Kích thước vượt giới hạn kiểm tra sơ bộ; vui lòng xác nhận lại.' if missing.empty? && !dims_ok
      ready = missing.empty? && dims_ok
      {
        ready: ready,
        status: ready ? 'ĐÃ PHÂN TÍCH · CHỜ DUYỆT' : 'CẦN BỔ SUNG THÔNG TIN',
        request: clean,
        product: 'TỦ ÁO - CẤU TRÚC CƠ BẢN',
        dimensions: { width: width, depth: depth, height: height, thickness: 17.5 },
        missing: missing,
        plan: ready ? [
          'Tạo Group cha: TỦ ÁO',
          'Tạo Group con: THÙNG TỦ',
          'Tạo từng chi tiết riêng: Hông trái, Hông phải, Nóc, Đáy, Hậu',
          'Gán Instance Name, Tag và metadata kích thước cho từng chi tiết',
          'Không tạo hình học rời ngoài các Group'
        ] : [],
        note: 'Bộ phân tích hiện tại nhận dạng thông số tủ áo cơ bản. Chưa kết nối AI/API ngôn ngữ lớn; các kiểu đồ nội thất khác chưa được tự dựng.'
      }
    end

    def dimension_from(text, labels)
      labels.each do |label|
        match = text.match(/#{Regexp.escape(label)}\s*[:=]?\s*(\d+(?:[.,]\d+)?)/i)
        return match[1].tr(',', '.').to_f if match
      end
      nil
    end

    def create_wardrobe(proposal)
      d = proposal[:dimensions]
      w = d[:width].to_f.mm
      depth = d[:depth].to_f.mm
      h = d[:height].to_f.mm
      t = d[:thickness].to_f.mm
      raise 'Kích thước không hợp lệ.' unless w > 2*t && depth > t && h > 2*t
      model = Sketchup.active_model
      model.start_operation('HỖ TRỢ THIẾT KẾ - TẠO TỦ ÁO', true)
      root = model.active_entities.add_group
      root.name = 'TỦ ÁO'
      root.set_attribute('TT_DESIGN_ASSIST', 'product_type', 'wardrobe')
      root.set_attribute('TT_DESIGN_ASSIST', 'width_mm', d[:width])
      root.set_attribute('TT_DESIGN_ASSIST', 'depth_mm', d[:depth])
      root.set_attribute('TT_DESIGN_ASSIST', 'height_mm', d[:height])
      carcass = root.entities.add_group
      carcass.name = 'THÙNG TỦ'
      carcass.layer = tag_for(model, 'TT_AI_THUNG_TU')
      parts = [
        ['HÔNG TRÁI', [0, 0, 0], [t, 0, 0], [t, depth, 0], [0, depth, 0], h],
        ['HÔNG PHẢI', [w-t, 0, 0], [w, 0, 0], [w, depth, 0], [w-t, depth, 0], h],
        ['NÓC', [t, 0, h-t], [w-t, 0, h-t], [w-t, depth, h-t], [t, depth, h-t], t],
        ['ĐÁY', [t, 0, 0], [w-t, 0, 0], [w-t, depth, 0], [t, depth, 0], t],
        ['HẬU', [t, depth, t], [w-t, depth, t], [w-t, depth, h-t], [t, depth, h-t], -t]
      ]
      parts.each do |name, p1, p2, p3, p4, push_depth|
        part = carcass.entities.add_group
        part.name = name
        part.layer = tag_for(model, 'TT_AI_CHI_TIET')
        part.set_attribute('TT_DESIGN_ASSIST', 'instance_name', name)
        part.set_attribute('TT_DESIGN_ASSIST', 'thickness_mm', d[:thickness])
        part.set_attribute('TT_DESIGN_ASSIST', 'part_type', 'panel')
        face = part.entities.add_face(p1, p2, p3, p4)
        raise "Không tạo được mặt chi tiết #{name}." unless face
        face.reverse! if face.normal.z < 0 && name != 'HẬU'
        face.reverse! if face.normal.y > 0 && name == 'HẬU'
        face.pushpull(push_depth)
      end
      root.layer = tag_for(model, 'TT_AI_SAN_PHAM')
      model.commit_operation
      model.selection.clear
      model.selection.add(root)
      model.active_view.zoom(root)
      true
    rescue StandardError
      model.abort_operation if model && model.respond_to?(:abort_operation)
      raise
    end

    def tag_for(model, name)
      model.layers[name] || model.layers.add(name)
    end

    def notify(message, kind = 'ok')
      return unless @dialog && @dialog.visible?
      @dialog.execute_script("window.ttDesignNotice(#{JSON.generate(message.to_s)},#{JSON.generate(kind)})")
    end

    def dialog_html
      <<~HTML
        <!doctype html><html lang="vi"><head><meta charset="UTF-8"><style>
        *{box-sizing:border-box}body{margin:0;padding:22px;background:#071a30;color:#f4f8ff;font:14px Arial}
        header{padding:18px;border-radius:12px;background:linear-gradient(120deg,#0754a0,#147fe5)}
        h2{margin:0 0 6px;font-size:21px}p{color:#c9e3ff;line-height:1.5;margin:5px 0}
        textarea{width:100%;height:150px;margin-top:16px;padding:13px;border:1px solid #3979b5;border-radius:9px;background:#0b2745;color:white;font:14px Arial;resize:vertical}
        button{border:0;border-radius:8px;padding:12px 17px;margin:12px 8px 0 0;background:#1679df;color:white;font-weight:bold;cursor:pointer}
        button.secondary{background:#244866}button:disabled{opacity:.4;cursor:not-allowed}
        .panel{margin-top:15px;padding:15px;border:1px solid #28547d;border-radius:10px;background:#0b2745}
        #status{font-weight:bold;color:#80c5ff}#result{white-space:pre-wrap;line-height:1.65;color:#e5f2ff}
        .hint{font-size:12px;color:#a9c7e4}#notice{margin-top:12px;color:#8fd5a8;min-height:20px}
        </style></head><body>
        <header><h2>HỖ TRỢ THIẾT KẾ</h2><p>Nhập mô tả tự do. Hệ thống phân tích thông số, trình bày phương án và chờ bạn duyệt trước khi tạo hình học SketchUp.</p></header>
        <textarea id="request" placeholder="Ví dụ: Thiết kế tủ áo rộng 2400 mm, sâu 600 mm, cao 2200 mm. Ván dày 17.5 mm..."></textarea>
        <div><button onclick="analyze()">PHÂN TÍCH YÊU CẦU</button><button id="create" class="secondary" disabled onclick="sketchup.create_model()">DUYỆT & TẠO MÔ HÌNH</button></div>
        <section class="panel"><div id="status">TRẠNG THÁI: CHỜ YÊU CẦU</div><div id="result" style="margin-top:10px">Chưa có dữ liệu phân tích.</div></section>
        <div id="notice"></div><p class="hint">AI dùng OpenAI Responses API qua biến môi trường OPENAI_API_KEY. API có thể phát sinh phí riêng. Bản dựng hiện chỉ tạo thùng tủ áo cơ bản; chưa tạo cánh, ngăn kéo, phụ kiện hoặc bản vẽ kỹ thuật.</p>
        <script>
        function analyze(){const v=document.getElementById('request').value;document.getElementById('status').textContent='ĐANG PHÂN TÍCH YÊU CẦU…';document.getElementById('create').disabled=true;sketchup.analyze(v)}
        window.ttDesignBusy=function(){document.getElementById('status').textContent='TRẠNG THÁI: AI ĐANG PHÂN TÍCH…';document.getElementById('result').textContent='Đang gửi yêu cầu đến AI. Vui lòng chờ…';document.getElementById('create').disabled=true};
        window.ttDesignResult=function(r){document.getElementById('status').textContent='TRẠNG THÁI: '+r.status;let s='Sản phẩm: '+r.product+'\n';if(r.dimensions){s+='Kích thước (mm): Rộng '+(r.dimensions.width||'—')+' × Sâu '+(r.dimensions.depth||'—')+' × Cao '+(r.dimensions.height||'—')+'\nĐộ dày mặc định: '+r.dimensions.thickness+' mm\n'}if(r.missing.length)s+='\nCẦN BỔ SUNG:\n• '+r.missing.join('\n• ');if(r.plan.length)s+='\n\nPHƯƠNG ÁN DỰ KIẾN:\n• '+r.plan.join('\n• ');s+='\n\n'+r.note;document.getElementById('result').textContent=s;document.getElementById('create').disabled=!r.ready};
        window.ttDesignNotice=function(m,k){const e=document.getElementById('notice');e.textContent=m;e.style.color=k==='error'?'#ff9d9d':'#8fd5a8'};
        </script></body></html>
      HTML
    end
  end
end
