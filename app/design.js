"use strict";
/* The look of the platform, taken from the demo: header, menu, dashboard banner, portraits and photos.
   Loaded after app.js and before portals.js. The colour of each portal comes from css/shared.css, through data-r. */

/* ---------- Icons, photos and portraits ---------- */
const ic=n=>{const t=document.createElement("template");/* Only the fixed drawings from icons.js, never anything a person typed */
 t.innerHTML=`<svg class="i" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${Object.hasOwn(ICONS,n)?ICONS[n]:""}</svg>`;return t.content.firstChild};
const art=(k,cls="")=>el("img",{class:"art "+cls,src:`../assets/images/${k}.webp`,alt:"",loading:"lazy"});
const LOOK={learner:["lab","graduation-cap","My marks, my homework, my goals and what comes after school."],parent:["kitchen","heart-handshake","Follow each child, report an absence, sign, pay and talk to the school."],teacher:["door","clipboard-check","Take the register, photograph a mark sheet and let the reports build themselves."],coach:["team","trophy","See who is coming to practice, tick them off and add the score."],
 principal:["office","layout-dashboard","The whole school on one page, and what needs you today."],district:["district","landmark","Find a problem, give it to someone and see if it worked."],adviser:["adviser","compass","Answer questions from learners and parents, person to person."],admin:["v_ops","server","Look after schools, accounts, support and security."]};
/* Invented people, made with AI. Shown only in the test system, so a real person never gets someone else's face */
const FACES={"Lerato Mokoena":"L1","Sipho Zulu":"L2","Ayanda Khoza":"L3","Kagiso Molefe":"L4","Chloé Fortuin":"L5","Johan Botha":"L6","Priya Govender":"L7","Musa Mthembu":"L8","Thabo Mokoena":"L9","Naledi Sithole":"L10","Bongani Cele":"L11","Amahle Dube":"L12","Ruan Pretorius":"L13","Fatima Essop":"L14","Lwazi Ngcobo":"L15","Mei Chen":"L16","Lindiwe Mokoena":"L17","Themba Nkosi":"L18","Emma Naidoo":"L19","Sibusiso Shezi":"L20","Nomvula Radebe":"L21","Daniel Smit":"L22","Zinhle Mbatha":"L23","Aiden Jacobs":"L24",
 "Mrs R. Naidoo":"head","Mr S. Dlamini":"s_dl","Nomsa Mokoena":"parent","Ms P. Adams":"s_ad","Mr V. Mabuza":"s_ca","Mr T. Khumalo":"o_director","Mr Nkosi":"u_ad","Ms N. Buthelezi":"s_bu","Mr K. Pillay":"s_pi","Ms T. Mabaso":"s_mb","Mr D. Jacobs":"s_ja","Mrs A. Fourie":"s_fo","Mr L. Mokoatle":"s_mo","Mrs H. van Wyk":"s_vw"};
/* Who a visitor pretends to be */
const PRETEND={principal:"Mrs R. Naidoo",teacher:"Mr S. Dlamini",parent:"Nomsa Mokoena",coach:"Ms P. Adams",adviser:"Mr V. Mabuza",district:"Mr T. Khumalo",admin:"Mr Nkosi"};
const pic=(name,cls="")=>{const f=CONFIG.test&&Object.hasOwn(FACES,name)?FACES[name]:"";
 return el("span",{class:"pic "+cls,"aria-hidden":"true"},f?el("img",{src:`../assets/images/${f}.webp`,alt:""}):el("b",{},(name.match(/(?<![\p{L}'’])\p{L}/gu)||["?"]).filter((_,i,a)=>i===0||i===a.length-1).join("").toUpperCase()))};
const myName=()=>user?.is_anonymous?PRETEND[role]||(kids[0]?full(kids[0]):"Visitor"):fullName||(role==="learner"&&kids[0]?full(kids[0]):"");
const greet=()=>{const h=+new Intl.DateTimeFormat("en-GB",{timeZone:"Africa/Johannesburg",hour:"2-digit",hour12:false}).format(new Date());return`Good ${h<12?"morning":h<17?"afternoon":"evening"}${myName()?", "+myName():""}`};

/* ---------- Dashboard parts ---------- */
let scene="";const band=(name,title,sub,...more)=>el("div",{class:"band"},el("div",{},pic(name,"x"),el("div",{class:"grow"},el("h1",{},title),el("p",{},sub),more)),el("div",{class:"sceneb"},art(role==="parent"?"family":role==="learner"&&scene||LOOK[role][0])));
/* A number that opens the page behind it. to is a page, or something to do */
const tile=(v,label,to,hint,hot)=>{const inside=[el("b",{},v),el("span",{},label)],cls="stat"+(hot?" hot":""),can=typeof to==="function"||pages().some(p=>p[0]===to);
 return can?el("button",{class:cls,type:"button",onclick:typeof to==="function"?to:()=>nav(role,to)},inside,el("i",{},hint)):el("div",{class:cls},inside)};
const quick=(...items)=>{const on=items.filter(([p])=>pages().some(x=>x[0]===p));return on.length?el("div",{class:"quick"},on.map(([p,t])=>el("button",{type:"button",onclick:()=>nav(role,p)},ic(role==="teacher"&&TICON[p]||ICON[p]),t))):null};
const jump=id=>()=>document.getElementById(id)?.scrollIntoView({block:"start"});
/* A bar from 0 to 100. The width is set by script because the page allows no inline styles */
const bar=(label,v,low,goal)=>{const i=el("i",{class:v!=null&&v<low?"o":""});i.style.width=Math.max(0,Math.min(100,v??0))+"%";const mark=goal?el("u",{title:`Goal ${goal}%`}):null;if(mark)mark.style.left=goal+"%";return el("div",{class:"brow"},el("span",{},label),el("span",{class:"trk"},i,mark),el("b",{},pct(v)))};
const strip=k=>el("div",{class:"strip"},art(k,"at-"+k));
const person=(name,main,sub,...right)=>{const l=line(main,sub,...right);l.prepend(pic(name));return l};
const checkIn=h=>panel("Learners to check in with",h.learners.length?[h.learners.map(l=>person(l.name,l.name,[`Grade ${l.class}`,l.attendance!=null&&l.attendance<RULES.att?`at school ${l.attendance}% of the last 30 days`:"",l.average!=null&&l.average<RULES.avg?`average ${l.average}%`:""].filter(Boolean).join(", "))),h.count>h.learners.length?el("p",{class:"soft small mt"},`The ${h.learners.length} who may need it most, of ${h.count}.`):null]:none("Nobody stands out right now."));

/* ---------- Header ---------- */
const TICON={marks:"chart-column",records:"users"};
const ICON={quizzes:"circle-help",record:"user",scores:"trophy",school:"layout-dashboard",home:"layout-dashboard",family:"layout-dashboard",teams:"layout-dashboard",guidance:"layout-dashboard",district:"layout-dashboard",admin:"layout-dashboard",learners:"users",classes:"school",staff:"id-card",register:"clipboard-check",marks:"notebook-pen",homework:"list-checks",timetable:"calendar-days",notices:"megaphone",career:"message-circle",profile:"user",results:"chart-column",history:"history",activities:"trophy",attendance:"calendar-check",documents:"folder-lock",books:"book-open",goals:"target",careers:"compass",cv:"id-card",help:"heart-handshake",apply:"graduation-cap",records:"folder-lock",plans:"notebook-pen",photo:"camera",reports:"file-text",report:"file-text",export:"upload",insights:"chart-pie",support:"heart-handshake",extramurals:"trophy",merits:"medal",inbox:"message-circle",concerns:"message-circle",slips:"signature",privacy:"shield-check",registers:"clipboard-check",subjects:"chart-column",matric:"graduation-cap",sport:"trophy",safety:"shield-alert",enrol:"school",nextyear:"school",vault:"folder-lock",fees:"wallet",account:"wallet",cover:"user-check",coverage:"notebook-pen",cpd:"award",engage:"users",infra:"wrench",assets:"package",meals:"utensils",res:"truck",fromdistrict:"landmark",circulars:"megaphone",schoolreport:"file-down",access:"shield-check",interventions:"target",warnings:"triangle-alert",visits:"car",schools:"school",academic:"chart-column",educators:"users",movement:"arrow-left-right",buildings:"wrench",deliveries:"truck",referred:"heart-handshake",compliance:"list-checks",dreport:"file-down",officials:"shield-check",meetings:"users",alerts:"smartphone",monitor:"activity",inst:"school",tickets:"life-buoy",ann:"megaphone",users:"users",perms:"key-round",audit:"shield-check",quality:"database",integ:"plug",config:"settings",aprivacy:"folder-lock",advised:"users"};
/* The headings in the menu of Umkhondo Admin */
const AG={admin:"Platform",monitor:"Platform",inst:"Schools and people",tickets:"Schools and people",ann:"Schools and people",users:"Accounts and security",perms:"Accounts and security",audit:"Accounts and security"};
/* The headings in the district's menu */
const DG={district:"Today",interventions:"Fix problems",warnings:"Fix problems",visits:"Fix problems",schools:"Schools",academic:"Schools",educators:"Schools",movement:"Schools",buildings:"Resources",deliveries:"Resources",referred:"Resources"};
const FAM={homework:"Learning",timetable:"Learning",books:"Learning",goals:"Learning",careers:"My future",cv:"My future",help:"My future",apply:"My future",career:"My future",notices:"News",privacy:"News"},FAMP=new Set(["profile","results","history","activities","attendance","documents"]);
/* The headings in the teacher's menu */
const TG={home:"Today",register:"Today",timetable:"Today",plans:"Teaching",homework:"Teaching",quizzes:"Teaching",marks:"Marks and reports",photo:"Marks and reports",reports:"Marks and reports",export:"Marks and reports",insights:"Learners",records:"Learners",record:"Learners",support:"Learners",extramurals:"Learners",merits:"Learners",inbox:"Parents",notices:"Parents",privacy:"Parents"};
const PG={school:"Today",registers:"Today",register:"Today",learners:"Learners",records:"Learners",subjects:"Learners",matric:"Learners",support:"Learners",sport:"Learners",safety:"Learners",enrol:"Admin",vault:"Admin",fees:"Admin",marks:"Marks and reports",reports:"Marks and reports",staff:"Staff",classes:"Staff",cover:"Staff",timetable:"Staff",coverage:"Staff",cpd:"Staff",inbox:"Parents",meetings:"Parents",notices:"Parents",engage:"Parents"};
/* The headings in the parent's menu */
const FG={family:"Today",report:"Learning",results:"Learning",history:"Learning",activities:"Learning",careers:"Learning",career:"Learning",attendance:"Day to day",timetable:"Day to day",notices:"Day to day",concerns:"Working together",meetings:"Working together",slips:"Working together"};
const groupOf=p=>role==="parent"?FG[p]||"Admin":role==="learner"&&(p==="notices"||p==="privacy")?"My account":role==="admin"?AG[p]||"Data and settings":role==="teacher"?TG[p]:role==="principal"?PG[p]||"School":role==="district"?DG[p]||"Office":role!=="learner"?GROUP[p]||"Start":FAMP.has(p)?"About me":FAM[p]||"Today";
const GROUP={support:"People",reports:"Teaching",inbox:"Parents",records:"People",learners:"People",classes:"People",staff:"People",register:"Teaching",marks:"Teaching",homework:"Teaching",timetable:"Teaching",notices:"Parents",career:"After school",advised:"People",scores:"My teams"};
const link=(r,p,at,...kids)=>el("a",{href:`#${r}-${p}`,"aria-current":at?"page":null,onclick:e=>{if(e.ctrlKey||e.metaKey||e.shiftKey)return;e.preventDefault();menuBox.close();nav(r,p)}},...kids);
const menuBox=$("#menu");
/* Drawn again with every page, from the roles and pages this person has */
function drawTop(){const on=user&&roles.length&&!atHome;$("#top").hidden=!user||atHome;$("#menuopen").hidden=!on;$("#back").hidden=!on||depth<1;
 on?document.documentElement.dataset.r=role:delete document.documentElement.dataset.r;
 $("#where").replaceChildren(...(on?[el("b",{},roles.find(x=>x[0]===role)?.[1]||""),el("span",{},pages().find(x=>x[0]===page)?.[1]||"")]:[]));
 const row=$("#roles"),list=user?roles:CONFIG.test?Object.entries(ROLE_TITLE):[];
 row.replaceChildren(...(list.length>1?[el("a",{href:"#home","aria-current":atHome?"page":null,onclick:e=>{if(e.ctrlKey||e.metaKey||e.shiftKey)return;e.preventDefault();goHome()}},"Home"),...list.map(([r,t])=>{const a=link(r,"",!!on&&r===role,t);a.href=`#${r}-home`;a.dataset.r=r;return a})]:[]));
 const now=row.querySelector("[aria-current]");if(now)row.parentNode.scrollLeft=now.offsetLeft-60;drawBell()}
/* The bell: news for this person that was not read yet */
const BELL={role:"",at:0,all:[],fresh:[]},hasBell=()=>user&&!atHome&&((role==="learner"||role==="parent")&&kids.length||role==="teacher"&&classes.length);
const drawBell=()=>{const b=$("#bell"),n=BELL.role===role?BELL.fresh.length:0;b.hidden=!hasBell();b.setAttribute("aria-label",`Alerts, ${n} new`);b.replaceChildren(ic("bell"),...(n?[el("span",{class:"dot"},n>99?"99+":String(n))]:[]))};
const ring=async()=>{if(!hasBell()||BELL.role===role&&Date.now()-BELL.at<60000)return;const r=role;try{const x=await(r==="teacher"?teacherAlerts():alertsOf());if(r!==role||!user)return;const mine=l=>r!=="learner"?l:l.filter(a=>pages().some(p=>p[0]===a.page)&&!/ wrote to the career adviser| asks for a book/.test(a.title));Object.assign(BELL,{role:r,at:Date.now(),all:mine(x.all),fresh:mine(x.fresh)});drawBell()}catch{/* the bell is an extra. The page itself works */}};
$("#bell").addEventListener("click",()=>{const a=BELL.role===role?BELL.all:[];sheet("Alerts",a.length?a.map(x=>el("div",{class:"it"},el("b",{},x.title),el("p",{class:"small soft"},new Date(x.at).toLocaleString("en-ZA",{timeZone:"Africa/Johannesburg",day:"numeric",month:"short",year:"numeric",hour:"2-digit",minute:"2-digit"})))):none("No alerts yet. Absences, new marks and practice reminders appear here."));
 if(BELL.fresh.length){db.from("alert_prefs").upsert({user_id:user.id,seen_at:a[0].at}).then(()=>{},()=>{});BELL.fresh=[];drawBell()}});
const openMenu=()=>{const groups={};for(const x of pages().filter(x=>!x[2]))(groups[groupOf(x[0])]??=[]).push(x);const name=myName(),items=[];
 const doit=(icon,t,f)=>el("button",{class:"mi",type:"button",onclick:()=>{menuBox.close();f()}},ic(icon),t),side=f=>()=>{const go=()=>{drop();f()};if(leaveOk(go))go()};
 const find=el("input",{class:"in",type:"search",placeholder:"Find a page","aria-label":"Find a page",oninput:e=>{const q=e.target.value.trim().toLowerCase();for(const[a,t]of items)a.hidden=!t.toLowerCase().includes(q);menuBox.querySelectorAll("[data-g]").forEach(g=>g.hidden=![...g.querySelectorAll("a")].some(a=>!a.hidden))}});
 menuBox.replaceChildren(el("div",{class:"row bt"},el("div",{class:"row"},pic(name||"?"),el("div",{},el("b",{},name||"Signed in"),el("br"),el("span",{class:"small soft"},roles.find(x=>x[0]===role)?.[1]))),el("button",{class:"btn s",type:"button",onclick:()=>menuBox.close()},"Close")),
  pages().length>4?el("p",{class:"mt"},find):"",
  ...Object.entries(groups).sort((a,b)=>(a[0]==="My account")-(b[0]==="My account")).map(([g,ps])=>el("div",{"data-g":true},el("h3",{},g),ps.map(([p,t])=>{const a=link(role,p,p===page,ic(role==="teacher"&&TICON[p]||ICON[p]),t);items.push([a,t]);return a}))),
  ...(role==="admin"?[]:[el("h3",{},"Help"),doit("circle-help","Get technical help",()=>techHelp())]),...("My account"in groups?[]:[el("h3",{},"My account")]),...(user.is_anonymous?[]:[doit("ticket","Use a code",side(()=>useCode())),doit("key-round","Change password",side(()=>newPassword()))]),doit("x",user.is_anonymous?"End my visit":"Sign out",()=>out.click()),
  el("a",{href:"../index.html"},ic("arrow-left"),"Umkhondo website"));menuBox.showModal()};
$("#menuopen").prepend(ic("menu"));$("#back").prepend(ic("arrow-left"));
$("#menuopen").addEventListener("click",openMenu);$("#back").addEventListener("click",()=>history.back());
menuBox.addEventListener("click",e=>{if(e.target===menuBox)menuBox.close()});

/* ---------- Moving between pages, with the browser's own Back button ---------- */
/* Every page has an address such as #teacher-marks. depth counts the pages since the start */
let depth=history.state?.n||0,held=false;
const address=()=>{const m=location.hash.match(/^#([a-z]+)-([a-z]*)$/);return m?{r:m[1],p:m[2]}:{r:"",p:""}};
const nav=(r,p)=>{if(!user)return walkIn(r);if(!atHome&&r===role&&(p||pages()[0]?.[0])===page||!leaveOk(()=>nav(r,p)))return;drop();history.pushState({n:++depth},"",`#${r}-${p}`);openRole(r,p)};
addEventListener("popstate",()=>{if(held){held=false;return}if(!user){depth=history.state?.n||0;return location.hash==="#signin"?signIn():front()}if(!roles.length)return;menuBox.close();const n=history.state?.n||0,{r,p}=address();
 const far=n-depth;if(!leaveOk(()=>history.go(far))){if(far){held=true;history.go(-far)}return}
 drop();depth=n;if(location.hash==="#home")return home();openRole(roles.some(x=>x[0]===r)?r:role,p)});

/* ---------- Before signing in ---------- */
const gate=c=>el("div",{class:"gate"},el("div",{class:"gatep"},art("v_cover"),el("p",{},"Together, We Shape the Future.")),c);
/* The first page, as in the demo: every portal on a card. Someone with an account sees their own portals */
let atHome=false,entering=false;
const walkIn=async r=>{if(entering)return;entering=true;toast("Opening your pretend school…");const m=await enter(r).catch(problem);entering=false;$("#toast").textContent=m||""};
const doors=list=>el("div",{class:"doors8"},list.map(r=>{const[scene,,text]=LOOK[r];return el("button",{type:"button","data-r":r,onclick:()=>nav(r,"")},el("span",{class:"sc"},art(scene)),el("span",{class:"tx"},el("b",{},ROLE_TITLE[r]),el("span",{},text),ic("arrow-right")))}));
const home=()=>{run++;const own=user&&!user.is_anonymous;
 show(own?"Home":"Explore the platform",el("div",{class:"wrap"},el("h1",{},own?"Choose a portal":"Explore the platform"),el("p",{},own?"Every portal has its own colour and its own job.":"Every portal has its own colour and its own job. Open one and click around. There is nothing to sign up for. Please do not enter real learner or personal information."),
  user?null:el("div",{class:"row mb",id:"account"},el("b",{},"Do you have an account?"),el("button",{class:"btn m",type:"button",onclick:toSignIn},"Sign in"),el("button",{class:"btn",type:"button",onclick:()=>joinPage()},"I have a code from my school")),
  doors(user?roles.map(x=>x[0]):Object.keys(ROLE_TITLE))));
 atHome=true;root.querySelectorAll(":scope>.news").forEach(n=>n.remove());root.className="walk";$("#foot").hidden=!CONFIG.test;drawTop()};
/* Someone who is not signed in. A real school has no visitors, so there the first page is Sign in */
const front=step=>{roles=[];role=page="";if(!CONFIG.test)return signIn();if(step)history.pushState({n:++depth},"","#home");home();
 fetch(CONFIG.url+"/auth/v1/settings",{headers:{apikey:CONFIG.key}}).then(r=>r.json()).then(j=>{if(!j.external?.anonymous_users&&!user&&atHome)signIn()}).catch(()=>{})};
const goHome=()=>{if(atHome)return;if(!user)return front(true);if(!leaveOk(goHome))return;drop();history.pushState({n:++depth},"","#home");home()};
$(".brand").addEventListener("click",e=>{if(!CONFIG.test||user&&!roles.length||e.ctrlKey||e.metaKey||e.shiftKey)return;e.preventDefault();goHome()});
$("#test a").prepend(ic("arrow-left"));
