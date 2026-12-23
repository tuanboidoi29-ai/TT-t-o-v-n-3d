# encoding: UTF-8
require 'sketchup.rb'
require 'json'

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
      'tam_ngang_duoi' => ['TẤM NGANG DƯỚI', :horizontal],
      'xa_ngang' => ['THANH XÀ NGANG', :horizontal],
      'phao_chu_l' => ['THANH PHÀO CHỮ L', :l_profile],
      'phao_l_trai' => ['PHÀO L VUÔNG GÓC TRÁI', :l_profile],
      'phao_l_phai' => ['PHÀO L VUÔNG GÓC PHẢI', :l_profile],
      'phao_l_hai_ben' => ['PHÀO L VUÔNG GÓC TRÁI VÀ PHẢI', :l_profile]
    }.freeze

    def show
      @dialog.close if @dialog && @dialog.visible?
      @dialog = UI::HtmlDialog.new(dialog_title: 'THƯ VIỆN TẤM DỰNG SẴN',
        preferences_key: 'TT.PanelReady', width: 500, height: 440,
        resizable: true, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.add_action_callback('save_params') do |_ctx, payload|
        begin
          data = JSON.parse(payload.to_s)
          key = data['key'].to_s
          raise 'Đối tượng không hợp lệ.' unless TYPES.key?(key)
          %w[width height thickness].each do |field|
            value = data[field].to_f
            raise 'Thông số phải lớn hơn 0.' unless value > 0
            TranTuanNoiThat.save_setting("panel_ready_#{key}_#{field}", value)
          end
          @dialog.execute_script("saved('#{key}')")
        rescue StandardError => e
          UI.messagebox("Thông số: #{e.message}")
        end
      end
      @dialog.add_action_callback('choose') do |_ctx, key|
        begin
          label, kind = TYPES.fetch(key.to_s)
          is_xa = key.to_s == 'xa_ngang'
          is_l = key.to_s.start_with?('phao_')
          width = TranTuanNoiThat.setting("panel_ready_#{key}_width", is_xa ? 600 : (is_l ? 600 : 600)).to_f.mm
          height = TranTuanNoiThat.setting("panel_ready_#{key}_height", is_xa ? 100 : (is_l ? 50 : 720)).to_f.mm
          thickness = TranTuanNoiThat.setting("panel_ready_#{key}_thickness", is_l ? 17.5 : 17.5).to_f.mm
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
        kind = pair[1]
        klass = key == 'xa_ngang' ? 'slab xa' : (key.start_with?('phao_') ? 'slab lprofile' : (kind == :horizontal ? 'slab horizontal' : (kind == :back ? 'slab back' : 'slab vertical')))
        default_w = key == 'xa_ngang' ? 600 : (key.start_with?('phao_') ? 600 : 600)
        default_h = key == 'xa_ngang' ? 100 : (key.start_with?('phao_') ? 50 : 720)
        default_t = 17.5
        %(<section class="card"><button class="pick" data-key="#{key}" onclick="chooseCard(this)"><span class="preview" title="Giữ chuột và kéo để xoay mẫu 3D"><i class="#{klass}"><em></em><b class="edge"></b></i></span><b>#{pair[0]}</b><small>Click mẫu để đặt</small></button><div class="params"><label>Dài / Rộng <input id="#{key}_width" type="number" value="#{default_w}" min="1"></label><label>Cao <input id="#{key}_height" type="number" value="#{default_h}" min="1"></label><label>Dày <input id="#{key}_thickness" type="number" value="#{default_t}" min="1" step="0.5"></label><button class="save" onclick="saveParams('#{key}')">Lưu thông số</button></div></section>)
      }.join
      <<~HTML
      <!doctype html><html><head><meta charset="utf-8"><style>
      *{box-sizing:border-box}body{font:14px Arial;background:#edf3f8;color:#17324a;padding:14px;margin:0}
      h2{margin:0 0 7px;font-size:19px;color:#17324a}.hint{color:#536d82;margin-bottom:13px;line-height:1.4}
      .grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}
      .card{border:1px solid #c5d3df;border-radius:11px;background:#fff;color:#17324a;padding:8px;box-shadow:0 2px 5px #193b5518;min-width:0}
      button.pick{width:100%;height:150px;border:0;background:transparent;color:#17324a;cursor:pointer;font-size:14px;padding:0}
      button.pick:hover b{color:#1479b8}
      .preview{height:105px;display:flex;align-items:center;justify-content:center;overflow:hidden;background:linear-gradient(145deg,#f5f8fb,#dce7f0);border-radius:7px;margin-bottom:7px;perspective:650px;cursor:grab;touch-action:none}
      .preview:active{cursor:grabbing}
      .slab{position:relative;display:block;width:128px;height:65px;background:linear-gradient(145deg,#f0d9b5,#c99d69);border:1px solid #98734d;transform:rotateX(58deg) rotateZ(-28deg);box-shadow:9px 12px 0 #92704f;transform-style:preserve-3d;transition:transform .08s linear}
      .slab:before{content:"";position:absolute;left:0;right:0;bottom:-11px;height:11px;background:#a97f55;transform:skewX(40deg);transform-origin:top}
      .slab:after{content:"";position:absolute;top:0;right:-11px;width:11px;height:100%;background:#b88b5d;transform:skewY(40deg);transform-origin:left}
      .slab em{position:absolute;inset:8px;border:1px solid #f4e4cb;opacity:.7;pointer-events:none}
      .slab .edge{position:absolute;left:0;right:0;bottom:-11px;height:11px;background:#a97f55;display:block}
      .slab.vertical{height:76px;width:105px;transform:rotateX(58deg) rotateZ(-28deg) rotateY(-8deg)}
      .slab.back{height:84px;width:112px;background:linear-gradient(145deg,#d9e5ec,#aebfcb);border-color:#8499a8;box-shadow:8px 10px 0 #8195a4}
      .slab.back:before{background:#8195a4}.slab.back:after{background:#9aafbd}
      .slab.horizontal{height:58px;width:140px}
      .slab.xa{height:30px;width:148px;background:linear-gradient(145deg,#e8c99c,#bd8d59);box-shadow:8px 8px 0 #92704f}
      .slab.lprofile{height:58px;width:120px;background:linear-gradient(145deg,#e8c99c,#bd8d59);clip-path:polygon(0 0,100% 0,100% 28%,28% 28%,28% 100%,0 100%);box-shadow:7px 8px 0 #92704f}
      .slab.xa:before{bottom:-8px;height:8px;background:#a97f55}.slab.xa:after{right:-8px;width:8px;background:#b88b5d}
      b{display:block;font-size:13px}small{display:block;margin-top:4px;color:#637d91;font-size:11px}
      .params{border-top:1px solid #e1e8ee;padding-top:7px;display:grid;grid-template-columns:repeat(3,1fr);gap:5px}
      .params label{font-size:10px;color:#61778a}.params input{width:100%;margin-top:3px;padding:5px 2px;border:1px solid #c8d4de;border-radius:5px}
      .save{grid-column:1/-1;border:0;border-radius:5px;padding:6px;background:#e1edf6;color:#174b70;cursor:pointer;font-weight:bold}
      </style></head><body><h2>THƯ VIỆN TẤM DỰNG SẴN</h2>
      <div class="hint">Giữ chuột trái trên mẫu để xoay xem khối ván 3D. Click mẫu để kích hoạt công cụ đặt trực tiếp trong SketchUp. Tấm hậu cho phép nhập độ dày tại VCB.</div>
      <div class="grid">#{cards}</div>
      <script>
      let moved=false,active=null,startX=0,startY=0,rx=58,rz=-28;
      document.querySelectorAll('.preview').forEach(function(box){
        box.addEventListener('pointerdown',function(e){
          e.preventDefault();active=box;startX=e.clientX;startY=e.clientY;moved=false;
          const slab=box.querySelector('.slab');const st=slab.style.transform;
          const mx=st.match(/rotateX\((-?[0-9.]+)deg\).*rotateZ\((-?[0-9.]+)deg\)/);
          rx=mx?parseFloat(mx[1]):58;rz=mx?parseFloat(mx[2]):-28;box.setPointerCapture(e.pointerId);
        });
        box.addEventListener('pointermove',function(e){
          if(active!==box)return;
          const dx=e.clientX-startX,dy=e.clientY-startY;
          if(Math.abs(dx)+Math.abs(dy)>3)moved=true;
          box.querySelector('.slab').style.transform='rotateX('+(rx-dy*.8)+'deg) rotateZ('+(rz+dx*.8)+'deg)';
        });
        box.addEventListener('pointerup',function(){active=null;});
        box.addEventListener('pointercancel',function(){active=null;});
      });
      function chooseCard(card){if(moved){moved=false;return;}sketchup.choose(card.dataset.key);}
      function saveParams(key){
        const value=id=>document.getElementById(key+'_'+id).value;
        sketchup.save_params(JSON.stringify({key:key,width:value('width'),height:value('height'),thickness:value('thickness')}));
      }
      function saved(key){const b=document.querySelector('[data-key="'+key+'"]');if(b){b.closest('.card').querySelector('.save').textContent='ĐÃ LƯU ✓';}}
      </script></body></html>
      HTML
    end

    # Custom scale tool: exactly four grips, each at the midpoint of a
    # thickness edge. Scaling is limited to the two board-plane axes.
    class PanelScaleTool
      GRIP_PX = 9
      def initialize(instance, kind)
        @instance, @kind = instance, kind
        @base_transform = instance.transformation
        @bounds = instance.definition.bounds
        @axis_a = X_AXIS
        @axis_b = (kind == :horizontal ? Y_AXIS : Z_AXIS)
        @axis_t = (kind == :horizontal ? Z_AXIS : Y_AXIS)
        @drag_index = nil
      end

      def activate
        Sketchup.status_text = 'TT SCALE 4 ĐIỂM: kéo 1 trong 4 tay nắm ở giữa cạnh độ dày; ESC kết thúc.'
      end

      def grips
        a0, a1 = @bounds.min.x, @bounds.max.x
        b0 = @axis_b == Y_AXIS ? @bounds.min.y : @bounds.min.z
        b1 = @axis_b == Y_AXIS ? @bounds.max.y : @bounds.max.z
        t0 = @axis_t == Y_AXIS ? @bounds.min.y : @bounds.min.z
        t1 = @axis_t == Y_AXIS ? @bounds.max.y : @bounds.max.z
        tm = (t0 + t1) / 2.0
        [[a0,b0,tm],[a1,b0,tm],[a1,b1,tm],[a0,b1,tm]].map { |a,b,t|
          Geom::Point3d.new(a, @axis_b == Y_AXIS ? b : t, @axis_b == Z_AXIS ? b : t)
        }
      end

      def draw(view)
        return unless @instance.valid?
        points = grips.map { |p| view.screen_coords(@instance.transformation * p) }
        points.each do |p|
          x, y = p.x, p.y
          q = [Geom::Point3d.new(x-GRIP_PX,y-GRIP_PX,0),Geom::Point3d.new(x+GRIP_PX,y-GRIP_PX,0),
               Geom::Point3d.new(x+GRIP_PX,y+GRIP_PX,0),Geom::Point3d.new(x-GRIP_PX,y+GRIP_PX,0)]
          view.drawing_color = Sketchup::Color.new(20, 190, 90)
          view.draw2d(GL_QUADS, q)
          view.drawing_color = Sketchup::Color.new(0, 70, 35)
          view.draw2d(GL_LINE_LOOP, q)
        end
      rescue StandardError
        nil
      end

      def onLButtonDown(_flags, x, y, view)
        return unless @instance.valid?
        points = grips.map { |p| view.screen_coords(@instance.transformation * p) }
        hit = points.each_with_index.min_by { |p,i| (p.x-x)**2 + (p.y-y)**2 }
        return UI.beep unless hit && (hit[0].x-x)**2 + (hit[0].y-y)**2 <= (GRIP_PX*2)**2
        @drag_index = hit[1]
        @start_transform = @instance.transformation
        @start_grip = grips[@drag_index]
        @anchor = grips[(@drag_index + 2) % 4]
        @start_a = @drag_index == 0 || @drag_index == 3 ? @bounds.max.x : @bounds.min.x
        @start_b = @drag_index == 0 || @drag_index == 1 ? (@axis_b == Y_AXIS ? @bounds.max.y : @bounds.max.z) : (@axis_b == Y_AXIS ? @bounds.min.y : @bounds.min.z)
        @start_distance_a = (@start_grip.x - @anchor.x).abs
        @start_distance_b = (@start_grip.y - @anchor.y).abs
        @plane_origin = @start_transform * Geom::Point3d.new(0,0,0)
        @plane_normal = @start_transform * @axis_t
        @drag_plane = [@start_transform * @start_grip, @plane_normal]
        @dragging = true
        view.invalidate
      end

      def onMouseMove(_flags, x, y, view)
        return unless @dragging && @instance.valid?
        ray = view.pickray(x,y)
        hit = Geom.intersect_line_plane(ray, @drag_plane)
        return unless hit
        inv = @start_transform.inverse
        local = hit.transform(inv)
        anchor = @anchor
        grip_b = (@axis_b == Y_AXIS ? @start_grip.y : @start_grip.z)
        anchor_b = (@axis_b == Y_AXIS ? anchor.y : anchor.z)
        local_b = (@axis_b == Y_AXIS ? local.y : local.z)
        da = (@start_grip.x - anchor.x).abs
        db = (grip_b - anchor_b).abs
        return if da < 1e-6 || db < 1e-6
        fa = ((local.x - anchor.x).abs / da).clamp(0.01,100.0)
        fb = ((local_b - anchor_b).abs / db).clamp(0.01,100.0)
        # The selected grip controls both in-plane dimensions; thickness scale is 1.
        sc = if @axis_b == Y_AXIS
          Geom::Transformation.scaling(anchor, fa, fb, 1.0)
        else
          Geom::Transformation.scaling(anchor, fa, 1.0, fb)
        end
        @instance.transformation = @start_transform * sc
        view.invalidate
      rescue StandardError
        nil
      end

      def onLButtonUp(_flags, _x, _y, view)
        @dragging = false
        view.invalidate
      end

      def onCancel(_reason, view)
        Sketchup.active_model.select_tool(nil)
        view.invalidate
      end
    end

    class PlacementTool
      def initialize(key, label, kind, width, height, thickness)
        @key, @label, @kind = key, label, kind
        @width, @height, @thickness = width, height, thickness
        @rotation = 0
        @placement_plane = (kind == :horizontal ? :horizontal : :vertical)
        @axis_u = X_AXIS.clone
        @axis_v = (kind == :horizontal ? Y_AXIS.clone : Z_AXIS.clone)
        @ip = Sketchup::InputPoint.new
      end

      def activate
        Sketchup.status_text = "TT #{@label}: rê chuột xem trước · click đặt · #{@kind == :back ? 'nhập độ dày tại Measurements/VCB rồi Enter' : 'nhập kích thước tại Measurements nếu cần'} · ESC thoát."
      end

      def onMouseMove(_flags, x, y, view)
        update_camera_axes(view)
        @ip.pick(view, x, y)
        view.tooltip = @ip.tooltip if @ip.valid?
        view.invalidate
      end

      # Preview is a true 3D prism using the exact placement dimensions.
      # It stays full-size regardless of camera angle or whether the panel is upright.
      def draw(view)
        @ip.draw(view) if @ip.display?
        return unless @ip.valid?
        update_camera_axes(view)
        if @key.start_with?('phao_')
          faces = l_profile_preview_faces(@ip.position)
          caps = l_profile_preview_caps(@ip.position)
        else
          base = outline(@ip.position)
          base = rotate_preview(base)
          normal = preview_normal
          offset = normal.clone
          offset.length = @thickness
          top = base.map { |pt| pt.offset(offset) }
          faces = [
            [base[0],base[1],base[2],base[3]],
            [top[0],top[1],top[2],top[3]],
            [base[0],base[1],top[1],top[0]],
            [base[1],base[2],top[2],top[1]],
            [base[2],base[3],top[3],top[2]],
            [base[3],base[0],top[0],top[3]]
          ]
        end
        # GL_QUADS draws each planar side as a closed four-vertex surface.
        # Avoid GL_POLYGON here: some SketchUp/OpenGL camera projections can
        # triangulate these preview faces inconsistently when viewed edge-on.
        view.drawing_color = Sketchup::Color.new(205, 190, 165)
        view.draw(GL_QUADS, faces.flatten)
        view.draw(GL_TRIANGLES, caps.flatten) if caps && !caps.empty?
        view.drawing_color = Sketchup::Color.new(55, 155, 235)
        view.line_width = 2
        if @key.start_with?('phao_')
          edges = (faces + caps).flat_map { |face| face.each_with_index.map { |pt, i| [pt, face[(i + 1) % face.length]] } }
        else
          edges = [[base[0],base[1]],[base[1],base[2]],[base[2],base[3]],[base[3],base[0]],
                   [top[0],top[1]],[top[1],top[2]],[top[2],top[3]],[top[3],top[0]],
                   [base[0],top[0]],[base[1],top[1]],[base[2],top[2]],[base[3],top[3]]]
        end
        edges.each { |edge| view.draw(GL_LINES, edge) }
      rescue StandardError
        nil
      end

      def onLButtonDown(_flags, x, y, view)
        update_camera_axes(view)
        @ip.pick(view, x, y)
        return UI.beep unless @ip.valid?
        @origin = @ip.position
        create_instance(@origin)
        view.invalidate
      end

      # TAB enters custom four-grip scale; Shift/arrows rotate preview by 90 degrees.
      def onKeyDown(key, _repeat, _flags, view)
        code = key.to_i
        if code == 9 # TAB
          selected = Sketchup.active_model.selection.grep(Sketchup::ComponentInstance).last
          unless selected && selected.valid?
            Sketchup.status_text = 'TT: Chọn Component tấm rồi nhấn TAB để SCALE.'
            UI.beep
            return
          end
          Sketchup.active_model.select_tool(PanelScaleTool.new(selected, @kind))
        elsif [16,160,161].include?(code) # Shift
          @rotation = (@rotation + 90) % 360
        elsif code == 38 || code == 40 # Up / Down: dựng đứng
          @placement_plane = :vertical
          @rotation = 0
        elsif code == 37 || code == 39 # Left / Right: lật nằm ngang
          @placement_plane = :horizontal
          @rotation = 0
        else
          return
        end
        Sketchup.status_text = "#{@label}: xoay #{@rotation}°. Shift/↑/→ xoay phải 90°, ←/↓ xoay trái 90°."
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

      # Preview must use the exact same world-space orientation as the
      # component that will be created. Camera orbit changes only projection,
      # never the board's actual placement direction.
      def update_camera_axes(_view = nil)
        @axis_u = X_AXIS.clone
        @axis_v = (@placement_plane == :horizontal ? Y_AXIS.clone : Z_AXIS.clone)
      end

      def outline(origin, axis_u = @axis_u, axis_v = @axis_v)
        # InputPoint is the lower corner of the board (snap/placement point).
        # Width and height extend from that corner along the selected axes.
        p0 = origin
        p1 = origin.offset(axis_u, @width)
        p2 = p1.offset(axis_v, @height)
        p3 = origin.offset(axis_v, @height)
        [p0, p1, p2, p3]
      end

      def rotate_preview(points, axis_u = @axis_u, axis_v = @axis_v)
        # Keep the picked lower corner fixed while rotating the board.
        # Axes are world X/Z (upright) or X/Y (flat), independent of camera.
        a = @rotation.degrees
        c, sn = Math.cos(a), Math.sin(a)
        pivot = points[0]
        points.map do |pt|
          d = pt - pivot
          u = d.dot(axis_u)
          v = d.dot(axis_v)
          nu = u * c - v * sn
          nv = u * sn + v * c
          pivot.offset(axis_u, nu).offset(axis_v, nv)
        end
      end
      def preview_normal
        @axis_u.cross(@axis_v)
      end

      # One source of truth for the preview and the real L moulding.
      # Coordinates: X = horizontal reach, Z = vertical reach, Y = moulding depth.
      # Technical L-corner construction. All dimensions are millimetres converted
      # by SketchUp Numeric#mm. Each leg is a separate solid Group.
      # Local plan: X/Y, with moulding depth along Z after the common rotation.
      def l_profile_rail_specs
        reach = @width
        band = @height
        raise ArgumentError, 'Chiều dài phào phải lớn hơn bề rộng cạnh phào.' unless reach > band
        vertical = [:vertical, 0.0, 0.0, band, reach]
        case @key
        when 'phao_l_phai'
          [vertical, [:horizontal, band, reach - band, reach - band, band]]
        when 'phao_l_hai_ben'
          [vertical,
           [:horizontal, band, 0.0, reach - band, band],
           [:horizontal, band, reach - band, reach - band, band]]
        else
          [vertical, [:horizontal, band, 0.0, reach - band, band]]
        end
      end

      def l_box_faces(origin, x0, z0, xlen, zlen, depth)
        p = [
          origin.offset(X_AXIS, x0).offset(Y_AXIS, 0).offset(Z_AXIS, z0),
          origin.offset(X_AXIS, x0 + xlen).offset(Y_AXIS, 0).offset(Z_AXIS, z0),
          origin.offset(X_AXIS, x0 + xlen).offset(Y_AXIS, 0).offset(Z_AXIS, z0 + zlen),
          origin.offset(X_AXIS, x0).offset(Y_AXIS, 0).offset(Z_AXIS, z0 + zlen)
        ]
        q = p.map { |pt| pt.offset(Y_AXIS, depth) }
        [
          [p[0],p[1],p[2],p[3]], [q[3],q[2],q[1],q[0]],
          [p[0],p[1],q[1],q[0]], [p[1],p[2],q[2],q[1]],
          [p[2],p[3],q[3],q[2]], [p[3],p[0],q[0],q[3]]
        ]
      end

      def l_profile_preview_faces(origin)
        t = @thickness
        bead_w = [t * 0.22, 3.mm].max
        bead_h = [t * 0.18, 2.mm].max
        faces = []
        l_profile_rail_specs.each do |direction, x0, z0, xlen, zlen|
          faces.concat(l_box_faces(origin, x0, z0, xlen, zlen, t))
          # Narrow raised bead on the visible face of each independent rail.
          if direction == :vertical
            faces.concat(l_box_faces(origin.offset(Y_AXIS, -bead_h),
              x0 + xlen * 0.38, z0, [bead_w, xlen * 0.24].min, zlen, bead_h))
          else
            faces.concat(l_box_faces(origin.offset(Y_AXIS, -bead_h),
              x0, z0 + zlen * 0.38, xlen, [bead_w, zlen * 0.24].min, bead_h))
          end
        end
        horizontal = Geom::Transformation.rotation(ORIGIN, X_AXIS, 90.degrees)
        faces.map { |face| face.map { |pt| pt.transform(horizontal) } }
      end

      def l_profile_preview_caps(_origin)
        []
      end

      def create_instance(origin)
        return unless origin
        model = Sketchup.active_model
        model.start_operation("Tạo #{@label}", true)
        # Build the definition in the same world-space coordinates as the
        # preview, then insert it with identity transform. This prevents a
        # second origin/basis conversion from shifting the placed component.
        # Preview follows the camera, but the real board must use world axes:
        # upright = X/Z plane; flat = X/Y plane. Never bake camera tilt into geometry.
        place_u = X_AXIS.clone
        place_v = (@placement_plane == :horizontal ? Y_AXIS.clone : Z_AXIS.clone)
        definition = model.definitions.add("#{@key.upcase}_#{Time.now.to_i}_#{rand(10000)}")
        if @key.start_with?('phao_')
          t = @thickness
          bead_w = [t * 0.22, 3.mm].max
          bead_h = [t * 0.18, 2.mm].max
          l_profile_rail_specs.each_with_index do |(direction, x0, z0, xlen, zlen), idx|
            group = definition.entities.add_group
            group.name = direction == :vertical ? 'PHAO_THANH_DUNG' : "PHAO_THANH_NGANG_#{idx}"
            ents = group.entities
            # Build a closed rectangular solid explicitly: no pushpull direction ambiguity.
            p = [[x0,0,z0],[x0+xlen,0,z0],[x0+xlen,0,z0+zlen],[x0,0,z0+zlen]]
            q = p.map { |x,y,z| [x,y+t,z] }
            quads = [[p[0],p[1],p[2],p[3]],[q[3],q[2],q[1],q[0]],
                     [p[0],p[1],q[1],q[0]],[p[1],p[2],q[2],q[1]],
                     [p[2],p[3],q[3],q[2]],[p[3],p[0],q[0],q[3]]]
            quads.each do |quad|
              face = ents.add_face(quad)
              raise 'Không tạo được mặt thanh phào.' unless face
            end
            # Add a raised narrow bead as part of this rail's own Group.
            if direction == :vertical
              bx = x0 + xlen * 0.38
              bz = z0
              bw = [bead_w, xlen * 0.24].min
              bl = zlen
            else
              bx = x0
              bz = z0 + zlen * 0.38
              bw = xlen
              bl = [bead_w, zlen * 0.24].min
            end
            bp = [[bx,-bead_h,bz],[bx+bw,-bead_h,bz],
                  [bx+bw,-bead_h,bz+bl],[bx,-bead_h,bz+bl]]
            bq = bp.map { |x,y,z| [x,y+bead_h,z] }
            [[bp[0],bp[1],bp[2],bp[3]],[bq[3],bq[2],bq[1],bq[0]],
             [bp[0],bp[1],bq[1],bq[0]],[bp[1],bp[2],bq[2],bq[1]],
             [bp[2],bp[3],bq[3],bq[2]],[bp[3],bp[0],bq[0],bq[3]]].each do |quad|
              ents.add_face(quad)
            end
            group.transform!(Geom::Transformation.rotation(ORIGIN, X_AXIS, 90.degrees))
            group.set_attribute('TT_PANEL_READY', 'part', "PHAO_L_THANH_#{idx + 1}")
          end
          # Add the upright infill/back board as a separate solid Group.
          # The frame rails remain flat in XY; this board rises in +Z from the
          # rear inner edge, giving the L-corner assembly its missing standing panel.
          if @key == 'phao_l_hai_ben'
            upright_x = @height
            upright_y = @width - @height
            upright_len = @width - 2.0 * @height
          else
            upright_x = @height
            upright_y = @height
            upright_len = @width - @height
          end
          if upright_len > 0
            upright = definition.entities.add_group
            upright.name = 'PHAO_TAM_DUNG_RIENG'
            ue = upright.entities
            x0 = upright_x
            y0 = upright_y
            z0 = @thickness
            x1 = x0 + upright_len
            y1 = y0 + @thickness
            z1 = z0 + @height
            corners = [[x0,y0,z0],[x1,y0,z0],[x1,y1,z0],[x0,y1,z0],
                       [x0,y0,z1],[x1,y0,z1],[x1,y1,z1],[x0,y1,z1]]
            [[0,1,2,3],[4,7,6,5],[0,4,5,1],[1,5,6,2],[2,6,7,3],[3,7,4,0]].each do |ids|
              face = ue.add_face(ids.map { |n| corners[n] })
              raise 'Không tạo được tấm đứng phào.' unless face
            end
            upright.set_attribute('TT_PANEL_READY', 'part', 'PHAO_TAM_DUNG')
          end
          definition.set_attribute('TT_PANEL_READY', 'split_parts', l_profile_rail_specs.length + 1)
        else
          pts = rotate_preview(outline(ORIGIN, place_u, place_v), place_u, place_v)
          normal = place_u.cross(place_v)
          face = definition.entities.add_face(pts)
          raise 'Không tạo được mặt tấm.' unless face
          face.reverse! if face.normal.dot(normal) < 0
          face.pushpull(@thickness)
        end
        # Geometry is centered around local ORIGIN; move the component center
        # to the picked point. Keep world upright/flat axes, not camera tilt.
        tr = Geom::Transformation.translation(origin)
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


# Dedicated technical cornice tool: independent upright and horizontal rails.
module TranTuanNoiThat
  module PhaoGocL
    extend self

    def run
      prompts = [
        'Cạnh mặt đứng A (mm):', 'Cạnh mặt đáy B (mm):',
        'Độ dày ván T (mm):', 'Độ nhô so với mép tủ (mm, 0 = bằng mép tủ):',
        'Phạm vi bo phào:', 'Vị trí chân đế B:'
      ]
      saved_overhang = TranTuanNoiThat.setting('phao_goc_l_overhang_mm', 0.0).to_f
      defaults = [80.0, 60.0, 17.5, saved_overhang, 'Chữ L (2 cạnh: Rộng + Dài)', 'Nằm dưới (Đỡ phào)']
      lists = [
        '', '', '', '',
        'Chữ L (2 cạnh: Rộng + Dài)|Chữ U (3 cạnh: Rộng - Dài - Rộng)|Kín 4 cạnh (Bao quanh)',
        'Nằm dưới (Đỡ phào)|Nằm trên (Úp trần)'
      ]
      values = UI.inputbox(prompts, defaults, lists, 'TẠO PHÀO GÓC L – THÔNG SỐ')
      return unless values
      a, b, t, overhang = values[0..3].map { |v| Float(v).mm }
      raise 'A, B và T phải lớn hơn 0.' unless a > 0 && b > 0 && t > 0
      raise 'Độ nhô không được âm.' if overhang < 0
      raise 'Cạnh A và B phải lớn hơn độ dày T.' unless a > t && b > t
      TranTuanNoiThat.save_setting('phao_goc_l_overhang_mm', overhang.to_mm)
      Sketchup.active_model.select_tool(Tool.new(a, b, t, overhang, values[4], values[5]))
    rescue StandardError => e
      UI.messagebox("Tạo phào góc L: #{e.message}")
    end

    class Tool
      def initialize(a, b, t, overhang, scope, base_position)
        @a, @b, @t, @overhang = a, b, t, overhang
        @scope, @base_position = scope.to_s, base_position.to_s
        @points = []
        @ip = Sketchup::InputPoint.new
        Sketchup.status_text = 'Phào góc: click góc 1, góc 2 xác định cạnh rộng, góc 3 xác định chiều dài; ENTER để tạo.'
      end

      def onMouseMove(_flags, x, y, view)
        @ip.pick(view, x, y)
        view.tooltip = @ip.tooltip if @ip.valid?
        view.invalidate
      end

      def onLButtonDown(_flags, x, y, view)
        @ip.pick(view, x, y)
        return unless @ip.valid?
        if @points.length < 3
          @points << @ip.position
          prompts = [
            'Đã chọn góc 1 – chọn góc 2 xác định cạnh rộng.',
            'Đã chọn cạnh rộng – chọn góc 3 xác định chiều dài.',
            'Đã đủ 3 điểm – nhấn ENTER để dựng phào.'
          ]
          Sketchup.status_text = prompts[@points.length - 1]
        else
          @points = [@ip.position]
          Sketchup.status_text = 'Chọn góc 2 xác định cạnh rộng.'
        end
        view.invalidate
      end

      def onKeyDown(key, _repeat, _flags, view)
        if key == 13 && @points.length == 3
          build
          @points.clear
          view.invalidate
        elsif key == 27
          Sketchup.active_model.select_tool(nil)
        end
      end

      def rectangle
        return nil unless @points.length >= 3
        p0, p1, p2 = @points
        edge = p1 - p0
        return nil if edge.length < 1.mm
        up = Geom::Vector3d.new(0, 0, 1)
        side = edge.cross(up)
        return nil if side.length < 1e-6
        side.normalize!
        width = (p2 - p1).dot(side)
        return nil if width.abs < 1.mm
        p2o = p1.offset(side, width)
        p3o = p0.offset(side, width)
        [p0, p1, p2o, p3o]
      end

      def draw(view)
        @ip.draw(view) if @ip.valid?
        return if @points.empty? || !@ip.valid?
        pts = @points + [@ip.position]
        view.drawing_color = Sketchup::Color.new(0, 180, 220)
        view.line_width = 2
        view.draw(GL_LINE_STRIP, pts)
        r = rectangle
        if r
          view.drawing_color = Sketchup::Color.new(30, 190, 90)
          view.draw(GL_LINE_LOOP, r)
        end
      rescue StandardError
        nil
      end

      def build
        rect = rectangle
        raise 'Ba điểm chưa tạo được hình chữ nhật trên mặt phẳng ngang.' unless rect
        p0, p1, p2, p3 = rect
        edge_defs = [
          {s: p0, e: p1, short: true},
          {s: p1, e: p2, short: false},
          {s: p2, e: p3, short: true},
          {s: p3, e: p0, short: false}
        ]
        edge_defs = case @scope
        when /^Chữ U/ then edge_defs[0, 3]
        when /^Kín 4/ then edge_defs
        else edge_defs[0, 2]
        end
        model = Sketchup.active_model
        model.start_operation('Tạo phào góc L – chi tiết riêng', true)
        root = model.active_entities.add_group
        root.name = 'PHAO_GOC_L_CUM'
        edge_defs.each_with_index do |edge, index|
          # Long rails cover the end grain of adjoining short rails.
          # Extend the long member by the board thickness at each joining end.
          edge_start = edge[:s]
          edge_end = edge[:e]
          raw_direction = edge_end - edge_start
          next if raw_direction.length <= 1.mm
          raw_direction.normalize!
          if edge[:short] && @scope.start_with?('Chữ U')
            # U frame: the two short front/rear rails stop at the long rail's
            # inner face. The long rail then covers their end grain at both
            # corners. Trim the first short rail at its end and the second at
            # its start so the independent solids meet without overlap.
            if index == 0
              edge_end = edge_end.offset(raw_direction.reverse, @t)
            elsif index == 2
              edge_start = edge_start.offset(raw_direction, @t)
            end
          elsif !edge[:short]
            # Long rail covers both short rails in a U frame; for L, only its
            # first end is joined. Closed frame joins both ends as well.
            join_at_start = true
            join_at_end = @scope.start_with?('Chữ U') || @scope.start_with?('Kín 4')
            edge_start = edge_start.offset(raw_direction.reverse, @t) if join_at_start
            edge_end = edge_end.offset(raw_direction, @t) if join_at_end
            edge_end = edge_end.offset(raw_direction.reverse, @t) unless join_at_end
          end
          d = edge_end - edge_start
          length = d.length
          next if length <= 1.mm
          d.normalize!
          up = Geom::Vector3d.new(0, 0, 1)
          inward = up.cross(d)
          inward.normalize!
          outward = inward.reverse
          # Picked cabinet edge is the datum for the OUTER face of the upright.
          # At 0 mm overhang, the outer face lands exactly on the picked edge.
          start = edge_start.offset(inward, @t - @overhang)
          # Independent vertical board: thickness T, height A, own Group.
          vertical = root.entities.add_group
          vertical.name = "PHAO_DUNG_#{index + 1}"
          vface = vertical.entities.add_face(
            [0, 0, 0], [length, 0, 0], [length, @t, 0], [0, @t, 0]
          )
          raise 'Không tạo được mặt phào đứng.' unless vface
          vface.reverse! if vface.normal.z < 0
          vface.pushpull(-@a)
          vertical.transform!(Geom::Transformation.axes(start, d, inward, up))
          flip_axis = Geom::Transformation.rotation(start.offset(d, length / 2.0), d, 180.degrees)
          vertical.transform!(flip_axis)
          vertical.set_attribute('TT_PHAO_GOC_L', 'part', 'PHAO_DUNG')

          # Independent horizontal base rail, positioned under/over the upright.
          base = root.entities.add_group
          base.name = "PHAO_NGANG_#{index + 1}"
          z0 = @base_position.start_with?('Nằm trên') ? (@a - @t) : 0.0
          # Horizontal rail sits BEHIND the upright board, not underneath
          # or overlapping it. Its depth begins at T and ends at B in local
          # inward/outward coordinates, so the two independent solids meet
          # face-to-face along the upright's rear face.
          raise 'Cạnh đáy B phải lớn hơn độ dày T.' unless @b > @t
          bface = base.entities.add_face(
            [0, 0.0, z0], [length, 0.0, z0],
            [length, @t - @b, z0], [0, @t - @b, z0]
          )
          raise 'Không tạo được mặt phào ngang.' unless bface
          bface.reverse! if bface.normal.z < 0
          bface.pushpull(-@t)
          base.transform!(Geom::Transformation.axes(start, d, inward, up))
          base.transform!(flip_axis)
          base.set_attribute('TT_PHAO_GOC_L', 'part', 'PHAO_NGANG')
        end
        root.set_attribute('TT_PHAO_GOC_L', 'scope', @scope)
        root.set_attribute('TT_PHAO_GOC_L', 'standing_height_mm', @a.to_mm)
        root.set_attribute('TT_PHAO_GOC_L', 'base_width_mm', @b.to_mm)
        root.set_attribute('TT_PHAO_GOC_L', 'thickness_mm', @t.to_mm)
        model.selection.clear
        model.selection.add(root)
        model.commit_operation
        Sketchup.status_text = 'Đã tạo phào; từng thanh đứng và thanh ngang là Group riêng. Click công cụ để tạo cụm tiếp theo; ESC thoát.'
      rescue StandardError => e
        model.abort_operation if model && model.active_operation
        UI.messagebox("Tạo phào góc L: #{e.message}")
      end
    end
  end
end
