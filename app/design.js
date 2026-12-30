"use strict";
/* The look of the platform, taken from the demo: header, menu, dashboard banner, portraits and photos.
   Loaded after app.js and before portals.js. The colour of each portal comes from css/shared.css, through data-r. */

/* ---------- Icons, photos and portraits ---------- */
const ic=n=>{const t=document.createElement("template");/* Only the fixed drawings from icons.js, never anything a person typed */
 t.innerHTML=`<svg class="i" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${Object.hasOwn(ICONS,n)?ICONS[n]:""}</svg>`;return t.content.firstChild};
const art=(k,cls="")=>el("img",{class:"art "+cls,src:`../assets/images/${k}.webp`,alt:"",loading:"lazy"});
const LOOK={principal:["office","layout-dashboard","The whole school on one page, and what needs you today."],teacher:["door","clipboard-check","Take the register, enter marks and set homework."],parent:["family","heart-handshake","Follow each child and report an absence."],learner:["lab","graduation-cap","My marks, my homework and what comes after school."],
 coach:["team","trophy","See who is coming to practice, tick them off and add the score."],adviser:["adviser","compass","Answer questions from learners and parents."],district:["district","landmark","Find a problem, give it to someone and see if it worked."],admin:["v_ops","server","Look after the schools on the platform."]};
/* Invented people, made with AI. Shown only in the test system, so a real person never gets someone else's face */
const FACES={"Lerato Mokoena":"L1","Sipho Zulu":"L2","Ayanda Khoza":"L3","Kagiso Molefe":"L4","Chloé Fortuin":"L5","Johan Botha":"L6","Priya Govender":"L7","Musa Mthembu":"L8","Thabo Mokoena":"L9","Naledi Sithole":"L10","Bongani Cele":"L11","Amahle Dube":"L12","Ruan Pretorius":"L13","Fatima Essop":"L14","Lwazi Ngcobo":"L15","Mei Chen":"L16","Lindiwe Mokoena":"L17","Themba Nkosi":"L18","Emma Naidoo":"L19","Sibusiso Shezi":"L20","Nomvula Radebe":"L21","Daniel Smit":"L22","Zinhle Mbatha":"L23","Aiden Jacobs":"L24",
 "Mrs Naidoo":"head","Mr Dlamini":"s_dl","Nomsa Mokoena":"parent","Ms Adams":"s_ad","Mr Mabuza":"s_ca","Mr Khumalo":"o_director","Mr Nkosi":"u_ad"};
/* Who a visitor pretends to be */
const PRETEND={principal:"Mrs Naidoo",teacher:"Mr Dlamini",parent:"Nomsa Mokoena",coach:"Ms Adams",adviser:"Mr Mabuza",district:"Mr Khumalo",admin:"Mr Nkosi"};
const pic=(name,cls="")=>{const f=CONFIG.test&&Object.hasOwn(FACES,name)?FACES[name]:"";
 return el("span",{class:"pic "+cls,"aria-hidden":"true"},f?el("img",{src:`../assets/images/${f}.webp`,alt:""}):el("b",{},(name.match(/(?<![\p{L}'’])\p{L}/gu)||["?"]).filter((_,i,a)=>i===0||i===a.length-1).join("").toUpperCase()))};
const myName=()=>user?.is_anonymous?PRETEND[role]||(kids[0]?full(kids[0]):"Visitor"):fullName||(role==="learner"&&kids[0]?full(kids[0]):"");
const greet=()=>{const h=+new Intl.DateTimeFormat("en-GB",{timeZone:"Africa/Johannesburg",hour:"2-digit",hour12:false}).format(new Date());return`Good ${h<12?"morning":h<17?"afternoon":"evening"}${myName()?", "+myName():""}`};

/* ---------- Dashboard parts ---------- */
const band=(name,title,sub,...more)=>el("div",{class:"band"},el("div",{},pic(name,"x"),el("div",{class:"grow"},el("h1",{},title),el("p",{},sub),more)),el("div",{class:"sceneb"},art(role==="learner"&&kids.some(k=>(kidClass(k)?.classes?.grade??0)>=11)?"matric":LOOK[role][0])));
/* A number that opens the page behind it. to is a page, or something to do */
const tile=(v,label,to,hint,hot)=>{const inside=[el("b",{},v),el("span",{},label)],cls="stat"+(hot?" hot":""),can=typeof to==="function"||pages().some(p=>p[0]===to);
 return can?el("button",{class:cls,type:"button",onclick:typeof to==="function"?to:()=>nav(role,to)},inside,el("i",{},hint)):el("div",{class:cls},inside)};
const quick=(...items)=>{const on=items.filter(([p])=>pages().some(x=>x[0]===p));return on.length?el("div",{class:"quick"},on.map(([p,t])=>el("button",{type:"button",onclick:()=>nav(role,p)},ic(ICON[p]),t))):null};
const jump=id=>()=>document.getElementById(id)?.scrollIntoView({block:"start"});
/* A bar from 0 to 100. The width is set by script because the page allows no inline styles */
const bar=(label,v,low,goal)=>{const i=el("i",{class:v!=null&&v<low?"o":""});i.style.width=Math.max(0,Math.min(100,v??0))+"%";const mark=goal?el("u",{title:`Goal ${goal}%`}):null;if(mark)mark.style.left=goal+"%";return el("div",{class:"brow"},el("span",{},label),el("span",{class:"trk"},i,mark),el("b",{},pct(v)))};
const strip=k=>el("div",{class:"strip"},art(k,"at-"+k));
const person=(name,main,sub,...right)=>{const l=line(main,sub,...right);l.prepend(pic(name));return l};
const checkIn=h=>panel("Learners to check in with",h.learners.length?[h.learners.map(l=>person(l.name,l.name,[`Grade ${l.class}`,l.attendance!=null&&l.attendance<RULES.att?`at school ${l.attendance}% of the last 30 days`:"",l.average!=null&&l.average<RULES.avg?`average ${l.average}%`:""].filter(Boolean).join(", "))),h.count>h.learners.length?el("p",{class:"soft small mt"},`The ${h.learners.length} who may need it most, of ${h.count}.`):null]:none("Nobody stands out right now."));

/* ---------- Header ---------- */
const ICON={scores:"trophy",school:"layout-dashboard",home:"layout-dashboard",family:"layout-dashboard",teams:"layout-dashboard",guidance:"layout-dashboard",district:"layout-dashboard",admin:"layout-dashboard",learners:"users",classes:"school",staff:"id-card",register:"clipboard-check",marks:"notebook-pen",homework:"list-checks",timetable:"calendar-days",notices:"megaphone",career:"message-circle",profile:"user",results:"chart-column",history:"history",activities:"trophy",attendance:"calendar-check",documents:"folder-lock",books:"book-open",goals:"target",careers:"compass",cv:"id-card",help:"heart-handshake",apply:"graduation-cap",records:"folder-lock",plans:"notebook-pen",photo:"camera",reports:"file-text",report:"file-text",export:"upload",insights:"chart-pie",support:"heart-handshake",extramurals:"trophy",merits:"medal",inbox:"message-circle",concerns:"message-circle",slips:"signature",privacy:"shield-check",registers:"clipboard-check",subjects:"chart-column",matric:"graduation-cap",sport:"trophy",safety:"shield-alert",enrol:"school",nextyear:"school",vault:"folder-lock",fees:"wallet",account:"wallet",cover:"user-check",coverage:"notebook-pen",cpd:"award",engage:"users",infra:"wrench",assets:"package",meals:"utensils",res:"truck",fromdistrict:"landmark",circulars:"megaphone",schoolreport:"file-down",access:"shield-check",interventions:"target",warnings:"triangle-alert",visits:"car",schools:"school",academic:"chart-column",educators:"users",movement:"arrow-left-right",buildings:"wrench",deliveries:"truck",referred:"heart-handshake",compliance:"list-checks",dreport:"file-down",officials:"shield-check",meetings:"calendar-days",alerts:"bell",monitor:"activity",inst:"school",tickets:"life-buoy",ann:"megaphone",users:"users",perms:"key-round",audit:"shield-check",quality:"database",integ:"plug",config:"settings",aprivacy:"folder-lock",advised:"users"};
/* The headings in the menu of Umkhondo Admin */
const AG={admin:"Platform",monitor:"Platform",inst:"Schools and people",tickets:"Schools and people",ann:"Schools and people",users:"Accounts and security",perms:"Accounts and security",audit:"Accounts and security"};
/* The headings in the district's menu */
const DG={district:"Today",interventions:"Fix problems",warnings:"Fix problems",visits:"Fix problems",schools:"Schools",academic:"Schools",educators:"Schools",movement:"Schools",buildings:"Resources",deliveries:"Resources",referred:"Resources"};
const FAM={homework:"Learning",timetable:"Learning",books:"Learning",goals:"Learning",careers:"My future",cv:"My future",help:"My future",apply:"My future",career:"My future",notices:"News",concerns:"Working together",slips:"Working together",meetings:"Working together",alerts:"News",nextyear:"Admin",account:"Admin",privacy:"News"},FAMP=new Set(["report","profile","results","history","activities","attendance","documents"]);
/* The headings in the teacher's menu */
const TG={home:"Today",register:"Today",timetable:"Today",plans:"Teaching",homework:"Teaching",marks:"Marks and reports",photo:"Marks and reports",reports:"Marks and reports",export:"Marks and reports",insights:"Learners",records:"Learners",support:"Learners",extramurals:"Learners",merits:"Learners",inbox:"Parents",meetings:"Parents",notices:"Parents",privacy:"Parents"};
const PG={school:"Today",registers:"Today",register:"Today",learners:"Learners",records:"Learners",subjects:"Learners",matric:"Learners",support:"Learners",sport:"Learners",safety:"Learners",enrol:"Admin",vault:"Admin",fees:"Admin",marks:"Marks and reports",reports:"Marks and reports",staff:"Staff",classes:"Staff",cover:"Staff",timetable:"Staff",coverage:"Staff",cpd:"Staff",inbox:"Parents",meetings:"Parents",notices:"Parents",engage:"Parents"};
const groupOf=p=>role==="admin"?AG[p]||"Data and settings":role==="teacher"?TG[p]:role==="principal"?PG[p]||"School":role==="district"?DG[p]||"Office":role!=="learner"&&role!=="parent"?GROUP[p]||"Start":FAMP.has(p)?role==="learner"?"About me":"My child":role==="parent"&&FAM[p]==="My future"?"After school":FAM[p]||"Start";
const GROUP={support:"People",reports:"Teaching",inbox:"Parents",records:"People",learners:"People",classes:"People",staff:"People",register:"Teaching",marks:"Teaching",homework:"Teaching",timetable:"Teaching",notices:"Parents",career:"After school",advised:"People",scores:"My teams"};
const link=(r,p,at,...kids)=>el("a",{href:`#${r}-${p}`,"aria-current":at?"page":null,onclick:e=>{if(e.ctrlKey||e.metaKey||e.shiftKey)return;e.preventDefault();menuBox.close();nav(r,p)}},...kids);
const menuBox=$("#menu");
/* Drawn again with every page, from the roles and pages this person has */
function drawTop(){const on=user&&roles.length;$("#top").hidden=!user;$("#menuopen").hidden=!on;$("#back").hidden=!on||depth<1;
 on?document.documentElement.dataset.r=role:delete document.documentElement.dataset.r;
 $("#where").replaceChildren(...(on?[el("b",{},roles.find(x=>x[0]===role)?.[1]||""),el("span",{},pages().find(x=>x[0]===page)?.[1]||"")]:[]));
 const row=$("#roles");row.replaceChildren(...(on&&roles.length>1?roles.map(([r,t])=>{const a=link(r,"",r===role,t);a.href=`#${r}-home`;a.dataset.r=r;return a}):[]));
 const now=row.querySelector("[aria-current]");if(now)row.parentNode.scrollLeft=now.offsetLeft-70}
const openMenu=()=>{const groups={};for(const x of pages())(groups[groupOf(x[0])]??=[]).push(x);const name=myName(),items=[];
 const doit=(icon,t,f)=>el("button",{class:"mi",type:"button",onclick:()=>{menuBox.close();f()}},ic(icon),t),side=f=>()=>{if(leaveOk()){drop();f()}};
 const find=el("input",{class:"in",type:"search",placeholder:"Find a page","aria-label":"Find a page",oninput:e=>{const q=e.target.value.trim().toLowerCase();for(const[a,t]of items)a.hidden=!t.toLowerCase().includes(q);menuBox.querySelectorAll("[data-g]").forEach(g=>g.hidden=![...g.querySelectorAll("a")].some(a=>!a.hidden))}});
 menuBox.replaceChildren(el("div",{class:"row bt"},el("div",{class:"row"},pic(name||"?"),el("div",{},el("b",{},name||"Signed in"),el("br"),el("span",{class:"small soft"},roles.find(x=>x[0]===role)?.[1]))),el("button",{class:"btn s",type:"button",onclick:()=>menuBox.close()},"Close")),
  pages().length>4?el("p",{class:"mt"},find):"",
  ...Object.entries(groups).map(([g,ps])=>el("div",{"data-g":true},el("h3",{},g),ps.map(([p,t])=>{const a=link(role,p,p===page,ic(ICON[p]),t);items.push([a,t]);return a}))),
  el("h3",{},"My account"),...(role==="admin"?[]:[doit("life-buoy","Get technical help",()=>techHelp())]),...(user.is_anonymous?[]:[doit("ticket","Use a code",side(()=>useCode())),doit("key-round","Change password",side(()=>newPassword()))]),doit("x",user.is_anonymous?"End my visit":"Sign out",()=>out.click()),
  el("a",{href:"../index.html"},ic("arrow-left"),"Umkhondo website"));menuBox.showModal()};
$("#menuopen").prepend(ic("menu"));$("#back").prepend(ic("arrow-left"));
$("#menuopen").addEventListener("click",openMenu);$("#back").addEventListener("click",()=>history.back());
menuBox.addEventListener("click",e=>{if(e.target===menuBox)menuBox.close()});

/* ---------- Moving between pages, with the browser's own Back button ---------- */
/* Every page has an address such as #teacher-marks. depth counts the pages since the start */
let depth=history.state?.n||0,held=false;
const address=()=>{const m=location.hash.match(/^#([a-z]+)-([a-z]*)$/);return m?{r:m[1],p:m[2]}:{r:"",p:""}};
const nav=(r,p)=>{if(r===role&&(p||pages()[0]?.[0])===page||!leaveOk())return;drop();history.pushState({n:++depth},"",`#${r}-${p}`);openRole(r,p)};
addEventListener("popstate",()=>{if(held){held=false;return}if(!user||!roles.length)return;menuBox.close();const n=history.state?.n||0,{r,p}=address();
 if(!leaveOk()){if(n!==depth){held=true;history.go(depth-n)}return}
 drop();depth=n;openRole(roles.some(x=>x[0]===r)?r:role,p)});

/* ---------- Before signing in ---------- */
const gate=c=>el("div",{class:"gate"},el("div",{class:"gatep"},art("v_cover"),el("p",{},"Together, We Shape the Future.")),c);
const doors=enter=>el("section",{class:"mt"},el("h2",{class:"big"},"Step inside a portal"),el("p",{class:"soft mb"},"Every portal has its own colour and its own job. Choose one to try it in a pretend school."),
 el("div",{class:"doors8"},Object.entries(LOOK).map(([r,[scene,,text]])=>{const b=el("button",{type:"button","data-r":r,onclick:async()=>{b.disabled=true;const m=await enter(r).catch(problem);if(m){toast(m);b.disabled=false}}},el("span",{class:"sc"},art(scene)),el("span",{class:"tx"},el("b",{},ROLE_TITLE[r]),el("span",{},text),ic("arrow-right")));return b})));
