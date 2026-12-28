"use strict";
/* ================= WEBSITE HOMEPAGE =================
   Edit these first. Everything below reads from them. */
/* Test version: no contact details and no request form. */
const FOUNDER={name:"Siyanda Chonco",role:"Founder of Umkhondo"};
/* Price plans. m is an approved amount in rand a month for one school. m:null shows t instead. The group estimate appears only when a plan has an amount. */
const PRICING={status:"Prices are not confirmed yet.",
 plans:[{n:"Starter",m:null,t:"To be confirmed",who:"For schools and private groups",inc:["Monthly subscription for one school","Set-up, training and support available","Portals and modules in this plan: to be confirmed"]},
  {n:"Professional",m:null,t:"To be confirmed",on:1,who:"For schools and private groups",inc:["Monthly subscription for one school","Set-up, training and support available","Portals and modules in this plan: to be confirmed"]},
  {n:"Licence",m:null,t:"By agreement",per:"Monthly or yearly terms, still to be set",who:"For districts and provinces",inc:["Many schools in one view","Works beside official systems","Terms and price: to be agreed"]}]};
const SECS=[["problem","The problem"],["solutions","Solutions"],["pricing","Pricing"],["portfolio","Portfolio"]];
const src=(t,u)=>`<a href="${u}">${t}</a>`;
/* The interactive demo is a separate page. Portal buttons open it at #open-<portal>-<page> */
const DEMO="demo/index.html";
const to=(r,p="home")=>`href="${DEMO}#open-${r}-${p}"`;
ui.pt="learner";ui.wn=5;ui.wp=0;ui.cat="All";ui.more=0;
/* Pictures come in several widths, so that phones do not download large files. The smaller copies are
   assets/images/web/<name>-<width>.webp. If a picture changes, make its smaller copies again */
const web=(k,w)=>`assets/images/web/${k}-${w}.webp`;
const sizes=(k,small,full,at)=>`src="${web(k,small.at(-1))}" srcset="${small.map(w=>`${web(k,w)} ${w}w`).join(", ")}, ${PH[k]} ${full}w" sizes="${at}"`;
const wphoto=(k,pos,small,full,at,first)=>`<img class="art" ${sizes(k,small,full,at)} alt="${ALT[k]}" style="object-position:${pos}"${first?` fetchpriority="high"`:` loading="lazy" decoding="async"`}>`;
const face=k=>`<img src="${web(k,PH[k].includes("/g")?300:200)}" alt="" loading="lazy" decoding="async">`;
/* A real screenshot of a portal page */
const wshot=(k,alt,at="(max-width:620px) 92vw,(max-width:900px) 46vw,410px",first)=>`<img ${sizes("w_"+k,[840],1680,at)} alt="${alt}" width="1680" height="1050"${first?"":` loading="lazy"`} decoding="async">`;

/* [role, screenshot, headline, who sees what, [icon, title, line]] */
const PORT={
learner:["It grows up with the learner","Learners see their own record.",[["chart-column","See my marks","And my attendance"],["list-checks","Stay on track","Timetable, homework, quizzes"],["target","Reach my goals","Study help and badges"],["compass","Plan my future","Careers, colleges, bursaries"]]],
parent:["Every child. One phone. All term.","Parents see their own children.",[["users","All my children","Sign in once and switch"],["message-circle","Talk to the school","Teachers, meetings, concerns"],["pen-line","Sign and reply","Slips and announcements"],["wallet","Fees","What is owed, and why"]]],
teacher:["Enter it once. Use it everywhere.","Teachers see the learners they teach.",[["calendar-days","Plan","Timetable and lessons"],["camera","Mark","Turn a photo into marks"],["heart-handshake","Support","See who needs help"],["message-circle","Talk","Parents, notices, slips"]]],
coach:["Know who is coming before practice starts","Coaches see the learners they train.",[["users","Today's team","Who is expected at practice"],["user-check","Tick them in","And see who is away from school"],["award","Results","Add the score after the game"]]],
principal:["The whole school on one page","Principals see the school, with every view logged.",[["users","Learners","Marks, attendance, support"],["user-check","Staff","Who is in, who needs cover"],["school","School","Safety, buildings, fees"],["megaphone","Community","Parents, governing body, district"]]],
district:["Spot a problem. Fix it. Check that it worked.","Districts see totals, and names only in referred cases.",[["search","Find it","Marks, attendance and warnings"],["user-check","Give it to someone","With a date and steps"],["activity","Track it","Visits, staff and buildings"],["circle-check","Check the result","Did it work?"]]],
adviser:["A real person to ask “What next?”","Career advisers see learners who ask for help.",[["message-circle","Answer questions","From learners and parents"],["users","Know the learner","Only those who asked"],["compass","Point the way","Subjects, courses and funding"]]],
admin:["Our team keeps it running","The Umkhondo team sees accounts, not learner records.",[["school","Schools","Approve and set up"],["key-round","Accounts","Who can open what"],["life-buoy","Support","Answer requests"],["shield-check","Security","Every action is logged"]]]};
const pane=()=>{const r=ui.pt,[h,s,f]=PORT[r];return`<div class="w-pane" data-r="${r}"><div class="tx"><h3>${h}</h3><p class="see">${s}</p><ul>${f.map(([i,t,d])=>`<li><i>${ic(i)}</i><span><b>${t}</b>${d}</span></li>`).join("")}</ul><a class="btn o" ${to(r)}>Open the ${ROLE[r].l} portal</a></div><a class="im" ${to(r)} tabindex="-1" aria-hidden="true">${wshot(r+"-home","","(max-width:1120px) 92vw,640px")}</a></div>`};

/* Portfolio: [category, role, page, title, what it does] */
const CATS=["School administration","Learner management","Parent engagement","Academic performance","Attendance","Learner development and support","Career guidance","District management"];
const FOLIO=[
[0,"principal","home","Principal dashboard","Start the day with attendance, registers, average marks and fees, then see what is waiting for you."],
[3,"teacher","marks","Mark book","Enter each mark once. It fills the term mark and the report card."],
[2,"parent","home","Parent dashboard","One place for each child: attendance, marks, fees and what needs a reply."],
[7,"district","home","District dashboard","Attendance, marks and pass rates for many schools, with a map and the problems being fixed."],
[4,"teacher","register","Class register","Mark each learner here, late or away. Messages from parents already show next to the name."],
[6,"learner","careers","Career guide","Starts from what a learner is good at and enjoys, and shows what each path would take."],
[1,"principal","learners","Learner records","Find any learner by name or class. Opening a record is written to the access log."],
[5,"principal","support","Support cases","Follow a support plan from the teacher and parent to the school team and the district."],
[0,"principal","staff","Staff and cover","See who is away and find a free teacher for every lesson."],
[0,"principal","timetable","Timetable builder","Builds a full week where no teacher is in two classes at once."],
[1,"principal","enrol","Enrolment for next year","Review new applications, offer places and see who has not re-enrolled."],
[1,"principal","vault","Document vault","Birth certificates, school reports and proof of residence, checked and kept with the learner."],
[2,"parent","meetings","Teacher meetings","Parents choose a free time with each teacher for parents' evening."],
[2,"principal","engage","Parent engagement","See who the school is reaching, and who it is not."],
[3,"principal","results","Results by subject","Compare subjects in a class and notice a drop since last year."],
[3,"teacher","reports","Report cards","Marks, attendance and activities fill in by themselves. The teacher adds the comment."],
[4,"parent","attendance","Attendance calendar","Every school day of the year, with late arrivals and absences marked."],
[5,"learner","books","Books and study help","Learners choose a book and a parent approves the order. Free department books are listed too."],
[5,"coach","home","Teams and practice","Who is expected today, who is away from school, and one tap to tick them in."],
[6,"learner","apply","University and TVET","Requirements, funding and closing dates, with each application tracked."],
[6,"adviser","home","Career adviser messages","Questions from learners and parents, answered by a real adviser."],
[7,"district","interventions","Interventions","What is wrong, who is fixing it, by when, and whether it worked."]];
const folioList=()=>FOLIO.map((x,i)=>[x,i]).filter(([x])=>ui.cat==="All"||CATS[x[0]]===ui.cat);
const gallery=()=>{const all=folioList(),cut=ui.cat==="All"&&!ui.more?all.slice(0,9):all;return`<div class="w-gal">${cut.map(([x,i],n)=>`<button${n===0&&ui.cat==="All"?' class="big"':""} data-r="${x[1]}" ${X("wview",i)}><span class="fr">${wshot(x[1]+"-"+x[2],"",n===0&&ui.cat==="All"?"(max-width:620px) 92vw,830px":undefined)}<span class="zo">${ic("maximize")}</span></span><b>${x[3]}</b><span class="d">${x[4]}</span><span class="r">${ROLE[x[1]].l} portal</span></button>`).join("")}</div>${cut.length<all.length?`<div class="w-act" style="justify-content:center">${btn(`Show all ${all.length} screens`,X("wmore"),"m")}</div>`:""}`};
const founder=()=>`<ul class="w-reach"><li><b>${esc(FOUNDER.name)}</b>${esc(FOUNDER.role)}</li></ul>`;
const estimate=()=>{const p=PRICING.plans.filter(p=>p.m)[ui.wp],t=p.m*ui.wn;return`<div><b>${R(t)}</b>a month</div><div><b>${R(t*12)}</b>a year</div>`};

const siteNav=()=>`<a class="w-skip" href="#main">Skip to the main content</a><header class="w-nav np"><div class="w-in"><a class="brand" href="#home" aria-label="Umkhondo home">${mark(0)}<span>UMKHONDO</span></a><nav aria-label="Website"><a href="#home">Home</a>${SECS.map(([k,t])=>`<a href="#${k}">${t}</a>`).join("")}</nav><details class="w-dd"><summary><span class="lg_">Interactive demo</span><span class="sm_">Demo</span>${ic("chevron-down")}</summary><div><a class="all" href="${DEMO}">See all portals</a>${Object.keys(ROLE).map(r=>`<a class="w-mp" data-r="${r}" ${to(r)}>${ROLE[r].l}</a>`).join("")}</div></details><button class="w-burger" ${X("menu")} aria-label="Menu" aria-haspopup="dialog">${ic("menu")}</button></div></header>`;

const home=()=>`${siteNav()}<main class="w" id="main" tabindex="-1">
<section class="w-hero" id="home"><div class="tx"><h1 tabindex="-1">Transforming education through connected technology</h1><p class="w-lead">Umkhondo is one school management and education platform. It connects learners, parents, teachers, coaches, principals, district officials and career advisers, so that marks, attendance and support no longer sit in separate places.</p><div class="w-act np"><a class="btn o" href="app/index.html">Try it live</a><a class="btn w" href="${DEMO}">Explore the demo</a><a class="btn w" href="#solutions">Discover our solutions</a><a class="btn w" href="#portfolio">See the screens</a></div><p class="slog">${TAG}</p></div>
<div class="vis">${wphoto("v_cover","42% 20%",[800,1600],2880,"(max-width:900px) 100vw,1360px",1)}<figure class="w-dev lap">${wshot("principal-home","The principal dashboard in the demo","(max-width:620px) 70vw,520px",1)}</figure><figure class="w-dev phn"><img ${sizes("sh_parent",[540],1170,"180px")} alt="The parent dashboard in the demo, on a phone" width="1170" height="2400" decoding="async"></figure></div></section>
<div class="w-in w-who"><div><b>Made for</b>${Object.keys(ROLE).filter(r=>r!=="admin").map(r=>`<a data-r="${r}" href="#solutions" ${X("wport",r)}>${{learner:"Learners",parent:"Parents",teacher:"Teachers",coach:"Coaches",principal:"Principals",district:"District officials",adviser:"Career advisers"}[r]}</a>`).join("")}</div></div>

<section class="w-sec w-prob" id="problem"><div class="w-in"><div class="w-two"><div><h2>Everyone works hard. The information does not work together.</h2><p class="w-lead">Registers, marks, messages and support notes sit in different books, files and phones. The people who could help often find out too late.</p></div><div class="w-ph a">${wphoto("v_paper","50% 28%",[800],1440,"(max-width:900px) 100vw,600px")}</div></div>
<div class="w-cards">${[["message-circle","Parents hear late","Often the report card is the first sign that something is wrong."],["keyboard","The same work, again","Teachers write the same mark again and again, in different places."],["chart-column","Marks and attendance are hard to follow","By the time the numbers are added up, the term is over."],["unlink","A new school starts with a blank page","What one school knows about a learner does not travel with them."],["heart-handshake","Support gets lost","Someone sees a problem, but nobody owns it."],["files","School information is scattered","Principals and districts wait for totals that teachers already have."]].map(([i,t,d])=>`<div><i>${ic(i)}</i><h3>${t}</h3><p>${d}</p></div>`).join("")}</div>
<div class="w-fact"><div class="w-hrs"><h3>Hours of teaching a week</h3>${[["South Africa",26.6,1],["OECD average",21.2]].map(x=>`<div${x[2]?' class="on"':""}>${x[0]}<span><span style="width:${x[1]/26.6*100}%">${x[1]}</span></span></div>`).join("")}</div><div class="w-big"><b>59%</b><span>of South African teachers report high stress</span></div></div><p class="w-src">Source: ${src("TALIS 2024, Minister of Basic Education, October 2025","https://www.gov.za/news/speeches/minister-siviwe-gwarube-launch-talis-2024-south-africa-report-22-oct-2025")}</p></div></section>

<section class="w-sec w-green w-jour"><div class="w-in"><h2>School is one long journey. We follow the learner all the way.</h2><div class="w-road"><svg viewBox="0 0 100 44" preserveAspectRatio="none" aria-hidden="true"><path d="M2 40C22 40 24 30 40 27S62 20 74 14 88 8 98 5" vector-effect="non-scaling-stroke"/></svg>${[["Grade R",0,9,80],["Primary",1,29,66],["High school",2,49,52],["Matric",4,69,38],["Study or work",5,89,24]].map(x=>`<div style="left:${x[2]}%;top:${x[3]}%">${face("g"+x[1])}<b>${x[0]}</b></div>`).join("")}</div><div class="cols"><p>Umkhondo means a trail: the track a learner leaves, and the path others follow to help.</p><p>Some learners pass matric well and still miss out. Nobody told them where to apply, what to bring or when it closed.</p></div></div></section>

<section class="w-sec" id="solutions"><div class="w-in"><h2>Eight portals. One platform.</h2><p class="w-lead">Each person signs in to a portal made for their job. Behind it is the same information, so what one person enters is there for everyone who should see it.</p>
<div class="w-exp"><div class="w-tabs" role="group" aria-label="Choose a portal">${Object.keys(ROLE).map(r=>`<button data-r="${r}" ${X("wport",r)} aria-pressed="${r===ui.pt}">${ROLE[r].l}</button>`).join("")}</div><div id="wpane" aria-live="polite">${pane()}</div></div></div></section>

<section class="w-sec w-tint"><div class="w-in"><h2>Thabo is ill. One message tells everyone who needs to know.</h2><ol class="w-tl">${[["06:42","parent","parent","Mom","Reports it on her phone"],["07:45","s_dl","teacher","Teacher","Sees it and confirms it in the register"],["08:00","head","principal","Principal","Sees who is away, without phoning home"],["14:30","s_ad","coach","Coach","Knows before practice starts"],["Month end","o_director","district","District","Sees the school total, not Thabo's name"]].map(x=>`<li data-r="${x[2]}">${face(x[1])}<time>${x[0]}</time><b>${x[3]}</b><span>${x[4]}</span></li>`).join("")}</ol></div></section>

<section class="w-sec"><div class="w-in w-two"><div class="w-ph b" style="height:clamp(320px,44vw,600px)">${wphoto("v_sibs","50% 22%",[800],1440,"(max-width:900px) 100vw,600px")}</div><div><h2>Built around the learner</h2><div class="w-prin"><div><b>Each person sees what they need, and nothing more</b><p>A parent sees their own children. A teacher sees the learners they teach. Every view of a record by the principal is logged.</p></div><div><b>Careers, colleges and bursaries stay free for learners</b><p>Closing dates too. We prepare the learner. The university or college decides.</p></div><div><b>It works beside official systems</b><p>Umkhondo does not replace SA-SAMS, LURITS or Data Driven Districts. It has no live link to them yet.</p></div></div></div></div></section>

<section class="w-sec w-price" id="pricing" style="padding-top:0"><div class="w-in"><h2>Schools pay. Learners explore for free.</h2><p class="w-lead">We plan a monthly subscription for each school.</p><p class="w-prop">${ic("triangle-alert")}${PRICING.status}</p>
<div class="w-plans">${PRICING.plans.map(p=>`<div class="w-plan${p.on?" on":""}"><h3>${p.n}</h3><p class="st">${p.who}</p><p class="pr">${p.m?R(p.m):p.t}</p><p>${p.m?"a month for each school, before VAT":p.per||"Price for each school"}</p><ul>${p.inc.map(t=>`<li>${ic("circle-check")}<span>${t}</span></li>`).join("")}</ul></div>`).join("")}</div>
<div class="w-free"><p><b>Always free for learners:</b> careers, colleges, bursaries and closing dates.</p><a class="btn" ${to("learner","apply")}>See universities and colleges</a></div>
<div class="w-est">${PRICING.plans.some(p=>p.m)?`<div><h3>Estimate for a group of schools</h3><div class="mt">${seg(PRICING.plans.filter(p=>p.m).map((p,i)=>[i,p.n]),ui.wp,"wplan")}</div><label class="l"><span>Schools: <b id="wnv">${ui.wn}</b></span><input type="range" min="1" max="50" value="${ui.wn}" data-in="wn"></label><div class="out" id="wout" aria-live="polite">${estimate()}</div><p class="w-src">An example, before VAT. Not a quotation.</p></div><div>`:`<div style="grid-column:1/-1">`}<h3>Modules a school can switch on or off</h3><ul class="w-mods">${MODS.map(m=>`<li>${m[1]}</li>`).join("")}</ul><p class="w-src">Extra modules may be priced separately.</p></div></div></div></section>

<section class="w-sec w-tint" id="portfolio"><div class="w-in"><h2>Look inside the platform</h2><p class="w-lead">These are real screens from the demo. Choose one to see it up close, then open that page and try it yourself.</p><div class="w-chips" role="group" aria-label="Filter the portfolio">${["All",...CATS].map(c=>`<button ${X("wcat",c)} aria-pressed="${c===ui.cat}">${c}</button>`).join("")}</div><p class="sr" role="status" id="wcount"></p><div id="wgal">${gallery()}</div></div></section>

<section class="w-sec" id="demo"><div class="w-in"><h2>Step inside a portal</h2><p class="w-lead">Every portal has its own colour and its own job. Open one and click around. There is nothing to sign up for.</p><div class="doors8" style="margin-top:2.4rem">${Object.keys(ROLE).map(r=>`<a data-r="${r}" ${to(r)}><span class="sc"><img class="art" src="${web(ROLE[r].scene==="ops"?"v_ops":ROLE[r].scene,700)}" alt="" style="object-position:50% 30%" loading="lazy" decoding="async"></span><span class="tx"><b>${ROLE[r].l}</b><span>${DD[r]}</span>${ic("arrow-right")}</span></a>`).join("")}</div></div></section>

<section class="w-sec w-end" id="contact">${wphoto("v_caps","60% 40%",[800,1600],2880,"(max-width:900px) 120vw,100vw")}<div class="w-in"><h2>${TAG.replace(/\.$/,"")}</h2><p class="w-lead">We want to bring Umkhondo to real classrooms, together with schools, districts and partners. This is a test version of the website. Contact details will follow later.</p><div class="w-act np"><a class="btn o" href="${DEMO}">Explore the platform</a></div>${founder()}</div></section></main>

<footer class="w-foot np"><div class="w-in"><div class="cols"><div><img src="${PH.logo}" alt="Umkhondo. ${TAG}" class="lg" width="600" height="371" loading="lazy"><p class="mt"><b>Umkhondo</b><br>${TAG}</p></div><div><h3>Website</h3><ul><li><a href="#home">Home</a></li>${SECS.map(([k,t])=>`<li><a href="#${k}">${t}</a></li>`).join("")}</ul></div><div><h3>Platform</h3><ul class="c2"><li><a href="app/index.html">Sign in or try it live</a></li><li><a href="${DEMO}">Interactive demo</a></li>${Object.keys(ROLE).map(r=>`<li><a ${to(r)}>${ROLE[r].l}</a></li>`).join("")}</ul></div><div><h3>Founder</h3><p>${esc(FOUNDER.name)}</p></div></div>
<div class="leg"><div><p>© ${YEAR} Umkhondo. All rights reserved.</p><p>The interactive demo is set on ${fd(TODAY)}. Its schools, people, marks and messages are invented. The photos were made with AI and do not show real learners. What you enter in the demo stays in this browser.</p><p>Umkhondo is currently a demonstration, not a live school service. It is not a government service. It does not replace SA-SAMS, LURITS, Data Driven Districts, the CAO or the Central Application Service.</p><p><a href="THIRD-PARTY-NOTICES.txt">Font and icon licences</a></p></div></div></div></footer>`;

/* Opens one portfolio screen. Arrow keys move to the next one */
const viewer=i=>{const l=folioList().map(x=>x[1]),n=l.indexOf(+i),x=FOLIO[i],d=$("#view"),at=k=>l[(n+k+l.length)%l.length];ui.vw=+i;d.innerHTML=`<div class="w-view" data-r="${x[1]}"><div class="im">${wshot(x[1]+"-"+x[2],x[3]+" in the "+ROLE[x[1]].l+" portal","(max-width:900px) 94vw,1010px",1)}</div><div class="tx"><div class="row bt"><span class="small soft">${CATS[x[0]]}</span>${btn("Close",X("wclose"),"s")}</div><h2>${x[3]}</h2><p>${x[4]}</p><p class="soft">Part of the ${ROLE[x[1]].l} portal.</p><div class="ft_"><a class="btn m" ${to(x[1],x[2])}>Open this page in the demo</a>${l.length>1?`<div class="pn">${btn(ic("arrow-left"),X("wview",at(-1))+' aria-label="Previous screen"',"s")}<span class="small soft">${n+1} of ${l.length}</span>${btn(ic("arrow-right"),X("wview",at(1))+' aria-label="Next screen"',"s")}</div>`:""}</div></div></div>`;if(!d.open)d.showModal();d.scrollTop=0};
Object.assign(ACT,{
 wport(r){ui.pt=r;$("#wpane").innerHTML=pane();$$(".w-tabs button").forEach(b=>b.setAttribute("aria-pressed",b.dataset.x===r))},
 wcat(c){ui.cat=c;$("#wgal").innerHTML=gallery();$("#wcount").textContent=pl(folioList().length,"screen")+" in "+(c==="All"?"all categories":c);$$(".w-chips button").forEach(b=>b.setAttribute("aria-pressed",b.dataset.x===c))},
 wmore(){ui.more=1;$("#wgal").innerHTML=gallery();$$(".w-gal button")[9]?.focus({preventScroll:true})},
 wview(i){viewer(i)},wclose(){$("#view").close()},
 wplan(x,i){ui.wp=+i;$("#wout").innerHTML=estimate();$$("[data-a=wplan]").forEach(b=>b.setAttribute("aria-pressed",b.dataset.y===String(i)))}});
IN.wn=e=>{ui.wn=+e.value;$("#wnv").textContent=ui.wn;$("#wout").innerHTML=estimate()};
document.addEventListener("keydown",e=>{if(!$("#view").open)return;const k={ArrowRight:1,ArrowLeft:-1}[e.key];if(!k)return;const l=folioList().map(x=>x[1]);e.preventDefault();viewer(l[(l.indexOf(ui.vw)+k+l.length)%l.length])});
document.addEventListener("click",e=>{const d=$(".w-dd[open]");if(d&&!d.contains(e.target))d.open=false;if(e.target===$("#view"))$("#view").close()});
/* The demo menu also closes with Escape, or when the keyboard moves past it */
document.addEventListener("keydown",e=>{const d=$(".w-dd[open]");if(e.key==="Escape"&&d){d.open=false;d.querySelector("summary").focus()}});
document.addEventListener("focusout",e=>{const d=$(".w-dd[open]");if(d&&e.relatedTarget&&!d.contains(e.relatedTarget))d.open=false});
/* Marks the section you are reading in the navigation */
let SPY=null;const siteSpy=()=>{SPY?.disconnect();const set=id=>$$(".w-nav nav a").forEach(a=>a.getAttribute("href")==="#"+id?a.setAttribute("aria-current","true"):a.removeAttribute("aria-current"));SPY=new IntersectionObserver(es=>es.forEach(x=>x.isIntersecting&&set(x.target.id)),{rootMargin:"-45% 0px -54% 0px"});$$("main.w>section[id]").forEach(s=>SPY.observe(s))};
/* Portal links from before the demo had its own page, such as #teacher-register. index.html does the same on first load */
const toDemo=()=>{const old=Object.hasOwn(ROLE,location.hash.slice(1).split("-")[0]);if(old)location.replace(DEMO+location.search+location.hash);return old};
const siteAt=()=>{const s=location.hash.length>1&&document.getElementById(location.hash.slice(1));if(s)s.scrollIntoView({behavior:"instant"})};
ACT.menu=()=>{$("#menu").innerHTML=`<div class="row bt"><h2>Menu</h2><button class="btn s" ${X("closemenu")}>Close</button></div><div class="mt"><a href="#home">Home</a>${SECS.map(([k,t])=>`<a href="#${k}">${t}</a>`).join("")}</div><h3>Live platform</h3><a href="app/index.html">Sign in or try it live</a><h3>Interactive demo</h3><a href="${DEMO}">See all portals</a>${Object.keys(ROLE).map(k=>`<a class="w-mp" data-r="${k}" ${to(k)}>${ROLE[k].l}</a>`).join("")}`;$("#menu").showModal()};
ACT.closemenu=()=>$("#menu").close();ACT.close=()=>closeD();
/* index.html already holds a ready-made copy of the homepage, so that it shows at once and search engines can read it.
   This replaces the copy only if it is out of date. After changing the homepage, run tools/refresh-homepage.ps1 to update the copy.
   Shared code calls render() after forms. The website has nothing to redraw then */
let DRAWN=false;function render(){if(DRAWN)return;DRAWN=true;const t=document.createElement("template"),r=$("#root");t.innerHTML=home();if(r.innerHTML!==t.innerHTML)r.innerHTML=t.innerHTML;siteSpy()}
addEventListener("hashchange",()=>{if(toDemo())return;closeD();$("#view").open&&$("#view").close();$("#menu").open&&$("#menu").close()});
if(!toDemo()){render();siteAt()}
