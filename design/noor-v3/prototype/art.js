// Drawn stand-ins for covers and photos. The project on GitHub is public, so
// it holds no real covers or photos of singers. Same name, same picture.
{
const PAL=[['#D1495B','#EDAE49','#00798C','#30638E','#F4E9CD'],['#F26419','#F6AE2D','#2F4858','#33658A','#CFE3EA'],['#5F0F40','#9A031E','#FB8B24','#E36414','#F6E7CB'],['#264653','#2A9D8F','#E9C46A','#E76F51','#F6EAD7'],['#3D348B','#7678ED','#F7B801','#F35B04','#EFEAFB'],['#1B4332','#40916C','#95D5B2','#FFB703','#EDF6E5'],['#22223B','#4A4E69','#C9ADA7','#D98C5F','#F2E9E4'],['#355070','#6D597A','#B56576','#EAAC8B','#F7E3D4']];
const seed=t=>{let h=2166136261;for(const c of t)h=Math.imul(h^c.charCodeAt(0),16777619);return ()=>{h=Math.imul(h^(h>>>15),2246822507);h=Math.imul(h^(h>>>13),3266489909);return ((h^=h>>>16)>>>0)/4294967296}};
const circle=(x,y,r,f,o='')=>`<circle cx="${x}" cy="${y}" r="${r}" fill="${f}" ${o}/>`;
const hill=(y,a,f)=>`<path d="M-10 ${y}C60 ${y-a} 110 ${y+a} 170 ${y}S270 ${y-a} 310 ${y}V310H-10Z" fill="${f}"/>`;
const SCENES=[
 ([a,b,c,d,e],n)=>`<rect width="300" height="300" fill="${e}"/>${circle(90+n*110,112,58,b)}${hill(186,26,c)}${hill(218,20,d)}${hill(254,16,a)}`,
 ([a,b,c,d,e],n)=>`<rect width="300" height="300" fill="${a}"/>${[230,180,130,80,34].map((r,i)=>circle(n<.5?40:260,262,r,[b,c,d,e,a][i])).join('')}`,
 ([a,b,c,d,e],n)=>`<rect width="300" height="300" fill="${c}"/>${[0,1,2,3,4,5,6,7].map(i=>`<ellipse cx="150" cy="88" rx="30" ry="66" fill="${i%2?b:e}" transform="rotate(${i*45+n*40} 150 150)"/>`).join('')}${circle(150,150,34,d)}`,
 ([a,b,c,d,e],n)=>`<rect width="300" height="300" fill="${d}"/>${[0,1,2,3].map(i=>`<path d="M${70+i*22} 300V${150+i*14}a${80-i*22} ${80-i*22} 0 0 1 ${160-i*44} 0V300Z" fill="${[a,b,e,c][i]}"/>`).join('')}${circle(60+n*180,58,20,e)}`,
 ([a,b,c,d,e],n)=>`<rect width="300" height="300" fill="${b}"/><g transform="rotate(${n<.5?-28:28} 150 150)">${[0,1,2,3,4,5].map(i=>`<rect x="-80" y="${i*62-24}" width="460" height="31" fill="${i%2?a:c}"/>`).join('')}</g>${circle(150,150,64,e)}${circle(150,150,20,d)}`,
 ([a,b,c,d,e],n)=>`<rect width="300" height="300" fill="${e}"/>${circle(112,128,78,b,'opacity=".92"')}${circle(188,128,78,c,'opacity=".86"')}${circle(150,192,78,n<.5?d:a,'opacity=".86"')}`,
 ([a,b,c,d,e],n)=>`<rect width="300" height="300" fill="${a}"/>${[0,1,2,3,4,5,6].map(i=>`<path d="M-10 ${50+i*36}q40 ${-34-n*16} 80 0t80 0t80 0t80 0" fill="none" stroke="${[b,c,d,e][i%4]}" stroke-width="13" stroke-linecap="round"/>`).join('')}`];
// A person, without a face: hair, neck, shoulders
const person=(p,n,m)=>{const [a,b,c,d,e]=p,skin=['#8D5B3E','#A9714B','#C08A62','#D6A47C'][Math.floor(n*4)],hair=['#1D1A1A','#2B211C','#3A2A22'][Math.floor(m*3)],long=m>.62,cap=m<.2;
 return `<rect width="300" height="300" fill="${n<.5?c:b}"/>${circle(150,150,118,n<.5?e:d,'opacity=".55"')}${long?`<path d="M84 128a66 66 0 0 1 132 0v104H84Z" fill="${hair}"/>`:''}<path d="M34 310c6-66 58-86 116-86s110 20 116 86Z" fill="${a}"/><path d="M126 176h48v44c0 16-48 16-48 0Z" fill="${skin}"/><path d="M126 196c16 14 32 14 48 0v10c-14 16-34 16-48 0Z" opacity=".25"/><ellipse cx="150" cy="136" rx="46" ry="56" fill="${skin}"/>${cap?`<path d="M100 122a50 56 0 0 1 100 0l22 8-122 4Z" fill="${a}"/>`:`<path d="M102 134c-8-46 18-68 50-68s54 22 46 66c-8-24-22-32-44-32s-44 8-52 34Z" fill="${hair}"/>`}`};
const done={};
window.NOOR_ART=path=>{if(!/^im\//.test(path)||/buds_/.test(path))return path;const id=path.replace(/^im\//,'').replace(/(-g)?(-full)?(-\d+)?\.jpg$/,'');if(done[id])return done[id];
 const r=seed(id),p=PAL[Math.floor(r()*PAL.length)],k=Math.floor(r()*SCENES.length),n=r(),m=r();
 return done[id]='data:image/svg+xml,'+encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 300" width="600" height="600">${id.startsWith('a-')?person(p,n,m):SCENES[k](p,n)}</svg>`)};
}
