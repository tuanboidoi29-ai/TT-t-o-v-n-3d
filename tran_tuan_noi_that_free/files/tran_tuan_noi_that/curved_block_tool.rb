# encoding: UTF-8
require 'sketchup.rb'
module TranTuanNoiThat
 module CurvedBlock
  extend self
  DEFAULTS={'radius'=>120.0,'panel_thickness'=>17.5,'rib_thickness'=>50.0,'rib_width'=>80.0,'long_ribs'=>4,'cross_ribs'=>4,'height'=>300.0,'segments'=>32,'auto_notch'=>true,'preview'=>true,'name'=>'ABF_HANEBOCONG','tag'=>'BOCONG'}.freeze
  def value(k); TranTuanNoiThat.setting("curved_block_#{k}",DEFAULTS[k]); end
  def show_settings
   keys=%w[radius panel_thickness rib_thickness rib_width long_ribs cross_ribs height segments auto_notch preview name tag]
   prompts=['Bán kính bo góc R (mm)','Dày tấm (mm)','Dày sườn (mm)','Rộng sườn (mm)','Số sườn dọc cung','Số sườn ngang','Chiều cao mặc định (mm)','Độ mịn cung','Tự tạo khấc âm/dương','Hiện Preview','Tên Group','Tag']
   vals=UI.inputbox(prompts,keys.map{|k|value(k)},['','','','','','','','','true|false','true|false','',''],'CÀI ĐẶT VẼ CỤC BO CONG')
   return false unless vals
    keys.each_with_index do |k, i|
      if i == 8 || i == 9
        v = vals[i].to_s == 'true'
      elsif i <= 7
        v = vals[i].to_f
      else
        v = vals[i].to_s
      end

      if i <= 7 && v <= 0
        raise "Thông số #{prompts[i]} không hợp lệ"
      end
      if (i == 4 || i == 5) && !v.to_i.between?(1, 20)
        raise 'Số sườn từ 1 đến 20'
      end
      TranTuanNoiThat.save_setting("curved_block_#{k}", v)
    end
   true
  rescue=>e
   UI.messagebox("Cài đặt lỗi: #{e.message}");false
  end
  def activate;Sketchup.active_model.select_tool(Tool.new);end
  class Tool
   def initialize;@state=0;@ip=Sketchup::InputPoint.new;@height=CurvedBlock.value('height').to_f.mm;@flip=false;end
   def activate;Sketchup.status_text='VẼ CỤC BO CONG: Click P1 → kéo vẽ đáy chữ nhật → click chốt đáy → kéo lên Z → click tạo. SHIFT đổi góc bo · TAB cài đặt · ESC hủy.';end
   def onMouseMove(f,x,y,v)
    if @state==0;@ip.pick(v,x,y);@cursor=@ip.position if @ip.valid?
    elsif @state==1;@cursor=Geom.intersect_line_plane(v.pickray(x,y),[@p1,Z_AXIS]) rescue nil
    elsif @state==2;p=Geom.intersect_line_plane(v.pickray(x,y),[@p1,@height_plane]);@height=p.z-@p1.z if p;end
    v.invalidate
   rescue
   end
   def onLButtonDown(f,x,y,v)
    if @state==0;@ip.pick(v,x,y);return unless @ip.valid?;@p1=@ip.position;@state=1
    elsif @state==1
     p=Geom.intersect_line_plane(v.pickray(x,y),[@p1,Z_AXIS])||@cursor;return unless p
     @base=rect(@p1,p);return if (@base[1].x-@base[0].x).abs<1.mm||(@base[3].y-@base[0].y).abs<1.mm
     d=@base[1]-@base[0];@height_plane=Geom::Vector3d.new(-d.y,d.x,0);@state=2
    else;create_geometry;reset_tool;end
    v.invalidate
   rescue=>e;UI.messagebox("Vẽ Cục Bo Cong: #{e.class}: #{e.message}")
   end
   def onKeyDown(k,r,f,v)
    if k == VK_SHIFT
     @flip = !@flip
    elsif k == 9 || (defined?(VK_TAB) && k == VK_TAB)
     CurvedBlock.show_settings
     Sketchup.status_text = 'CÀI ĐẶT VẼ CỤC BO CONG: đã mở bảng thông số.'
    elsif k == VK_ESCAPE
     reset_tool
    end
    v.invalidate
   end
   def onCancel(r,v);reset_tool;v.invalidate;end
   def reset_tool;@state=0;@p1=@base=@cursor=nil;@height=CurvedBlock.value('height').to_f.mm;end
   def rect(a,b);x1,x2=[a.x,b.x].minmax;y1,y2=[a.y,b.y].minmax;[Geom::Point3d.new(x1,y1,a.z),Geom::Point3d.new(x2,y1,a.z),Geom::Point3d.new(x2,y2,a.z),Geom::Point3d.new(x1,y2,a.z)];end
   def corner_data
    x1,x2=[@base[0].x,@base[1].x].minmax;y1,y2=[@base[0].y,@base[3].y].minmax
    r=[CurvedBlock.value('radius').to_f.mm,[(x2-x1)/2.0,(y2-y1)/2.0].min].min
    raise 'Mặt đáy quá nhỏ so với bán kính bo.' if r<1.mm
    if @flip
     cx=x1+r;cy=y2-r; a0=Math::PI/2.0;a1=Math::PI
    else
     cx=x2-r;cy=y2-r;a0=0.0;a1=Math::PI/2.0
    end
    n=[[CurvedBlock.value('segments').to_i,8].max,128].min
    arc=(0..n).map{|i|t=a0+(a1-a0)*i.to_f/n;Geom::Point3d.new(cx+r*Math.cos(t),cy+r*Math.sin(t),@base[0].z)}
    [x1,x2,y1,y2,r,cx,cy,arc]
   end
   def outline
    x1,x2,y1,y2,r,cx,cy,arc=corner_data
    if @flip
     [Geom::Point3d.new(x1,y1,@p1.z),Geom::Point3d.new(x2,y1,@p1.z),Geom::Point3d.new(x2,y2,@p1.z),Geom::Point3d.new(x1+r,y2,@p1.z)] + arc.reverse[1..-2] + [Geom::Point3d.new(x1,y2-r,@p1.z)]
    else
     [Geom::Point3d.new(x1,y1,@p1.z),Geom::Point3d.new(x2,y1,@p1.z),Geom::Point3d.new(x2,y2-r,@p1.z)] + arc[1..-2] + [Geom::Point3d.new(x2-r,y2,@p1.z),Geom::Point3d.new(x1,y2,@p1.z)]
    end
   end
   def draw(v)
    return unless CurvedBlock.value('preview')!=false
    v.drawing_color=Sketchup::Color.new(40,160,255,190)
    if @state==1&&@cursor;p=rect(@p1,@cursor);v.draw(GL_LINE_STRIP,p+[p[0]])
    elsif @state==2&&@base
     poly=outline;top=poly.map{|p|p.offset(Z_AXIS,@height)};v.draw(GL_LINE_STRIP,poly+[poly[0]]);v.draw(GL_LINE_STRIP,top+[top[0]]);poly.each_with_index{|p,i|v.draw(GL_LINES,[p,top[i]])}
     v.draw(GL_LINE_STRIP,corner_data[7]);v.draw(GL_LINE_STRIP,corner_data[7].map{|p|p.offset(Z_AXIS,@height)})
    end
   rescue
   end
   def create_geometry
    m=Sketchup.active_model;h=@height.abs;raise 'Chiều cao phải lớn hơn 0' if h<1.mm
    x1,x2,y1,y2,r,cx,cy,arc=corner_data;pt=CurvedBlock.value('panel_thickness').to_f.mm;rt=CurvedBlock.value('rib_thickness').to_f.mm
    m.start_operation('Vẽ Cục Bo Cong - Bo 1 góc và tạo sườn',true)
    g=m.active_entities.add_group;g.name=CurvedBlock.value('name').to_s;g.layer=m.layers.add(CurvedBlock.value('tag').to_s);e=g.entities
    # Mặt đáy và các đợt ngang có cùng biên dạng bo một góc.
    poly=outline
    [0.0, h/2.0, h-pt].uniq.each do |zz|
     face=e.add_face(poly.map{|p|p.offset(Z_AXIS,zz)})
     if face
      face.reverse! if face.normal.z<0
      face.pushpull(pt)
     end
    end
    # Tấm cong đứng ôm đúng cung 1/4 đường tròn.
    arc.each_cons(2){|p,q|n=Geom::Vector3d.new((p.x+q.x)/2.0-cx,(p.y+q.y)/2.0-cy,0);n.length=pt;p2=p.offset(n);q2=q.offset(n);prism(e,p,q,p2,q2,h)}
    # Hai tấm hồi thẳng tạo thành góc vuông, nối tiếp hai đầu cung.
    if @flip
     box(e,x1,y1,@p1.z,pt,y2-y1,h);box(e,x1,y2-pt,@p1.z,x2-x1,pt,h)
    else
     box(e,x1,y1,@p1.z,x2-x1,pt,h);box(e,x2-pt,y1,@p1.z,pt,y2-y1,h)
    end
    # Sườn hướng tâm phân bố đều theo cung bo, dựng đứng và liên kết hai cánh.
    count=[[CurvedBlock.value('long_ribs').to_i,1].max,20].min
    (1..count).each do |i|
     idx=(arc.length-1)*i.to_f/(count+1);p0=arc[idx.floor];p1=arc[[idx.ceil,arc.length-1].min];t=idx-idx.floor;p=Geom::Point3d.new(p0.x+(p1.x-p0.x)*t,p0.y+(p1.y-p0.y)*t,p0.z+(p1.z-p0.z)*t)
     radial=Geom::Vector3d.new(p.x-cx,p.y-cy,0);radial.length=[r-pt,1.mm].max
     inner=Geom::Point3d.new(cx,cy,@p1.z).offset(radial)
     tang=Geom::Vector3d.new(-radial.y,radial.x,0);tang.length=rt
     a=inner.offset(tang,-0.5);b=inner.offset(tang,0.5)
     box_between(e,a,b,p.offset(tang,-0.5),p.offset(tang,0.5),h)
    end
    # Sườn ngang chạy theo mặt bằng bo cong; thêm các vách nối hai cánh.
    cross=[[CurvedBlock.value('cross_ribs').to_i,1].max,20].min
    (1..cross).each{|i|zz=pt+(h-2*pt)*i.to_f/(cross+1);e.add_face(poly.map{|p|p.offset(Z_AXIS,zz)})}
    g.set_attribute('TT_CurvedBlock','radius_mm',r.to_mm);g.set_attribute('TT_CurvedBlock','auto_notch',!!CurvedBlock.value('auto_notch'));g.set_attribute('TT_CurvedBlock','height_mm',h.to_mm);g.set_attribute('TT_CurvedBlock','corner','rounded_90')
    m.commit_operation;m.selection.clear;m.selection.add(g)
   rescue=>err
    m.abort_operation if m
    raise err
   end
   def box(e,x,y,z,dx,dy,dz)
    return if dx<=0||dy<=0||dz<=0
    a=Geom::Point3d.new(x,y,z);b=Geom::Point3d.new(x+dx,y,z);c=Geom::Point3d.new(x+dx,y+dy,z);d=Geom::Point3d.new(x,y+dy,z);aa=a.offset(Z_AXIS,dz);bb=b.offset(Z_AXIS,dz);cc=c.offset(Z_AXIS,dz);dd=d.offset(Z_AXIS,dz)
    e.add_face(a,d,c,b);e.add_face(aa,bb,cc,dd);e.add_face(a,b,bb,aa);e.add_face(b,c,cc,bb);e.add_face(c,d,dd,cc);e.add_face(d,a,aa,dd)
   end
   def prism(e,p,q,p2,q2,h)
    a=p.offset(Z_AXIS,h);b=q.offset(Z_AXIS,h);c=q2.offset(Z_AXIS,h);d=p2.offset(Z_AXIS,h)
    e.add_face(p,q,b,a);e.add_face(p2,d,c,q2);e.add_face(p,p2,d,a);e.add_face(q,b,c,q2);e.add_face(a,b,c,d);e.add_face(p,q,q2,p2)
   end
   def box_between(e,a,b,c,d,h)
    aa=a.offset(Z_AXIS,h);bb=b.offset(Z_AXIS,h);cc=c.offset(Z_AXIS,h);dd=d.offset(Z_AXIS,h)
    e.add_face(a,b,bb,aa);e.add_face(b,d,dd,bb);e.add_face(d,c,cc,dd);e.add_face(c,a,aa,cc);e.add_face(aa,bb,dd,cc);e.add_face(a,c,d,b)
   end
  end
 end
end
