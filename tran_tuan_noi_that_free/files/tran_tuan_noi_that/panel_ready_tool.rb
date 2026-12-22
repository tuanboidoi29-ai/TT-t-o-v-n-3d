# encoding: UTF-8
require 'sketchup.rb'
require 'json'

module TranTuanNoiThat
  module PanelReady
    extend self

    def show
      @dialog.close if @dialog && @dialog.visible?
      @dialog = UI::HtmlDialog.new(dialog_title: 'TẤM HỒI DỰNG SẴN', preferences_key: 'TT.PanelReady', width: 430, height: 520, resizable: false, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.add_action_callback('place_panel') do |_ctx, json|
        begin
          data = JSON.parse(json)
          width = Float(data['width'])
          height = Float(data['height'])
          thickness = Float(data['thickness'])
          kind = data['kind'].to_s == 'horizontal' ? :horizontal : :vertical
          raise 'Kích thước phải lớn hơn 0 mm.' unless [width, height, thickness].all? { |v| v > 0 && v < 10000 }
          TranTuanNoiThat.save_setting('panel_ready_width', width)
          TranTuanNoiThat.save_setting('panel_ready_height', height)
          TranTuanNoiThat.save_setting('panel_ready_thickness', thickness)
          TranTuanNoiThat.save_setting('panel_ready_kind', kind.to_s)
          @dialog.close
          Sketchup.active_model.select_tool(PlacementTool.new(width.mm, height.mm, thickness.mm, kind))
        rescue StandardError => e
          @dialog.execute_script("showError(#{JSON.generate(e.message)})")
        end
      end
      @dialog.set_html(html)
      @dialog.show
    end

    def html
      w = TranTuanNoiThat.setting('panel_ready_width', 600).to_f
      h = TranTuanNoiThat.setting('panel_ready_height', 720).to_f
      t = TranTuanNoiThat.setting('panel_ready_thickness', 17.5).to_f
      kind = TranTuanNoiThat.setting('panel_ready_kind', 'vertical').to_s
      <<~HTML
      <!doctype html><html><head><meta charset="utf-8"><style>
      *{box-sizing:border-box}body{font:14px Arial;background:#071d35;color:#fff;padding:20px;margin:0}
      h2{margin:0 0 8px;color:#fff}.muted{color:#b9d8f5;margin-bottom:16px}
      .choices{display:grid;grid-template-columns:1fr 1fr;gap:10px}.choice{padding:14px;border:1px solid #397caf;border-radius:8px;background:#0b3158}
      label{display:block;margin:14px 0 6px;font-weight:bold}input{width:100%;padding:10px;border:1px solid #3f7fb5;border-radius:6px;background:#06182d;color:white;font-size:15px}
      button{margin-top:18px;width:100%;padding:13px;background:#1677e8;color:white;border:0;border-radius:7px;font-weight:bold;font-size:15px}
      #err{color:#ffd9eb;margin-top:10px}
      </style></head><body><h2>TẤM HỒI DỰNG SẴN</h2><div class="muted">Chọn loại tấm, nhập kích thước rồi click vị trí đặt trong mô hình.</div>
      <div class="choices">
      <label class="choice"><input type="radio" name="kind" value="vertical" #{kind == 'vertical' ? 'checked' : ''}> HỒI ĐỨNG</label>
      <label class="choice"><input type="radio" name="kind" value="horizontal" #{kind == 'horizontal' ? 'checked' : ''}> HỒI NẰM</label>
      </div>
      <label>Dài / Rộng (mm)</label><input id="width" type="number" min="1" value="#{w}">
      <label>Cao / Sâu (mm)</label><input id="height" type="number" min="1" value="#{h}">
      <label>Độ dày (mm)</label><input id="thickness" type="number" min="1" value="#{t}">
      <button onclick="sketchup.place_panel(JSON.stringify({kind:document.querySelector('input[name=kind]:checked').value,width:width.value,height:height.value,thickness:thickness.value}))">CHỌN VỊ TRÍ VÀ ĐẶT TẤM</button><div id="err"></div>
      <script>function showError(s){document.getElementById('err').textContent=s}</script></body></html>
      HTML
    end

    class PlacementTool
      def initialize(width, height, thickness, kind)
        @width, @height, @thickness, @kind = width, height, thickness, kind
        @ip = Sketchup::InputPoint.new
      end

      def activate
        Sketchup.status_text = 'TẤM HỒI DỰNG SẴN: Di chuột chọn vị trí · Click đặt tấm · ESC thoát.'
      end

      def onMouseMove(_flags, x, y, view)
        @ip.pick(view, x, y)
        view.tooltip = @ip.tooltip if @ip.valid?
        view.invalidate
      end

      def draw(view)
        @ip.draw(view) if @ip.display?
        return unless @ip.valid?
        view.drawing_color = Sketchup::Color.new(70, 160, 255, 100)
        view.line_width = 2
        view.draw(GL_LINES, preview_points)
      rescue StandardError
        nil
      end

      def onLButtonDown(_flags, x, y, view)
        @ip.pick(view, x, y)
        return UI.beep unless @ip.valid?
        create_panel(@ip.position)
        view.invalidate
      end

      def onCancel(_reason, view)
        Sketchup.active_model.select_tool(nil)
        view.invalidate
      end

      private

      def preview_points
        p = @ip.position
        if @kind == :vertical
          a=[p, p.offset(X_AXIS,@width), p.offset(X_AXIS,@width).offset(Z_AXIS,@height), p.offset(Z_AXIS,@height)]
        else
          a=[p, p.offset(X_AXIS,@width), p.offset(X_AXIS,@width).offset(Y_AXIS,@height), p.offset(Y_AXIS,@height)]
        end
        [[0,1],[1,2],[2,3],[3,0]].flat_map{|i,j|[a[i],a[j]]}
      end

      def create_panel(origin)
        model = Sketchup.active_model
        model.start_operation('Tạo tấm hồi dựng sẵn', true)
        group = model.active_entities.add_group
        entities = group.entities
        if @kind == :vertical
          pts=[origin,origin.offset(X_AXIS,@width),origin.offset(X_AXIS,@width).offset(Z_AXIS,@height),origin.offset(Z_AXIS,@height)]
          normal=Y_AXIS
          name='TAM_HOI_DUNG'
        else
          pts=[origin,origin.offset(X_AXIS,@width),origin.offset(X_AXIS,@width).offset(Y_AXIS,@height),origin.offset(Y_AXIS,@height)]
          normal=Z_AXIS
          name='TAM_HOI_NAM'
        end
        face=entities.add_face(pts)
        raise 'Không tạo được mặt tấm tại vị trí này.' unless face
        face.reverse! if face.normal.dot(normal)<0
        face.pushpull(@thickness)
        group.name=name
        group.set_attribute('TT_PANEL_READY','kind',@kind.to_s)
        group.set_attribute('TT_PANEL_READY','width_mm',@width.to_mm)
        group.set_attribute('TT_PANEL_READY','height_mm',@height.to_mm)
        group.set_attribute('TT_PANEL_READY','thickness_mm',@thickness.to_mm)
        model.selection.clear
        model.selection.add(group)
        model.commit_operation
        Sketchup.status_text='Đã tạo tấm. Click tiếp để đặt tấm khác · ESC kết thúc.'
      rescue StandardError => e
        model.abort_operation
        UI.messagebox("TẤM HỒI DỰNG SẴN: #{e.message}")
      end
    end
  end
end
