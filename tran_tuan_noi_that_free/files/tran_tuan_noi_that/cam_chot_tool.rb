# encoding: UTF-8
require 'sketchup.rb'
require 'json'
module TranTuanNoiThat
  module CamChot
    extend self
    DICT = 'TT_CAM_CHOT'.freeze
    def mm(v); v.to_f.mm; end
    def selected
      Sketchup.active_model.selection.to_a.reverse.find { |e| (e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)) && e.valid? }
    end
    def data_for(inst, s)
      b=inst.definition.bounds
      dims=[b.width,b.height,b.depth]
      axes=[0,1,2].sort_by { |i| -dims[i] }
      li,wi,ti=axes
      mins=[b.min.x,b.min.y,b.min.z]; maxs=[b.max.x,b.max.y,b.max.z]
      edge=mm(s['edge']); count=[[s['count'].to_i,1].max,30].min
      usable=maxs[li]-mins[li]-edge*2
      raise 'Khoảng cách mép hai đầu vượt quá chiều dài ván.' if usable < 0
      ps=count==1 ? [(mins[li]+maxs[li])/2.0] : (0...count).map { |i| mins[li]+edge+usable*i.to_f/(count-1) }
      tr=inst.transformation
      make=lambda do |along,across,thick|
        v=mins.dup; v[li]=along; v[wi]=across; v[ti]=thick
        Geom::Point3d.new(*v).transform(tr)
      end
      midw=(mins[wi]+maxs[wi])/2.0
      midt=(mins[ti]+maxs[ti])/2.0
      {cams:ps.map { |p| make.call(p,midw,maxs[ti]) },
       pins:ps.map { |p| make.call(p,maxs[wi],midt) },
       cam_r:mm(s['cam_diameter'])/2.0, pin_r:mm(s['pin_diameter'])/2.0,
       length:dims[li], width:dims[wi], thickness:dims[ti]}
    end
    def preview_data; @preview_data; end
    class Preview
      def initialize(owner); @owner=owner; end
      def draw(view)
        d=@owner.preview_data; return unless d
        [[d[:cams],d[:cam_r],[220,55,55]],[d[:pins],d[:pin_r],[35,115,220]]].each do |pts,r,c|
          view.drawing_color=c; view.line_width=2
          pts.each do |p|
            ring=(0...32).map { |i| a=2*Math::PI*i/32.0; p.offset(Geom::Vector3d.new(Math.cos(a)*r,Math.sin(a)*r,0)) }
            view.draw(GL_LINE_LOOP,ring); view.draw_points([p],8,3,c)
          end
        end
      rescue StandardError => e
        puts "[TT CamChot preview] #{e.class}: #{e.message}"
      end
    end
    def show
      @instance=selected
      unless @instance
        UI.messagebox('Hãy chọn Group/Component là tấm ván trước khi mở CAM CHỐT.')
        return false
      end
      @settings ||= {'count'=>2,'edge'=>50,'cam_diameter'=>15,'cam_depth'=>12,'pin_diameter'=>8,'pin_length'=>30}
      @dialog.close if @dialog && @dialog.visible?
      @dialog=UI::HtmlDialog.new(dialog_title:'CAM CHỐT MINIFIX Ø15',preferences_key:'TT_CamChot_Minifix',width:390,height:560,resizable:true,style:UI::HtmlDialog::STYLE_DIALOG)
      @dialog.set_html(html)
      @dialog.add_action_callback('preview') do |_c,json|
        begin
          @settings=JSON.parse(json); @instance=selected || @instance
          raise 'Không có Group/Component hợp lệ.' unless @instance && @instance.valid?
          @preview_data=data_for(@instance,@settings)
          Sketchup.active_model.select_tool(Preview.new(self))
          Sketchup.active_model.active_view.invalidate
          d=@preview_data
          @dialog.execute_script("setStatus('Preview: #{format('%.0f',d[:length].to_mm)} × #{format('%.0f',d[:width].to_mm)} × #{format('%.1f',d[:thickness].to_mm)} mm. Đỏ: cam; xanh: chốt.')")
        rescue StandardError => e
          @preview_data=nil
          @dialog.execute_script("setStatus(#{e.message.to_s.to_json})")
        end
      end
      @dialog.add_action_callback('create_layout') do |_c,json|
        begin
          @settings=JSON.parse(json); @instance=selected || @instance
          d=data_for(@instance,@settings); create_guides(@instance,d,@settings)
          @preview_data=nil; Sketchup.active_model.select_tool(nil)
          @dialog.execute_script("setStatus('Đã tạo dưỡng đánh dấu. Chưa khoan/cắt vật liệu.')")
        rescue StandardError => e
          @dialog.execute_script("setStatus(#{e.message.to_s.to_json})")
        end
      end
      @dialog.set_on_closed { @preview_data=nil; Sketchup.active_model.select_tool(nil) if Sketchup.active_model.tools.active_tool.is_a?(Preview) }
      @dialog.show
      true
    rescue StandardError => e
      UI.messagebox("CAM CHỐT: #{e.class}: #{e.message}"); false
    end
    def create_guides(inst,d,s)
      model=Sketchup.active_model; model.start_operation('Tạo dưỡng CAM CHỐT Minifix',true)
      g=model.active_entities.add_group; g.name='CAM_CHOT_MINIFIX_LAYOUT'
      [[d[:cams],d[:cam_r],'CAM_MINIFIX_15'],[d[:pins],d[:pin_r],'CHOT_VIT']].each do |pts,r,kind|
        pts.each do |p|
          edges=g.entities.add_circle(p,Geom::Vector3d.new(0,0,1),r,32)
          edges.each { |e| e.set_attribute(DICT,'type',kind) }
          cp=g.entities.add_cpoint(p); cp.set_attribute(DICT,'type',kind)
        end
      end
      g.set_attribute(DICT,'settings',s.to_json); g.set_attribute(DICT,'source_pid',inst.persistent_id)
      model.commit_operation; g
    rescue StandardError
      model.abort_operation; raise
    end
    def html
      <<~HTML
      <!doctype html><html><head><meta charset="utf-8"><style>
      body{font:14px Arial;padding:16px;color:#222}h2{color:#963b38;margin:0 0 8px}.row{display:flex;justify-content:space-between;align-items:center;margin:12px 0;gap:8px}input{width:105px;padding:7px;border:1px solid #bbb;border-radius:5px}button{width:100%;padding:11px;margin-top:9px;border:0;border-radius:6px;background:#963b38;color:white}.hint{font-size:12px;color:#666;line-height:1.5}#status{padding:10px;margin-top:12px;background:#fff2dc;min-height:32px}
      </style></head><body><h2>CAM CHỐT MINIFIX</h2><div class="hint">Chọn Group/Component tấm ván. Cam trên mặt rộng; chốt vít trên cạnh vuông góc.</div>
      <div class="row"><label>Số lượng bộ cam/chốt</label><input id="count" type="number" min="1" max="30" value="2"></div>
      <div class="row"><label>Cách mép hai đầu (mm)</label><input id="edge" type="number" min="0" value="50"></div>
      <div class="row"><label>Đường kính cam (mm)</label><input id="cam_diameter" type="number" value="15" readonly></div>
      <div class="row"><label>Chiều sâu cam (mm)</label><input id="cam_depth" type="number" value="12"></div>
      <div class="row"><label>Đường kính chốt vít (mm)</label><input id="pin_diameter" type="number" value="8"></div>
      <div class="row"><label>Chiều dài chốt vít (mm)</label><input id="pin_length" type="number" value="30"></div>
      <div class="hint">🔴 Cam tròn Minifix Ø15 &nbsp; 🔵 Chốt vít liên kết. Các vị trí được chia đều theo chiều dài.</div>
      <button onclick="preview()">XEM TRƯỚC TRÊN MÔ HÌNH</button><button onclick="createLayout()">TẠO DƯỠNG ĐÁNH DẤU</button><div id="status">Chưa xem trước.</div>
      <script>function vals(){let o={};['count','edge','cam_diameter','cam_depth','pin_diameter','pin_length'].forEach(k=>o[k]=document.getElementById(k).value);return JSON.stringify(o)}function preview(){sketchup.preview(vals())}function createLayout(){sketchup.create_layout(vals())}function setStatus(s){document.getElementById('status').textContent=s}</script>
      </body></html>
      HTML
    end
  end
end
