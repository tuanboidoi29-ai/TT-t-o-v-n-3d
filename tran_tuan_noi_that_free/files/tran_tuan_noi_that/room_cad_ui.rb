# encoding: UTF-8
module TranTuanNoiThat
  module RoomCADUI
    def self.html
      <<'TT_ROOM_CAD_HTML'
<!doctype html><html lang="vi"><meta charset="utf-8"><title>TT ROOM CAD</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#07182d;color:#f5f9ff;font:14px Arial,sans-serif}header{padding:16px 20px;background:#0d4e91}h1{font-size:21px;margin:0 0 5px}main{display:grid;grid-template-columns:280px 1fr;gap:14px;padding:14px}section{background:#0b2949;border:1px solid #28649a;border-radius:8px;padding:13px;margin-bottom:12px}label{display:block;margin:9px 0 4px;color:#d7eaff}input,select{width:100%;padding:8px;background:#061c35;color:white;border:1px solid #397db7;border-radius:5px}button{background:#1477d4;color:white;border:1px solid #6bb8ff;border-radius:6px;padding:9px 12px;margin:3px;cursor:pointer;font-weight:600}button.alt{background:#153d64}#plan{width:100%;height:590px;background:#f7fbff;border-radius:5px;touch-action:none}.hint{color:#b7d7f4;line-height:1.5;font-size:12px}#status{padding:10px 15px;background:#12395e;color:#fff;min-height:38px} .row{display:grid;grid-template-columns:1fr 1fr;gap:8px}
</style>
<header><h1>TT ROOM CAD — THIẾT KẾ MẶT BẰNG PHÒNG</h1><div class="hint">Vẽ mặt bằng 2D theo mm · chia phòng · dựng tường 3D trong SketchUp</div></header>
<div id="status">Chọn chế độ, vẽ trên vùng trắng. Lưới quy đổi 1 ô lớn = 500 mm.</div>
<main><div>
<section><b>1. Chế độ vẽ</b><button onclick="setMode('room')">Vẽ phòng chữ nhật</button><button class="alt" onclick="setMode('line')">Vẽ vách ngăn</button><button class="alt" onclick="undo()">Hoàn tác nét</button><button class="alt" onclick="clearAll()">Xóa mặt bằng</button>
<p class="hint">Cách A: vẽ khung nhà tổng thể rồi thêm các vách ngăn. Cách B: vẽ từng phòng riêng rồi ghép thành mặt bằng. Đường trùng nhau được gộp để tránh tạo hai lần.</p></section>
<section><b>2. Thông số tường</b><div class="row"><div><label>Dày tường (mm)</label><input id="thickness" type="number" value="110" min="50" max="500"></div><div><label>Cao tường (mm)</label><input id="height" type="number" value="2800" min="100" max="10000"></div></div><label>Cao độ chân tường (mm)</label><input id="base" type="number" value="0"><label>Tên phòng / vách kế tiếp</label><input id="name" type="text" value="Phòng khách" maxlength="60"><label><input id="ortho" type="checkbox" checked style="width:auto"> Khóa ngang/dọc</label></section>
<section><b>3. Dựng vào SketchUp</b><button onclick="sendPlan()">TẠO TƯỜNG 3D</button><p class="hint">Tạo một Group riêng, không sửa CAD hoặc hình học có sẵn. Một lần Ctrl+Z để hoàn tác toàn bộ. Các đoạn tường là khối riêng trong Group.</p></section>
<section><b>Thống kê</b><div id="stats" class="hint">0 phòng · 0 vách</div></section>
</div><div><section><b>Mặt bằng 2D</b><svg id="plan" viewBox="0 0 10000 7000" xmlns="http://www.w3.org/2000/svg"></svg><p class="hint">Click điểm đầu và điểm cuối. Vẽ phòng: hai góc đối diện. Vẽ vách: hai đầu tim vách. Dùng chuột phải kéo để di chuyển; lăn chuột để zoom. Bản đầu hỗ trợ hình chữ nhật và vách thẳng ngang/dọc.</p></section></div></main>
<script>
const svg=document.getElementById('plan');let mode='room',first=null,rooms=[],lines=[],scale=1,offsetX=0,offsetY=0,pan=null;
function setMode(m){mode=m;first=null;setStatus(m==='room'?'Chế độ vẽ phòng: click hai góc đối diện.':'Chế độ vẽ vách: click hai đầu tim vách.');}
function setStatus(s){document.getElementById('status').textContent=s;}
function point(e){const p=svg.createSVGPoint();p.x=e.clientX;p.y=e.clientY;const q=p.matrixTransform(svg.getScreenCTM().inverse());let x=Math.round(q.x/50)*50,y=Math.round(q.y/50)*50;return [x,y];}
function ortho(a,b){if(!document.getElementById('ortho').checked)return b;return Math.abs(b[0]-a[0])>=Math.abs(b[1]-a[1])?[b[0],a[1]]:[a[0],b[1]];}
function render(){svg.textContent='';for(let x=0;x<=10000;x+=500){const l=document.createElementNS(svg.namespaceURI,'line');l.setAttribute('x1',x);l.setAttribute('x2',x);l.setAttribute('y1',0);l.setAttribute('y2',7000);l.setAttribute('stroke','#dce7ef');l.setAttribute('stroke-width',x%1000===0?12:5);svg.appendChild(l);}for(let y=0;y<=7000;y+=500){const l=document.createElementNS(svg.namespaceURI,'line');l.setAttribute('x1',0);l.setAttribute('x2',10000);l.setAttribute('y1',y);l.setAttribute('y2',y);l.setAttribute('stroke','#dce7ef');l.setAttribute('stroke-width',y%1000===0?12:5);svg.appendChild(l);}
rooms.forEach((r,i)=>{const rect=document.createElementNS(svg.namespaceURI,'rect');rect.setAttribute('x',Math.min(r.x1,r.x2));rect.setAttribute('y',Math.min(r.y1,r.y2));rect.setAttribute('width',Math.abs(r.x2-r.x1));rect.setAttribute('height',Math.abs(r.y2-r.y1));rect.setAttribute('fill','#cfe6f8');rect.setAttribute('fill-opacity','.35');rect.setAttribute('stroke','#1266a8');rect.setAttribute('stroke-width',24);svg.appendChild(rect);const t=document.createElementNS(svg.namespaceURI,'text');t.setAttribute('x',(r.x1+r.x2)/2);t.setAttribute('y',(r.y1+r.y2)/2);t.setAttribute('text-anchor','middle');t.setAttribute('font-size',130);t.setAttribute('fill','#174e79');t.textContent=r.name||('Phòng '+(i+1));svg.appendChild(t);});
lines.forEach(l=>{const el=document.createElementNS(svg.namespaceURI,'line');el.setAttribute('x1',l.a[0]);el.setAttribute('y1',l.a[1]);el.setAttribute('x2',l.b[0]);el.setAttribute('y2',l.b[1]);el.setAttribute('stroke','#d36a21');el.setAttribute('stroke-width',26);el.setAttribute('stroke-linecap','square');svg.appendChild(el);});
document.getElementById('stats').textContent=rooms.length+' phòng · '+lines.length+' vách ngăn';}
svg.addEventListener('click',e=>{if(pan)return;let p=point(e);if(!first){first=p;setStatus('Đã chọn góc đầu. Click điểm đối diện để hoàn tất.');return;}let a=first,b=mode==='room'?p:ortho(first,p);first=null;if(Math.hypot(b[0]-a[0],b[1]-a[1])<100){setStatus('Đoạn quá ngắn; hãy chọn khoảng cách lớn hơn 100 mm.');return;}const name=document.getElementById('name').value.trim();if(mode==='room'){rooms.push({x1:a[0],y1:a[1],x2:b[0],y2:b[1],name:name||('Phòng '+(rooms.length+1))});}else{lines.push({a:a,b:b,name:name});}render();setStatus('Đã thêm '+(mode==='room'?'phòng':'vách')+'. Có thể tiếp tục vẽ.');});
function undo(){if(lines.length)lines.pop();else if(rooms.length)rooms.pop();render();setStatus('Đã hoàn tác nét cuối.');}
function clearAll(){rooms=[];lines=[];first=null;render();setStatus('Đã xóa dữ liệu vẽ trên bảng.');}
function sendPlan(){if(!rooms.length&&!lines.length){setStatus('Vẽ ít nhất một phòng hoặc vách trước.');return;}const payload={rooms:rooms,lines:lines,thickness:document.getElementById('thickness').value,height:document.getElementById('height').value,base:document.getElementById('base').value};if(window.sketchup&&window.sketchup.create_plan)window.sketchup.create_plan(JSON.stringify(payload));}
svg.addEventListener('contextmenu',e=>e.preventDefault());svg.addEventListener('pointerdown',e=>{if(e.button===2){pan={x:e.clientX,y:e.clientY};svg.setPointerCapture(e.pointerId);}});svg.addEventListener('pointermove',e=>{if(!pan)return;const vb=svg.viewBox.baseVal,m=svg.getScreenCTM();vb.x-=(e.clientX-pan.x)/m.a;vb.y-=(e.clientY-pan.y)/m.d;pan={x:e.clientX,y:e.clientY};});svg.addEventListener('pointerup',()=>pan=null);svg.addEventListener('wheel',e=>{e.preventDefault();const vb=svg.viewBox.baseVal,f=e.deltaY>0?1.12:.89;if(vb.width*f<1000||vb.width*f>50000)return;const p=point(e);vb.x=p[0]-(p[0]-vb.x)*f;vb.y=p[1]-(p[1]-vb.y)*f;vb.width*=f;vb.height*=f;},{passive:false});render();
</script></html>
TT_ROOM_CAD_HTML
    end
  end
end
