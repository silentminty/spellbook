// Makes land.json, the simplified coastlines and borders Atlas draws its globe with. See README.md.
const fs = require('fs'), path = require('path'), tj = require('topojson-client');
const atlas = (n) => JSON.parse(fs.readFileSync(require.resolve('world-atlas/' + n)));
const W = atlas('countries-50m.json');
const L = atlas('land-50m.json');
const Q=20; // 1/20 degree
function dp(p,tol){const keep=new Uint8Array(p.length);keep[0]=keep[p.length-1]=1;const st=[[0,p.length-1]];
 while(st.length){const[a,b]=st.pop();let m=0,k=-1;const[x1,y1]=p[a],[x2,y2]=p[b],dx=x2-x1,dy=y2-y1,l=Math.hypot(dx,dy);
  for(let i=a+1;i<b;i++){const cs=Math.cos(p[i][1]*Math.PI/180);const d=(l<1e-9?Math.hypot(p[i][0]-x1,p[i][1]-y1):Math.abs(dy*p[i][0]-dx*p[i][1]+x2*y1-y2*x1)/l)*Math.max(.35,cs);if(d>m){m=d;k=i}}
  if(m>tol){keep[k]=1;st.push([a,k],[k,b])}}return p.filter((_,i)=>keep[i])}
const area=r=>{let s=0;for(let i=0;i<r.length-1;i++)s+=r[i][0]*r[i+1][1]-r[i+1][0]*r[i][1];return Math.abs(s/2)};
const enc=r=>{let px=0,py=0;const o=[];for(const[x,y]of r){const X=Math.round(x*Q),Y=Math.round(y*Q);if(o.length&&X===px&&Y===py)continue;o.push(X-px,Y-py);px=X;py=Y}return o.join(',').replace(/,-/g,'-')};
const land=tj.feature(L,L.objects.land);const rings=[];
for(const f of land.features||[land]){const g=f.geometry;const ps=g.type==='Polygon'?[g.coordinates]:g.coordinates;for(const p of ps)p.forEach((r,i)=>{const a=area(r);if(a>(i?.8:.06)){const big=a>40;const q=dp(r.length>3&&r[0][0]===r[r.length-1][0]&&r[0][1]===r[r.length-1][1]?[...r.slice(0,r.length>>1)]:r,.07);const q2=dp(r.slice((r.length>>1)-1),.07);rings.push([...q,...q2])}})}
const mesh=tj.mesh(W,W.objects.countries,(a,b)=>a!==b);const bor=mesh.coordinates.map(l=>dp(l,.09)).filter(l=>l.length>1);
const o={land:rings.map(enc).join(';'),bor:bor.map(enc).join(';')};
console.log(rings.length,rings.reduce((s,r)=>s+r.length,0),o.land.length,bor.length,o.bor.length);
fs.writeFileSync(path.join(__dirname, 'land.json'),JSON.stringify(o));
