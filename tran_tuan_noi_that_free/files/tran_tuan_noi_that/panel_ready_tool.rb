# encoding: UTF-8
require 'sketchup.rb'

module TranTuanNoiThat
  module PanelReady
    extend self

    # Compatibility bridge: old callbacks may still resolve settings inside PanelReady.
    def setting(key, default = nil)
      TranTuanNoiThat.setting(key, default)
    end

    def save_setting(key, value)
      TranTuanNoiThat.save_setting(key, value)
    end

    TYPES = {
      'hoi_trai' => ['HỒI TRÁI', :vertical],
      'hoi_phai' => ['HỒI PHẢI', :vertical],
      'hoi_sau' => ['TẤM HẬU', :back],
      'tam_ngang_tren' => ['TẤM NGANG TRÊN', :horizontal],
      'tam_ngang_duoi' => ['TẤM NGANG DƯỚI', :horizontal]
    }.freeze

    def show
      @dialog.close if @dialog && @dialog.visible?
      @dialog = UI::HtmlDialog.new(dialog_title: 'THƯ VIỆN TẤM DỰNG SẴN',
        preferences_key: 'TT.PanelReady', width: 500, height: 440,
        resizable: true, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.add_action_callback('choose') do |_ctx, key|
        begin
          label, kind = TYPES.fetch(key.to_s)
          width = TranTuanNoiThat.setting('panel_ready_width', 600).to_f.mm
          height = TranTuanNoiThat.setting('panel_ready_height', 720).to_f.mm
          thickness = TranTuanNoiThat.setting('panel_ready_thickness', 17.5).to_f.mm
          @dialog.close
          Sketchup.active_model.select_tool(PlacementTool.new(key.to_s, label, kind, width, height, thickness))
        rescue StandardError => e
          UI.messagebox("Thư viện tấm: #{e.message}")
        end
      end
      @dialog.set_html(html)
      @dialog.show
    end

    def html
      cards = TYPES.map { |key, pair|
        %(<button onclick="sketchup.choose('#{key}')"><b>#{pair[0]}</b><small>Click để chọn và đặt ngay</small></button>)
      }.join
      <<~HTML
      <!doctype html><html><head><meta charset="utf-8"><style>
      *{box-sizing:border-box}body{font:14px Arial;background:#10243a;color:#fff;padding:16px;margin:0}
      h2{margin:0 0 8px}.hint{color:#bdd2e7;margin-bottom:14px}
      .grid{display:grid;grid-template-columns:1fr 1fr;gap:10px}
      button{height:112px;border:1px solid #5282aa;border-radius:9px;background:#173d60;color:white;cursor:pointer;font-size:15px}
      button:hover{background:#205783}small{display:block;margin-top:12px;color:#b9d8f5}
      </style></head><body><h2>THƯ VIỆN TẤM DỰNG SẴN</h2>
      <div class="hint">Chọn loại tấm để kích hoạt công cụ đặt trực tiếp trong SketchUp. Tấm hậu cho phép nhập độ dày tại VCB.</div>
      <div class="grid">#{cards}</div></body></html>
      HTML
    end

    class PlacementTool
      def initialize(key, label, kind, width, height, thickness)
        @key, @label, @kind = key, label, kind
        @width, @height, @thickness = width, height, thickness
        @ip = Sketchup::InputPoint.new
      end

      def activate
        Sketchup.status_text = "TT #{@label}: rê chuột xem trước · click đặt · #{@kind == :back ? 'nhập độ dày tại Measurements/VCB rồi Enter' : 'nhập kích thước tại Measurements nếu cần'} · ESC thoát."
      end

      def onMouseMove(_flags, x, y, view)
        @ip.pick(view, x, y)
        view.tooltip = @ip.tooltip if @ip.valid?
        view.invalidate
      end

      def draw(view)
        @ip.draw(view) if @ip.display?
        return unless @ip.valid?
        pts = outline(@ip.position)
        view.drawing_color = Sketchup::Color.new(70, 170, 255)
        view.line_width = 2
        view.draw(GL_LINE_STRIP, pts + [pts.first])
        view.invalidate
      rescue StandardError
        nil
      end

      def onLButtonDown(_flags, x, y, view)
        @ip.pick(view, x, y)
        return UI.beep unless @ip.valid?
        @origin = @ip.position
        create_instance(@origin)
        view.invalidate
      end

      # TAB switches the placed/selected component to SketchUp Scale tool.
      # The component is kept as a separate instance and its thickness is not
      # modified by the panel placement tool itself.
      def onKeyDown(key, _repeat, _flags, view)
        return unless key.to_i == 9 # VK_TAB
        model = Sketchup.active_model
        selected = model.selection.grep(Sketchup::ComponentInstance).last
        unless selected
          Sketchup.status_text = 'TT: Chọn một tấm Component rồi nhấn TAB để SCALE.'
          UI.beep
          return
        end
        model.select_tool(nil)
        Sketchup.send_action('selectScaleTool:')
        Sketchup.status_text = 'TT SCALE: đang dùng công cụ Scale của SketchUp. Lưu ý: công cụ chuẩn hiển thị tay nắm mặc định.'
        view.invalidate if view
      end

      def onUserText(text, view)
        value = text.to_s.to_l
        raise ArgumentError, 'Độ dày phải lớn hơn 0.' unless value > 0
        if @kind == :back
          @thickness = value
          TranTuanNoiThat.save_setting('panel_ready_thickness', value.to_mm)
          # Chỉ cập nhật thông số cho lần đặt tiếp theo; không tạo bản sao ngoài ý muốn.
          Sketchup.status_text = "TẤM HẬU: độ dày #{@thickness.to_mm.round(2)} mm. Click để đặt tấm tiếp theo."
        else
          @width = value
          Sketchup.status_text = "Kích thước đã nhận: #{value.to_mm.round(2)} mm. Click để đặt."
        end
        view.invalidate
      rescue StandardError => e
        UI.beep
        Sketchup.status_text = "Giá trị không hợp lệ: #{e.message}"
      end

      def onCancel(_reason, view)
        Sketchup.active_model.select_tool(nil)
        view.invalidate
      end

      private

      def outline(origin)
        if @kind == :horizontal
          [origin, origin.offset(X_AXIS,@width), origin.offset(X_AXIS,@width).offset(Y_AXIS,@height), origin.offset(Y_AXIS,@height)]
        else
          [origin, origin.offset(X_AXIS,@width), origin.offset(X_AXIS,@width).offset(Z_AXIS,@height), origin.offset(Z_AXIS,@height)]
        end
      end

      def create_instance(origin)
        return unless origin
        model = Sketchup.active_model
        model.start_operation("Tạo #{@label}", true)
        pts = outline(ORIGIN)
        normal = @kind == :horizontal ? Z_AXIS : Y_AXIS
        definition = model.definitions.add("#{@key.upcase}_#{Time.now.to_i}_#{rand(10000)}")
        face = definition.entities.add_face(pts)
        raise 'Không tạo được mặt tấm.' unless face
        face.reverse! if face.normal.dot(normal) < 0
        face.pushpull(@thickness)
        tr = Geom::Transformation.translation(origin - ORIGIN)
        instance = model.active_entities.add_instance(definition, tr)
        instance.name = @label
        instance.set_attribute('TT_PANEL_READY','type',@key)
        instance.set_attribute('TT_PANEL_READY','width_mm',@width.to_mm)
        instance.set_attribute('TT_PANEL_READY','height_mm',@height.to_mm)
        instance.set_attribute('TT_PANEL_READY','thickness_mm',@thickness.to_mm)
        model.selection.clear
        model.selection.add(instance)
        model.commit_operation
        Sketchup.status_text = "#{@label} đã tạo thành Component Instance riêng. Click tiếp để đặt; ESC thoát."
      rescue StandardError => e
        model.abort_operation
        UI.messagebox("TT #{@label}: #{e.message}")
      end
    end
  end
end
