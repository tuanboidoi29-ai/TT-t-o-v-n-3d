# encoding: UTF-8
require 'sketchup.rb'
module TranTuanNoiThat
 module CurvedBlock
  extend self
  DEFAULTS={'radius'=>120.0,'panel_thickness'=>17.5,'rib_thickness'=>50.0,'rib_width'=>80.0,'long_ribs'=>4,'cross_ribs'=>4,'height'=>300.0,'segments'=>32,'auto_notch'=>true,'preview'=>true,'name'=>'ABF_HANEBOCONG','tag'=>'BOCONG'}.freeze
  def value(k); TranTuanNoiThat.setting("curved_block_#{k}",DEFAULTS[k]); end
  def show_settings
   keys=%w[radius panel_thickness rib_thickness rib_width long_ribs cross_ribs height segments auto_notch preview name tag]
   prompts=['Bán kính cung R (mm)','Dày tấm cong (mm)','Dày sườn (mm)','Rộng sườn (mm)','Sườn dọc','Sườn ngang','Chiều cao mặc định (mm)','Độ mịn cung','Tự tạo khấc âm/dương','Hiện Preview','Tên Group','Tag']
   vals=UI.inputbox(prompts,keys.map{|k|value(k)},['','','','','','','','','true|false','true|false','',''],'CÀI ĐẶT VẼ CỤC BO CONG')
   return false unless vals
   keys.each_with_index{|k,i| v=(i==8||i==9) ? vals[i].to_s=='true' : ((i<=7) ? vals[i].to_f : vals[i].to_s); raise "Thông số #{prompts[i]} không hợp lệ" if i<=7 && v<=0; raise 'Số lượng sườn từ 1 đến 20' if [4,5].include?(i)&&!v.to_i.between?(1,20); TranTuanNoiThat.save_setting("curved_block_#{k}",v)}
   true
  rescue=>e
   UI.messagebox("Cài đặt lỗi: #{e.message}"); false
  end
  def activate; Sketchup.active_model.select_tool(Tool.new); end
  class Tool
   def initialize; @state=0; @ip=Sketchup::InputPoint.new; @height=CurvedBlock.value('height').to_f.mm; @flip=false; end
   def activate; Sketchup.status_text='VẼ CỤC BO CONG: Click P1 → kéo vẽ đáy vuông/chữ nhật → click chốt đáy → kéo lên theo Z → click tạo. SHIFT đảo phía cong · TAB cài đặt · ESC hủy.'; end
   def onMouseMove(f,x,y,v)
    @ip.pick(v,x,y)
    if @state==0; @cursor=@ip.position if @ip.valid?
    elsif @state==1; @cursor=Geom.intersect_line_plane(v.pickray(x,y),[@p1,Z_AXIS]) rescue nil
    elsif @state==2; p=Geom.intersect_line_plane(v.pickray(x,y),[@p1,@vertical_plane_normal]); @height=p.z-@p1.z if p; end
    v.invalidate
   rescue
   end
   def onLButtonDown(f,x,y,v)
    if @state==0
     @ip.pick(v,x,y); return unless @ip.valid?; @p1=@ip.position; @state=1
    elsif @state==1
     p=Geom.intersect_line_plane(v.pickray(x,y),[@p1,Z_AXIS]) || @cursor; return unless p
     @base=rect(@p1,p); return if (@base[1].x-@base[0].x).abs<1.mm || (@base[3].y-@base[0].y).abs<1.mm
     d=@base[1]-@base[0]; @vertical_plane_normal=Geom::Vector3d.new(-d.y,d.x,0); @state=2
    else
     create_geometry; reset_tool
    end
    v.invalidate
   rescue=>e
    UI.messagebox("Vẽ Cục Bo Cong: #{e.class}: #{e.message}")
   end
   def onKeyDown(k,r,f,v); if k==VK_SHIFT; @flip=!@flip; elsif k==VK_TAB; CurvedBlock.show_settings; elsif k==VK_ESCAPE; reset_tool; end; v.invalidate; end
   def onCancel(r,v); reset_tool; v.invalidate; end
   def reset_tool; @state=0; @p1=@base=@cursor=nil; @height=CurvedBlock.value('height').to_f.mm; end
   def rect(a,b); x1,x2=[a.x,b.x].minmax; y1,y2=[a.y,b.y].minmax; [Geom::Point3d.new(x1,y1,a.z),Geom::Point3d.new(x2,y1,a.z),Geom::Point3d.new(x2,y2,a.z),Geom::Point3d.new(x1,y2,a.z)]; end
   def arc
    a=@base[3]; b=@base[2]; chord=(b.x-a.x).abs; r=[CurvedBlock.value('radius').to_f.mm,chord/2.0+0.1.mm].max
    sag=r-Math.sqrt([r*r-chord*chord/4.0,0.01].max); sag *= (@flip ? -1 : 1)
    cx=(a.x+b.x)/2.0; cy=(a.y+b.y)/2.0 + (@flip ? -1 : 1)*(r-sag)
    start=Math.atan2(a.y-cy,a.x-cx); finish=Math.atan2(b.y-cy,b.x-cx); finish+=2*Math::PI while finish<start
    n=[[CurvedBlock.value('segments').to_i,8].max,128].min
    (0..n).map{|i| t=start+(finish-start)*i.to_f/n; Geom::Point3d.new(cx+r*Math.cos(t),cy+r*Math.sin(t),a.z)}
   end
   def draw(v)
    return unless CurvedBlock.value('preview')!=false
    v.drawing_color=Sketchup::Color.new(40,160,255,190)
    if @state==1 && @cursor; pts=rect(@p1,@cursor); v.draw(GL_LINE_STRIP,pts+[pts[0]])
    elsif @state==2 && @base
     top=@base.map{|p|p.offset(Z_AXIS,@height)}; v.draw(GL_LINE_STRIP,@base+[@base[0]]); v.draw(GL_LINE_STRIP,top+[top[0]]); @base.each_with_index{|p,i|v.draw(GL_LINES,[p,top[i]])}; v.draw(GL_LINE_STRIP,arc)
    end
   rescue
   end
   def create_geometry
    m=Sketchup.active_model; x1,x2=[@base[0].x,@base[1].x].minmax; y1,y2=[@base[0].y,@base[3].y].minmax; z=@base[0].z; h=@height.abs
    raise 'Chiều cao phải lớn hơn 0' if h<1.mm
    pt=CurvedBlock.value('panel_thickness').to_f.mm; rt=CurvedBlock.value('rib_thickness').to_f.mm
    m.start_operation('Vẽ Cục Bo Cong',true); g=m.active_entities.add_group; g.name=CurvedBlock.value('name').to_s; g.layer=m.layers.add(CurvedBlock.value('tag').to_s); e=g.entities
    box(e,x1,y1,z,x2-x1,y2-y1,pt)
    # Tấm cong đứng theo cạnh sau, chia đoạn theo cung tròn.
    arc.each_cons(2){|p,q| n=Geom::Vector3d.new(0,@flip ? -pt : pt,0); prism(e,p,q,p.offset(n),q.offset(n),h)}
    # Các sườn đứng giao nhau bên trong footprint.
    [CurvedBlock.value('cross_ribs').to_i,1].max.times{|i| xx=x1+(x2-x1)*(i+1).to_f/([CurvedBlock.value('cross_ribs').to_i,1].max+1); box(e,xx-rt/2,y1,z+pt,rt,(y2-y1)*0.82,[h-pt,1.mm].max)}
    [CurvedBlock.value('long_ribs').to_i,1].max.times{|i| yy=y1+(y2-y1)*(i+1).to_f/([CurvedBlock.value('long_ribs').to_i,1].max+1); box(e,x1,yy-rt/2,z+pt,(x2-x1)*0.82,rt,[h-pt,1.mm].max)}
    g.set_attribute('TT_CurvedBlock','radius_mm',CurvedBlock.value('radius').to_f); g.set_attribute('TT_CurvedBlock','auto_notch',!!CurvedBlock.value('auto_notch')); g.set_attribute('TT_CurvedBlock','height_mm',h.to_mm)
    m.commit_operation; m.selection.clear; m.selection.add(g)
   rescue
    m.abort_operation if m; raise
   end
   def box(e,x,y,z,dx,dy,dz)
    return if dx<=0||dy<=0||dz<=0
    a=Geom::Point3d.new(x,y,z); b=Geom::Point3d.new(x+dx,y,z); c=Geom::Point3d.new(x+dx,y+dy,z); d=Geom::Point3d.new(x,y+dy,z); aa=a.offset(Z_AXIS,dz); bb=b.offset(Z_AXIS,dz); cc=c.offset(Z_AXIS,dz); dd=d.offset(Z_AXIS,dz)
    e.add_face(a,d,c,b); e.add_face(aa,bb,cc,dd); e.add_face(a,b,bb,aa); e.add_face(b,c,cc,bb); e.add_face(c,d,dd,cc); e.add_face(d,a,aa,dd)
   end
   def prism(e,p,q,p2,q2,h)
    a=p.offset(Z_AXIS,h); b=q.offset(Z_AXIS,h); c=q2.offset(Z_AXIS,h); d=p2.offset(Z_AXIS,h)
    e.add_face(p,q,b,a); e.add_face(p2,d,c,q2); e.add_face(p,p2,d,a); e.add_face(q,b,c,q2); e.add_face(a,b,c,d); e.add_face(p,q,q2,p2)
   end
  end
 end
end
