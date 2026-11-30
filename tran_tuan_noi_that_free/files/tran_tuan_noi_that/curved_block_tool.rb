# encoding: UTF-8
require 'sketchup.rb'
module TranTuanNoiThat
  module CurvedBlock
    extend self
    DEFAULTS={'radius'=>120.0,'panel_thickness'=>17.5,'rib_thickness'=>50.0,'rib_width'=>80.0,'long_ribs'=>4,'height'=>300.0,'segments'=>48,'preview'=>true,'name'=>'ABF_HANEBOCONG','tag'=>'BOCONG'}.freeze
    CORNERS=[['TRÊN PHẢI',0.0],['TRÊN TRÁI',Math::PI/2.0],['DƯỚI TRÁI',Math::PI],['DƯỚI PHẢI',Math::PI*1.5]].freeze
    def value(k); TranTuanNoiThat.setting("curved_block_#{k}",DEFAULTS[k]); end
    def show_settings
      keys=%w[radius panel_thickness rib_thickness rib_width long_ribs height segments preview name tag]
      prompts=['Bán kính ngoài cung R (mm)','Chiều dày tấm bo (mm)','Dày sườn đỡ (mm)','Rộng sườn đỡ (mm)','Số sườn đỡ','Chiều cao mặc định (mm)','Độ mịn cung (16–128)','Hiện Preview','Tên Group','Tag']
      vals=UI.inputbox(prompts,keys.map{|k|value(k)},['','','','','','','','','true|false','',''],'CÀI ĐẶT VẼ CỤC BO CONG')
      return false unless vals
      keys.each_with_index do |k,i|
        v=(i==7 ? vals[i].to_s=='true' : (i<=6 ? vals[i].to_f : vals[i].to_s))
        raise "Thông số #{prompts[i]} không hợp lệ" if i<=5 && v<=0
        raise 'Số sườn phải từ 1 đến 20' if i==4 && !v.to_i.between?(1,20)
        raise 'Độ mịn cung phải từ 16 đến 128' if i==6 && !v.to_i.between?(16,128)
        TranTuanNoiThat.save_setting("curved_block_#{k}",v)
      end
      true
    rescue=>e
      UI.messagebox("Cài đặt Vẽ Cục Bo Cong: #{e.message}");false
    end
    def activate; Sketchup.active_model.select_tool(Tool.new); end
    class Tool
      def initialize; @state=0;@ip=Sketchup::InputPoint.new;@height=CurvedBlock.value('height').to_f.mm;@corner_index=0;end
      def activate;Sketchup.status_text='VẼ CỤC BO CONG: Click P1 → kéo đáy chữ nhật → click chốt → kéo lên Z → click tạo. SHIFT đổi 4 góc · TAB cài đặt · ESC hủy.';end
      def onMouseMove(_f,x,y,v)
        if @state==0;@ip.pick(v,x,y);@cursor=@ip.position if @ip.valid?
        elsif @state==1;@cursor=Geom.intersect_line_plane(v.pickray(x,y),[@p1,Z_AXIS])
        elsif @state==2;p=Geom.intersect_line_plane(v.pickray(x,y),[@p1,@height_plane]);@height=p.z-@p1.z if p;end
        v.invalidate
      rescue
      end
      def onLButtonDown(_f,x,y,v)
        if @state==0;@ip.pick(v,x,y);return unless @ip.valid?;@p1=@ip.position;@state=1
        elsif @state==1
          p=Geom.intersect_line_plane(v.pickray(x,y),[@p1,Z_AXIS])||@cursor;return unless p
          @base=rect(@p1,p);return if (@base[1].x-@base[0].x).abs<1.mm||(@base[3].y-@base[0].y).abs<1.mm
          d=@base[2]-@base[0];@height_plane=Geom::Vector3d.new(-d.y,d.x,0);@state=2
        else;create_geometry;reset_tool;end
        v.invalidate
      rescue=>e;UI.messagebox("Vẽ Cục Bo Cong: #{e.class}: #{e.message}")
      end
      def onKeyDown(k,_r,_f,v)
        if k==VK_SHIFT
          @corner_index=(@corner_index+1)%4
          Sketchup.status_text="GÓC BO: #{CurvedBlock::CORNERS[@corner_index][0]}"
        elsif k==9 || (defined?(VK_TAB)&&k==VK_TAB);CurvedBlock.show_settings
        elsif k==VK_ESCAPE;reset_tool;end
        v.invalidate
      end
      def onCancel(_r,v);reset_tool;v.invalidate;end
      def reset_tool;@state=0;@p1=@base=@cursor=nil;@height=CurvedBlock.value('height').to_f.mm;end
      def rect(a,b)
        x1,x2=[a.x,b.x].minmax;y1,y2=[a.y,b.y].minmax
        [Geom::Point3d.new(x1,y1,a.z),Geom::Point3d.new(x2,y1,a.z),Geom::Point3d.new(x2,y2,a.z),Geom::Point3d.new(x1,y2,a.z)]
      end
      def geometry_data
        x1,x2=[@base[0].x,@base[1].x].minmax;y1,y2=[@base[0].y,@base[3].y].minmax
        th=CurvedBlock.value('panel_thickness').to_f.mm;r=[CurvedBlock.value('radius').to_f.mm,(x2-x1)/2.0,(y2-y1)/2.0].min
        raise 'Đáy quá nhỏ so với bán kính/chiều dày tấm.' if r<=th+1.mm
        i=@corner_index;cx=(i==1||i==2) ? x1+r : x2-r;cy=(i==0||i==1) ? y2-r : y1+r
        a0=CORNERS[i][1];n=[[CurvedBlock.value('segments').to_i,16].max,128].min
        outer=[];inner=[]
        (0...n).each do |j|
          a=a0+Math::PI/2.0*j.to_f/(n-1);outer<<Geom::Point3d.new(cx+r*Math.cos(a),cy+r*Math.sin(a),@p1.z)
          ri=r-th;inner<<Geom::Point3d.new(cx+ri*Math.cos(a),cy+ri*Math.sin(a),@p1.z)
        end
        [r,th,outer,inner]
      end
      def draw(v)
        return if CurvedBlock.value('preview')==false
        v.drawing_color=Sketchup::Color.new(35,145,245,190)
        if @state==1&&@cursor;p=rect(@p1,@cursor);v.draw(GL_LINE_STRIP,p+[p[0]])
        elsif @state==2&&@base
          _r,_t,o,i=geometry_data;ot=o.map{|p|p.offset(Z_AXIS,@height)};it=i.map{|p|p.offset(Z_AXIS,@height)}
          [o,i,ot,it].each{|line|v.draw(GL_LINE_STRIP,line)}
          [o.first,o.last,i.first,i.last].each{|p|v.draw(GL_LINES,[p,p.offset(Z_AXIS,@height)])}
          v.draw(GL_LINES,[o.first,i.first]);v.draw(GL_LINES,[o.last,i.last])
        end
      rescue
      end
      def add_triangle(e,a,b,c)
        return if a.distance(b)<0.001 || b.distance(c)<0.001 || c.distance(a)<0.001
        e.add_face(a,b,c)
      end
      def add_quad(e,a,b,c,d)
        add_triangle(e,a,b,c)
        add_triangle(e,a,c,d)
      end
      def add_panel(e,o,i,h)
        ot=o.map{|p|p.offset(Z_AXIS,h)};it=i.map{|p|p.offset(Z_AXIS,h)}
        (0...o.length-1).each do |k|
          j=k+1
          add_quad(e,o[k],o[j],ot[j],ot[k])
          add_quad(e,i[j],i[k],it[k],it[j])
          add_quad(e,ot[k],ot[j],it[j],it[k])
          add_quad(e,o[k],i[k],i[j],o[j])
        end
        add_quad(e,o.first,ot.first,it.first,i.first)
        add_quad(e,o.last,i.last,it.last,ot.last)
      end
      def add_ribs(e,o,i,h)
        n=[[CurvedBlock.value('long_ribs').to_i,1].max,20].min
        thick=CurvedBlock.value('rib_thickness').to_f.mm
        width=CurvedBlock.value('rib_width').to_f.mm
        n.times do |k|
          idx=((k+0.5)/n.to_f*(o.length-1)).round;op=o[idx];ip=i[idx]
          tangent=Geom::Vector3d.new(-(op.y-ip.y),op.x-ip.x,0);tangent.normalize!
          half=[width/2.0,op.distance(ip)*0.45].min
          # Sườn là tấm đứng đặt vuông góc tiếp tuyến cung; mép trong/ngoài lấy trực tiếp từ cung.
          a=op.offset(tangent,-half);b=op.offset(tangent,half);c=ip.offset(tangent,half);d=ip.offset(tangent,-half)
          radial=op-ip;radial.normalize!;radial.length=thick
          aa=a.offset(radial);bb=b.offset(radial);cc=c.offset(radial);dd=d.offset(radial)
          base=[a,b,c,d];back=[aa,bb,cc,dd]
          base.each_with_index{|p,j|q=(j+1)%4;add_quad(e,p,base[q],back[q],back[j])}
          add_quad(e,a,d,c,b);add_quad(e,aa,bb,cc,dd)
          top=base.map{|p|p.offset(Z_AXIS,h)};top2=back.map{|p|p.offset(Z_AXIS,h)}
          top.each_with_index{|p,j|q=(j+1)%4;add_quad(e,p,top[q],top2[q],top2[j])}
          add_quad(e,top[0],top[1],top[2],top[3]);add_quad(e,top2[0],top2[3],top2[2],top2[1])
        end
      end
      def create_geometry
        m=Sketchup.active_model;h=@height.abs;raise 'Chiều cao phải lớn hơn 0.' if h<1.mm
        r,th,o,i=geometry_data;m.start_operation('Vẽ Cục Bo Cong - tấm cung liền',true)
        g=m.active_entities.add_group;g.name=CurvedBlock.value('name').to_s;g.layer=m.layers.add(CurvedBlock.value('tag').to_s)
        add_panel(g.entities,o,i,h);add_ribs(g.entities,o,i,h)
        g.set_attribute('TT_CurvedBlock','corner_index',@corner_index);g.set_attribute('TT_CurvedBlock','corner_name',CORNERS[@corner_index][0])
        g.set_attribute('TT_CurvedBlock','radius_mm',r.to_mm);g.set_attribute('TT_CurvedBlock','panel_thickness_mm',th.to_mm)
        g.set_attribute('TT_CurvedBlock','height_mm',h.to_mm);g.set_attribute('TT_CurvedBlock','single_continuous_arc_panel',true)
        m.commit_operation;m.selection.clear;m.selection.add(g)
      rescue=>e
        m.abort_operation if m;raise e
      end
    end
  end
end
