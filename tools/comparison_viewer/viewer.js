'use strict';
const $=id=>document.getElementById(id), all=q=>Array.from(document.querySelectorAll(q));
const sides=['A','B'], other=x=>x==='A'?'B':'A';
const stage=$('stage'), plane=$('plane'), narrow=matchMedia('(max-width:800px)');
const node=(tag,text,cl)=>{const x=document.createElement(tag);if(text!=null)x.textContent=text;if(cl)x.className=cl;return x};
const fmt=n=>n.toLocaleString('en-US',{useGrouping:'always'});
const clamp=(x,lo,hi)=>Math.max(lo,Math.min(x,hi));
const paths={
 folder:'M2 19V5h7l3 3h10v11z M2 11h20',help:'M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0M9 9a3 3 0 1 1 5 2l-2 2v1m0 3v.1',
 full:'M3 9V3h6 M15 3h6v6 M21 15v6h-6 M9 21H3v-6',menu:'M3 4H21V20H3Z M9 4V20',
 focus:'M2 12h5m10 0h5M12 2v5m0 10v5M20 12a8 8 0 1 1-16 0 8 8 0 1 1 16 0',
 play:'M6 4l13 8-13 8Z',pause:'M8 5v14m8-14v14',prev:'M5 5v14m13-14L8 12l10 7Z',next:'M19 5v14M6 5l10 7-10 7Z',
 flip:'M3 8h17l-4-4 M21 16H4l4 4'
};
function icon(k){
 const ns='http://www.w3.org/2000/svg',svg=document.createElementNS(ns,'svg'),p=document.createElementNS(ns,'path');
 svg.setAttribute('viewBox','0 0 24 24');svg.setAttribute('aria-hidden','true');
 p.setAttribute('d',paths[k]);svg.append(p);return svg
}
all('[data-icon]').forEach(x=>x.replaceWith(icon(x.dataset.icon)));
function buttons(selector,flag){
 for(const el of all(selector)){
  const on=!!flag(el);el.classList.toggle('active',on);el.setAttribute('aria-pressed',String(on))
 }
}
function check(doc){
 const valid=x=>{if(!x)throw Error('Check the catalog version, scenes and relative image paths.')};
 const local=s=>valid(typeof s==='string' && !/[:?#\\%<>\x00-\x1f]/.test(s) && !s.startsWith('/') && s.split('/').every(p=>p && p!=='.' && p!=='..'));
 const vec=(a,n)=>Array.isArray(a)&&a.length===n&&a.every(Number.isFinite);
 valid(doc.version===1 && vec(doc.size,2) && doc.size.every(n=>Number.isInteger(n)&&n>0) && Array.isArray(doc.scenes) && doc.scenes.length && doc.categories);
 const ids=new Set();
 for(const s of doc.scenes){
  valid(Object.hasOwn(doc.categories,s.cat)&&s.name&&s.id&&s.quality&&Array.isArray(s.variants)&&s.variants.length);
  const key=JSON.stringify([s.id,s.quality]);valid(!ids.has(key));ids.add(key);
  if(s.context)local(s.context);if(s.focus)valid(vec(s.focus,2));
  const nums=new Set();
  for(const v of s.variants){
   valid(typeof v.num==='string'&&v.label&&!nums.has(v.num)&&v.photo);nums.add(v.num);
   for(const src of [v.photo,v.clip].filter(Boolean)){
    local(src.prefix);
    valid(Number.isInteger(src.frames)&&src.frames>0&&vec(src.rect,4)&&src.rect[2]>0&&src.rect[3]>0);
    if(src.overlay?.path)local(src.overlay.path)
   }
  }
  if(s.comparisons!=null){
   valid(Array.isArray(s.comparisons));
   const keys=new Set(['all']);
   for(const g of s.comparisons){
    valid(typeof g.id==='string'&&g.label&&!keys.has(g.id)&&Array.isArray(g.items)&&g.items.length);
    valid(g.items.every(id=>nums.has(id))&&g.items.includes(g.start)&&(!g.anchor||nums.has(g.anchor)));
    keys.add(g.id)
   }
  }
 }
 return doc
}
let doc,scene,variants,mode,pair,show='B',hold=false,marks=false,frame=0,playing=false;
let autoRef=true,zoom=0,scale=1,center=[0,0],pointer=null,gen=0,timer,limit=1;
const visible=()=>hold?other(show):show;
const source=v=>mode==='clip'?v.clip:v.photo;
const available=(s,m)=>s.variants.filter(v=>m==='photo'||(m==='avg'?v.photo.mean:v.clip));
const nameOf=v=>v.num+' · '+v.label;
const full=([x,y,w,h])=>x===0&&y===0&&w===doc.size[0]&&h===doc.size[1];
const mobileFold=()=>{if(narrow.matches)$('main').classList.add('fold')};
const sceneChoice=(id,quality)=>doc.scenes.find(s=>s.id===id&&s.quality===quality)||doc.scenes.find(s=>s.id===id);
const keep=new Map();
function openList(data){
 doc=check(data);
 document.title=doc.title||'Comparison viewer';
 $('qualityName').textContent=doc.qualityLabel||'Quality';
 $('quality').setAttribute('aria-label',$('qualityName').textContent);
 $('mask').textContent=doc.overlayLabel||'Overlay';
 keep.clear();guided.clear();cache.clear();weight=0;
 $('brandName').textContent=doc.title||'Comparison viewer';
 $('tabs').replaceChildren();
 for(const [code,label] of Object.entries(doc.categories)){
  const first=doc.scenes.find(s=>s.cat===code);if(!first)continue;
  const b=node('button');b.dataset.cat=code;b.append(node('b',code),document.createTextNode(label));
  b.onclick=()=>{if(scene.cat!==code)openScene(keep.get(code)||first);mobileFold()};
  $('tabs').append(b)
 }
 const target=sceneChoice(location.hash.slice(1));openScene(target||doc.scenes[0]);mobileFold()
}
function openScene(s,retain=false){
 const prev=scene;scene=s;keep.set(s.cat,s);
 buttons('#tabs button',x=>x.dataset.cat===s.cat);
 const list=$('scene');list.replaceChildren();
 const seen=new Set(),groups=new Map();
 for(const row of doc.scenes.filter(v=>v.cat===s.cat)){
  if(seen.has(row.id))continue;seen.add(row.id);
  if(row.group&&!groups.has(row.group)){
   const g=node('optgroup');g.label=row.group;groups.set(row.group,g);list.append(g)
  }
  (groups.get(row.group)||list).append(new Option(row.name,row.id))
 }
 list.value=s.id;list.title=s.name;
 const q=$('quality'),qualities=doc.scenes.filter(v=>v.id===s.id);
 q.replaceChildren(...qualities.map(x=>new Option(x.quality,x.quality)));q.value=s.quality;
 q.parentElement.hidden=qualities.length===1;
 $('question').textContent=s.question||'What would you like to compare?';
 $('memo').textContent=s.note||'';$('memo').hidden=!s.note;
 const repeat=retain&&prev?.id===s.id,preferred=retain&&prev?.cat===s.cat&&available(s,mode).length?mode:(available(s,'avg').length?'avg':'photo');
 if(!repeat){autoRef=true;zoom=0;marks=false;show='B'}
 setMode(preferred,repeat,retain&&prev?.cat===s.cat);
}
// A guide defines a question, its candidates and optionally a fixed control.
const allView={id:'all',label:'All'};
let groups=[],view=allView,rows=[],guided=new Map();
const findNum=n=>variants.find(v=>v.num===n);
const control=v=>findNum(v?.reference)||variants[0];
const baseFor=v=>findNum(view.anchor)||control(v);
function compareList(){
 const views=(scene.comparisons||[]).filter(g=>g.items.some(findNum)&&(!g.anchor||findNum(g.anchor)));
 return [...views,allView]
}
function hint(){
 const text=autoRef?view.hint:'';
 const manual='A stays fixed as you browse B. Reset restores the suggested reference.';
 const fallback='Select a variant, then switch between A and B. You can also pin a different reference.';
 $('guidance').textContent=autoRef?text||fallback:manual;
 $('memo').hidden=!scene.note||scene.note===text;
 $('question').hidden=groups.length===1;
}
function referenceOptions(){
 const select=$('reference');
 select.replaceChildren();
 const sections=new Map();
 for(const v of variants){
  if(v.group&&!sections.has(v.group)){
   const g=node('optgroup');g.label=v.group;select.append(g);sections.set(v.group,g)
  }
  const option=new Option(nameOf(v),v.num);
  option.title=nameOf(v)+(v.desc?' · '+v.desc:'');
  (sections.get(v.group)||select).append(option)
 }
}
function drawOptions(){
 const list=$('list'),free=view.id==='all';list.replaceChildren();
 list.classList.toggle('grouped',free);
 let group=null;
 for(const v of rows){
  if(free&&v.group&&v.group!==group){group=v.group;list.append(node('h2',group))}
  const row=node('button');row.dataset.num=v.num;
  const details=node('span','','data');details.append(node('strong',v.label));
  if(v.desc&&(free||view.details||v.warning))details.append(node('small',v.desc));
  const h=source(v).overlay;
  if(h?.badge)details.append(node('em',h.badge));
  row.append(node('b',v.num),details,node('span','','pin'));
  row.onclick=()=>{choose(v);mobileFold();stage.focus({preventScroll:true})};
  list.append(row)
 }
 list.scrollTop=0
}
function pickGuide(g,old=null,preserve=false){
 view=g;
 rows=g===allView?variants:g.items.map(findNum).filter(Boolean);
 buttons('#views button',b=>b.dataset.view===view.id);
 const suggested=findNum((mode==='clip'&&scene.clipDefault)||scene.default);
 const b=[old&&findNum(old.B.num),findNum(g.start),suggested,rows[1],rows[0]].find(x=>x&&rows.includes(x));
 const fixed=preserve&&!autoRef&&old&&findNum(old.A.num);
 autoRef=!fixed;
 pair={A:fixed||baseFor(b),B:b};
 if(pair.A===pair.B){
  const next=rows.find(v=>v!==pair.A);
  if(next)pair.B=next;
  else if(variants.length>1){pair.A=variants.find(v=>v!==b);autoRef=false}
 }
 if(!preserve){hold=false;show='B'}
 if(!old&&!zoom)center=midpoint(source(pair.B).rect);
 drawOptions();changed(true)
}
function setMode(m,reuse=true,carry=false){
 const old=pair,previous=view;
 pause();mode=m;
 hold=false;marks=false;frame=0;
 variants=available(scene,mode);
 for(const btn of all('#modes button'))btn.hidden=!available(scene,btn.dataset.mode).length;
 $('modes').hidden=all('#modes button:not([hidden])').length<=1;
 buttons('#modes button',x=>x.dataset.mode===mode);
 $('transport').hidden=m!=='clip';
 groups=compareList();
 $('views').replaceChildren();$('views').hidden=groups.length<2;
 const family=scene.cat+'|'+(mode==='clip'?'clip':'photo');
 for(const g of groups){
  const b=node('button',g.label);b.dataset.view=g.id;b.title=g.hint||'Show all variants available for this format';
  b.onclick=()=>{
   if(g===view)return;
   guided.set(family,g.id);
   pickGuide(g,g===allView?pair:null,g===allView);
   stage.focus({preventScroll:true})
  };
  $('views').append(b)
 }
 const lookup=id=>groups.find(g=>g.id===id);
 const remembered=lookup(guided.get(family));
 const matching=(reuse||carry)&&lookup(previous.id);
 const next=matching||remembered||groups[0];
 const same=!!matching;
 const keepB=reuse&&(same||next===allView);
 if(!reuse)zoom=0;
 if(!keepB)show='B';
 referenceOptions();pickGuide(next,keepB?old:null,keepB)
}
function setReference(v){
 const old=pair.A;
 autoRef=!v;
 pair.A=v||baseFor(pair.B);
 if(pair.A===pair.B){
  const index=rows.indexOf(pair.B);
  pair.B=rows[(index+1)%rows.length]||old;
  if(pair.A===pair.B&&old!==pair.A){
   const keep={A:pair.A,B:old};autoRef=false;show='B';
   pickGuide(allView,keep,true);return
  }
  if(autoRef)pair.A=baseFor(pair.B)
 }
 hold=false;show='B';changed(false)
}
function choose(v){
 if(pair.A===v){display('A');return}
 if(pair.B===v){display('B');return}
 if(autoRef){
  const base=baseFor(v);
  if(base===v)autoRef=false;
  else pair.A=base
 }
 pair.B=v;show='B';hold=false;changed(false)
}
function changed(initial){
 limit=mode==='clip'?Math.min(...sides.map(x=>source(pair[x]).frames)):1;
 frame=Math.min(frame,limit-1);
 $('frame').max=limit-1;
 const a=pair.A;
 $('reference').value=a.num;
 $('reference').title=nameOf(a)+' · '+(a.desc||scene.name);
 $('refMeta').textContent=a.desc||'';$('refMeta').hidden=!a.desc;
 $('autoNote').hidden=!autoRef;$('resetRef').hidden=autoRef;
 $('count').textContent=rows.length;
 $('pinRef').disabled=rows.length<2;
 hint();
 for(const btn of all('[data-show]')){
  const side=btn.dataset.show,v=pair[side],wrap=btn.querySelector('span');
  wrap.replaceChildren(node('strong',nameOf(v)),node('small',v.desc||scene.name));
  btn.title=(side==='A'?'Show reference':'Show variant')+' · '+nameOf(v)+' · '+(v.desc||scene.name)
 }
 const list=all('#list button');
 list.forEach((el,i)=>{
  const v=rows[i];
  for(const side of sides)el.classList.toggle('chosen'+side,v===pair[side]);
  el.setAttribute('aria-pressed',String(pair.B===v));
  el.title=(v===a?'Show reference A':'Compare in B')+' · '+nameOf(v)+' · '+(v.desc||scene.name)
 });
 const active=list[rows.indexOf(pair.B)];
 if(active){
  const r=active.getBoundingClientRect(),l=$('list').getBoundingClientRect();
  const offset=view===allView?40:0;
  if($('list').scrollHeight===$('list').clientHeight&&!initial)active.scrollIntoView({block:'nearest'});
  else if(r.top<l.top+offset||r.bottom>l.bottom){
   const dest=initial?(r.bottom+r.top-l.bottom-l.top)/2:r.top<l.top+offset?r.top-l.top-offset:r.bottom-l.bottom;
   $('list').scrollTop+=dest
  }
 }
 render(true)
}
function step(n){
 const i=rows.indexOf(pair.B);
 for(let k=1;k<=rows.length;k++){
  const v=rows[(i+n*k+rows.length)%rows.length];
  if(v!==pair.A&&(!autoRef||baseFor(v)!==v)){choose(v);return}
 }
}
function display(side){hold=false;show=side;label();position()}
function label(){
 const side=visible(),v=pair[side],src=source(v),r=src.rect,h=src.overlay;
 document.body.dataset.view=side;
 $('sideTag').textContent=side;
 $('now').textContent=[nameOf(v),v.desc].filter(Boolean).join(' · ');
 const camera=v.warning?' · '+v.warning:'';
 $('where').textContent=scene.name+' · '+(doc.qualityLabel||'Quality')+' '+scene.quality+camera;
 const area=bounds(),mixed=r[2]!==area[2]||r[3]!==area[3];
 $('size').textContent=(mixed?'Overlap':full(r)?'Full':'Crop')+' · '+area[2]+' × '+area[3]+(mode==='avg'?' · Mean of '+src.frames:'');
 $('overlayTag').textContent=h?.summary||'';
 $('overlayTag').classList.toggle('danger',!!h?.warning);
 $('overlayTag').title=h?.detail||'';
 $('focus').hidden=!scene.focus;
 $('mask').hidden=!sides.some(x=>source(pair[x]).overlay);
 $('mask').disabled=!marks&&!sides.some(x=>source(pair[x]).overlay?.path);
 $('mask').setAttribute('aria-pressed',String(marks));
 $('context').hidden=!scene.context||full(area);
 buttons('[data-show]',b=>b.dataset.show===side);
 all('#list button').forEach((b,i)=>b.classList.toggle('visible',rows[i]===v));
}

// Both layers share world coordinates, even when only a crop was recorded.
const midpoint=([x,y,w,h])=>[x+w/2,y+h/2];
function bounds(){
 const a=source(pair.A).rect,b=source(pair.B).rect;
 const x=Math.max(a[0],b[0]),y=Math.max(a[1],b[1]);
 const w=Math.min(a[0]+a[2],b[0]+b[2])-x,h=Math.min(a[1]+a[3],b[1]+b[3])-y;
 return w>0&&h>0?[x,y,w,h]:source(pair[visible()]).rect
}
function position(){
 if(!scene||!pair)return;
 const W=stage.clientWidth,H=stage.clientHeight;if(!W||!H)return;
 const [x,y,w,h]=bounds(),dpr=window.devicePixelRatio||1;
 scale=zoom?zoom/dpr:Math.min(W/w,H/h);
 const dx=Math.min(W/scale,w)/2,dy=Math.min(H/scale,h)/2;
 center=[clamp(center[0],x+dx,x+w-dx),clamp(center[1],y+dy,y+h-dy)];
 const px=n=>Math.round(n*dpr)/dpr+'px';
 const left=(x-center[0])*scale+W/2,top=(y-center[1])*scale+H/2;
 plane.style.clipPath='inset('+[top,W-left-w*scale,H-top-h*scale,left].map(n=>px(Math.max(0,n))).join(' ')+')';
 plane.classList.toggle('sharp',zoom>=1||scale*dpr>=1);
 for(const layer of plane.children){
  const [u,v,r,t]=source(pair[layer.dataset.side]).rect;
  layer.hidden=layer.dataset.side!==visible();
  for(const img of layer.children){
   img.style.left=px((u-center[0])*scale+W/2);img.style.top=px((v-center[1])*scale+H/2);
   img.style.width=px(r*scale);img.style.height=px(t*scale);
   if(img.dataset.mask)img.hidden=!marks
  }
 }
 $('zoomActual').textContent=zoom?'':Math.round(scale*dpr*100)+' %';
 buttons('#zooms button',b=>+b.dataset.z===zoom)
}
function magnify(z,pivot){
 const old=scale;zoom=z;
 if(pivot&&z){const delta=1/old-(window.devicePixelRatio||1)/z;center=center.map((a,i)=>a+pivot[i]*delta)}
 position()
}
const cache=new Map();
let weight=0;
function imageAt(url,side,rect){
 const id=side+url;
 let entry=cache.get(id);
 if(entry){cache.delete(id);cache.set(id,entry);return entry.promise}
 const img=new Image();img.draggable=false;img.alt='';
 const promise=new Promise((resolve,reject)=>{
  img.onerror=()=>reject(Error(url));
  img.onload=async()=>{
   if(img.naturalWidth!==rect[2]||img.naturalHeight!==rect[3]){reject(Error(url+' · incorrect image dimensions'));return}
   try{await img.decode()}catch{reject(Error(url));return}
   resolve(img)
  };
  img.src=url
 });
 entry={promise,size:rect[2]*rect[3]*4};weight+=entry.size;cache.set(id,entry);
 while(weight>240*1024*1024&&cache.size>4){
  const first=cache.keys().next().value;weight-=cache.get(first).size;cache.delete(first)
 }
 return promise
}
function path(src,i){return src.prefix+(mode==='avg'?'avg':String(i).padStart(3,'0'))+'.png'}
async function layerAt(side,i){
 const src=source(pair[side]),box=node('div');box.dataset.side=side;
 const [photo,mask]=await Promise.all([imageAt(path(src,i),side,src.rect),src.overlay?.path?imageAt(src.overlay.path,side,src.rect):null]);
 return ()=>{box.append(photo);if(mask){mask.dataset.mask='1';box.append(mask)}return box}
}
function reportError(message){
 $('status').classList.add('failed');$('status').textContent=message
}
async function render(clear=false){
 clearTimeout(timer);
 const id=++gen,i=frame,start=performance.now();
 if(clear){plane.replaceChildren();label();position()}
 $('status').classList.remove('failed');$('status').textContent=plane.childElementCount?'':'Loading…';
 try{
  const layers=await Promise.all(sides.map(side=>layerAt(side,i)));
  if(id!==gen)return;
  plane.replaceChildren(...layers.map(fn=>fn()));
  $('frame').value=i;$('time').textContent=String(i+1).padStart(2,'0')+' / '+limit;
  position();$('status').textContent='';
  if(playing){
   const next=(i+1)%limit;
   for(const side of sides){
    const src=source(pair[side]);imageAt(path(src,next),side,src.rect).catch(()=>{})
   }
   timer=setTimeout(()=>{if(playing&&gen===id){frame=next;render()}},Math.max(1,1000/Number($('fps').value)-(performance.now()-start)))
  }
 }catch(e){
  if(id!==gen)return;
  pause();plane.replaceChildren();
  reportError('Unable to show '+e.message+'. Check the image folder or choose another variant.')
 }
}
function pause(){
 playing=false;clearTimeout(timer);$('play').replaceChildren(icon('play'));$('play').setAttribute('aria-label','Play')
}
function togglePlay(){
 if(mode!=='clip')return;
 if(playing){pause();return}
 playing=true;$('play').replaceChildren(icon('pause'));$('play').setAttribute('aria-label','Pause');render()
}
function moveFrame(delta){
 if(mode!=='clip')return;
 pause();frame=(frame+delta+limit)%limit;render()
}
function toggleMask(){if(!$('mask').disabled&&!$('mask').hidden){marks=!marks;label();position()}}
function fold(){ $('main').classList.toggle('fold');stage.focus({preventScroll:true}) }
function fullscreen(){
 const p=document.fullscreenElement?document.exitFullscreen():document.documentElement.requestFullscreen();
 p.catch(()=>reportError('Full screen is unavailable. Try F11 in your browser.'))
}
$('play').onclick=togglePlay;$('next').onclick=()=>moveFrame(1);$('prev').onclick=()=>moveFrame(-1);
$('frame').oninput=e=>{pause();frame=Number(e.target.value);render()};
$('fps').onchange=e=>e.target.blur();
$('quality').onchange=e=>{openScene(sceneChoice(scene.id,e.target.value),true);e.target.blur()};
$('scene').onchange=e=>{openScene(sceneChoice(e.target.value,scene.quality),true);e.target.blur();mobileFold()};
$('focus').onclick=()=>{center=scene.focus.slice();magnify(2)};
$('mask').onclick=toggleMask;$('full').onclick=fullscreen;$('menu').onclick=fold;$('sideClose').onclick=fold;
$('flip').onclick=()=>display(other(show));
$('help').onclick=()=>{pause();$('helpDialog').showModal()};
$('context').onclick=()=>{
 pause();
 const [x,y,w,h]=bounds();
 $('contextLabel').textContent=scene.name+' · Full reference';
 $('wide').src=scene.context;
 Object.assign($('zone').style,{left:x*100/doc.size[0]+'%',top:y*100/doc.size[1]+'%',width:w*100/doc.size[0]+'%',height:h*100/doc.size[1]+'%'});
 $('contextDialog').showModal()
};
for(const el of all('[data-close]'))el.onclick=()=>el.closest('dialog').close();
for(const el of all('[data-show]'))el.onclick=()=>display(el.dataset.show);
$('reference').onchange=e=>{setReference(findNum(e.target.value));e.target.blur()};
$('resetRef').onclick=()=>setReference(null);
$('pinRef').onclick=()=>setReference(pair.B);
for(const el of all('[data-z]'))el.onclick=()=>magnify(+el.dataset.z);
for(const el of all('[data-mode]'))el.onclick=()=>{if(mode!==el.dataset.mode)setMode(el.dataset.mode)};
stage.addEventListener('wheel',e=>{
 e.preventDefault();const p=stage.getBoundingClientRect();
 const levels=[0,1,2,4],z=levels[clamp(levels.indexOf(zoom)+(e.deltaY>0?-1:1),0,3)];
 magnify(z,[e.clientX-p.left-p.width/2,e.clientY-p.top-p.height/2])
},{passive:false});
stage.onpointerdown=e=>{
 if(e.button||pointer)return;
 stage.setPointerCapture(e.pointerId);stage.focus({preventScroll:true});
 pointer={id:e.pointerId,x:e.clientX,y:e.clientY,origin:center.slice(),drag:false};
 hold=true;label();position()
};
stage.onpointermove=e=>{
 const p=pointer;if(!p||e.pointerId!==p.id)return;
 const x=e.clientX-p.x,y=e.clientY-p.y;
 if(!p.drag&&Math.hypot(x,y)<4)return;
 if(!p.drag){p.drag=true;hold=false;label();stage.classList.add('moving')}
 center=[p.origin[0]-x/scale,p.origin[1]-y/scale];position()
};
function release(){
 if(!pointer)return;
 pointer=null;stage.classList.remove('moving');hold=false;label();position()
}
stage.onlostpointercapture=stage.onpointerup=stage.onpointercancel=release;
window.addEventListener('blur',release);
window.addEventListener('resize',position);
new ResizeObserver(position).observe(stage);
document.addEventListener('visibilitychange',()=>{if(document.hidden)pause()});
document.addEventListener('keydown',e=>{
 if(e.altKey||e.ctrlKey||e.metaKey||document.querySelector('dialog[open]'))return;
 const k=e.key.toLowerCase();
 if(e.target.matches('select,input[type=file]')||e.target.matches('input[type=range]')&&k.startsWith('arrow'))return;
 const action={
  ' ':()=>display(other(show)),a:()=>display('A'),b:()=>display('B'),arrowleft:()=>step(-1),arrowup:()=>step(-1),
  arrowright:()=>step(1),arrowdown:()=>step(1),'0':()=>magnify(0),'1':()=>magnify(1),'2':()=>magnify(2),'4':()=>magnify(4),
  k:togglePlay,',':()=>moveFrame(-1),'.':()=>moveFrame(1),h:toggleMask,f:fullscreen,d:()=>{if(scene.focus)$('focus').click()},
  '?':()=>$('help').click(),tab:e.target===stage&&!e.shiftKey?fold:null
 }[k];
 if(action){e.preventDefault();if(!e.repeat||k.startsWith('arrow')||k===','||k==='.')action()}
});
async function loadFile(f){
 if(!f)return;
 try{openList(JSON.parse((await f.text()).replace(/^\uFEFF/,'')))}
 catch(e){$('fileError').textContent='Check the new JSON file. Your previous list is still open. '+e.message;$('errorDialog').showModal()}
}
$('import').onclick=()=>{pause();$('file').click()};
$('file').onchange=e=>{loadFile(e.target.files[0]);e.target.value=''};
window.ondragover=e=>e.preventDefault();
window.ondrop=e=>{e.preventDefault();loadFile(e.dataTransfer.files[0])};
window.onhashchange=()=>{const s=sceneChoice(location.hash.slice(1));if(s)openScene(s)};
openList(JSON.parse($('data').textContent));

