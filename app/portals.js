"use strict";
/* The pages for each role that are not in app.js. Loaded after app.js, whose small tools it uses. */

/* ---------- Tools for these pages ---------- */
const HINT={pretend:"This part is switched off in the pretend school.",bad_code:"This code does not work. It may be used already or too old. Ask for a new one.",quiz_used:"Learners have handed this in, so it cannot be removed.",reset_elsewhere:"You cannot reset this account. It belongs to a principal, a district official or someone who is also at another school. Ask Umkhondo admin.",yourself:"You cannot do this to your own account. Ask a colleague.",many_tickets:"You have many open questions already. Please wait for an answer, or write more under one of them.",no_adviser:"Your school has no career adviser on Umkhondo yet.",no_practice:"This practice or match is not on any more. Open the page again.",reminded:"Already sent today.",still_here:"This learner is still in a class. First choose Not in a class.",wrong_no:"The admission number is not right. Nothing was deleted."};
const dbErr=e=>HINT[e.hint]||(e.code==="42501"?"You may no longer have access to this.":e.code==="23505"?"This one is there already.":problem(e));
/* A page: fetch, then draw. fn gets a check for "the person has moved on" */
const pageOf=(title,fn)=>async function again(){const me=++run,late=()=>me!==run;try{await fn(late,again)}catch(e){if(!late())tryAgain(title,e,again)}};
const box=(b,t)=>el("div",{class:"stat"},el("b",{},b),el("span",{},t));
const pct=v=>v==null?"–":v+"%";
const panel=(title,...kids)=>el("section",{class:"p"},title?el("h2",{},title):null,...kids);
const none=t=>el("p",{class:"soft"},t);
const line=(main,sub,...right)=>el("div",{class:"it f"},el("div",{class:"grow"},el("b",{},main),sub?el("div",{class:"soft small"},sub):null),...right);
const shortDay=d=>new Date(d+"T12:00").toLocaleDateString("en-ZA",{weekday:"short",day:"numeric",month:"short"});
const addDays=(d,n)=>{const x=new Date(d+"T12:00Z");x.setUTCDate(x.getUTCDate()+n);return x.toISOString().slice(0,10)};
/* A button that does one thing. do_ returns {error} */
const act=(label,do_,done,again,ask,cls="btn s")=>{const b=el("button",{class:cls,type:"button",onclick:async()=>{if(ask&&!confirm(ask))return;b.disabled=true;
 try{const{data,error}=await do_();if(error||(Array.isArray(data)&&!data.length)){toast(error?dbErr(error):"You may no longer have access to this.");b.disabled=false;return}if(done)toast(done);await again()}catch(e){toast(problem(e));b.disabled=false}}},label);return b};
/* A fold-out form. send returns {error} */
const adder=(title,send,again,...fields)=>el("details",{class:"p"},el("summary",{},el("b",{},title)),form(async f=>{const{error}=await send(f);if(error)return dbErr(error);toast("Added");await again()},"Add",...fields));
const area=(label,at)=>el("label",{class:"l"},label,el("textarea",{rows:3,...at}));
const pick=(label,name,opts,val)=>el("label",{class:"l"},label,el("select",{name},opts.map(([v,t])=>el("option",{value:v,selected:v===val},t))));
const TX={pattern:".*\\S.*",title:"Type something here"};
const v=(f,k)=>String(f.get(k)??"").trim();
/* A heading that starts with # is a column of numbers */
const table=(heads,rows)=>{const c=i=>({class:String(heads[i]).startsWith("#")?"n":null});return el("div",{class:"tw"},el("table",{},el("thead",{},el("tr",{},heads.map((h,i)=>el("th",c(i),c(i).class?h.slice(1):h)))),el("tbody",{},rows.map(r=>el("tr",{},r.map((x,i)=>el("td",c(i),x)))))))};

/* The school a principal, coach or adviser is looking at */
const SC={id:""};
const mySchools=()=>jobs.filter(j=>j.role===role).map(j=>[j.school_id,j.schools?.name??"School"]);
const theSchool=()=>{const a=mySchools();if(!a.some(s=>s[0]===SC.id))SC.id=a[0][0];return a.find(s=>s[0]===SC.id)};
const schoolRow=again=>mySchools().length>1?el("div",{class:"row mb tools"},pickOne("School",SC,"id",mySchools(),again)):null;
/* Shows a new code once. It cannot be shown again, because only a fingerprint is kept */
const codeBox=el("div",{class:"note",role:"status"});
const resetCode=(id,n)=>makeCode("Reset password",{p_user:id},n,"make_reset_code",`${n} can choose a new password with this code. Check that you are giving it to the right person. It works once, for 24 hours, and is not shown again. They open the sign-in page and choose “I have a reset code”.`);
const makeCode=(label,args,who,fn="make_code",how="Write it down or send it to that person only. It works once, for 14 days, and is not shown again. They open the sign-in page and choose “I have a code”.")=>{const b=el("button",{class:"btn s",type:"button",onclick:async()=>{b.disabled=true;const{data,error}=await db.rpc(fn,args);b.disabled=false;if(error)return toast(dbErr(error));
 codeBox.replaceChildren(el("b",{},"Code for "+who),el("p",{class:"key mt"},data),el("p",{class:"small mt"},how));
 root.querySelector("h1").closest(".hd,.band").after(codeBox);codeBox.scrollIntoView({block:"center"})}},label);return b};

/* ---------- Principal ---------- */
PAGE.school=pageOf("Dashboard",async(late,again)=>{const[id,name]=theSchool(),ids=classes.filter(c=>c.school_id===id).map(c=>c.id),[a,b,c]=await Promise.all([db.rpc("school_summary",{p_school:id}),db.from("district_actions").select("id,title,person,due,done_on,outcome").eq("school_id",id).order("due"),db.rpc("class_health",{p_classes:ids})]);
 if(late())return;const[help,todo,umk]=await Promise.all([helpPart(again),waitingFor(),fromUmkhondo(id,again)]);if(late())return;const s=ok(a),acts=ok(b),h=ok(c),open=s.classes.filter(c=>c.learners&&!c.taken),n=s.classes.filter(c=>c.learners).length;
 show("Dashboard",band(myName(),greet(),`${name}, ${longDay(today())}`),schoolRow(again),
  el("div",{class:"stats"},tile(pct(s.attendance),"Attendance, last 30 days","register","See the registers"),tile(`${n-open.length}/${n}`,"Registers in today",jump("regs"),"See classes",open.length>0),tile(pct(h.average),"Average mark","marks","See the mark book"),tile(String(s.learners),"Learners","learners","Find a learner"),tile(String(s.notes),"Absences reported for today","register","Open the registers")),
  help,umk,el("div",{class:"g2"},todo,el("section",{class:"p",id:"regs"},el("h2",{},"Today's registers"),el("p",{class:"soft"},!s.classes.length?"Add your first class under Classes.":open.length?`${open.length} of ${s.classes.length} classes have no register yet today.`:"Every register is in."),
    s.classes.map(c=>line("Grade "+c.name,`${c.learners} learners. Attendance over 30 days: ${pct(c.attendance)}`,el("span",{class:"tag "+(c.taken?"g":"w")},c.taken?(c.away?c.away+" away":"All here"):"No register yet"),el("button",{class:"btn s",type:"button",onclick:()=>{R.cls=c.id;R.day=today();nav(role,"register")}},"Open")))),
   checkIn(h),
   acts.length?panel("From the district",acts.map(x=>line(x.title,`${x.person?x.person+". ":""}By ${longDay(x.due)}${x.outcome?". "+x.outcome:""}`,x.done_on?el("span",{class:"tag g"},"Done"):act("Mark as done",()=>db.from("district_actions").update({done_on:today()}).eq("id",x.id).select("id"),"Marked as done",again)))):null))});

/* ---------- Teacher ---------- */
PAGE.home=pageOf("Dashboard",async(late,again)=>{const ids=classes.map(c=>c.id),wd=new Date(today()+"T12:00").getDay(),sch=[...new Set(jobs.filter(j=>j.role==="teacher").map(j=>j.schools.name))].join(", "),top=band(myName(),greet(),`${longDay(today())}. ${sch}`);
 if(!ids.length)return show("Dashboard",top,panel("Your classes",none("You are not linked to a class yet. Ask the principal to add you under Classes.")));
 const[a,b,c,d,lp,th,sp]=await Promise.all([db.from("attendance").select("class_id").eq("day",today()).in("class_id",ids),db.from("absence_notes").select("learner_id,reason,learners(first_name,last_name,enrolments(class_id,left_on))").lte("from_day",today()).gte("to_day",today()),db.from("timetable").select("class_id,period,subject").in("class_id",ids).eq("weekday",wd),db.rpc("class_health",{p_classes:ids}),plansOf(),threadsQ(),db.rpc("practices_today",{p_classes:ids})]);
 if(late())return;const got=new Set(ok(a).map(x=>x.class_id)),nm=i=>classes.find(c=>c.id===i),told=ok(b).map(x=>({...x,cls:x.learners?.enrolments.find(e=>!e.left_on&&ids.includes(e.class_id))?.class_id})).filter(x=>x.cls),plan=ok(c).filter(x=>x.subject&&nm(x.class_id)?.subjects.includes(x.subject)).sort((x,y)=>x.period-y.period),h=ok(d),help=await helpPart(again),cov=await myCover(),wait=myThreads(ok(th)).filter(t=>t.waits).length,ready_=pairList().map(([p,t])=>[t,lp.find(x=>x.class_id+"|"+x.subject===p&&!x.done)]).filter(x=>x[1]);if(late())return;
 const reg=i=>el("button",{class:"btn s",type:"button",onclick:()=>{R.cls=i;R.day=today();nav(role,"register")}},"Register");
 show("Dashboard",top,quick(["register","Take register"],["photo","Photo to marks"],["plans","Lesson plans"],["marks","Mark book"],["inbox",wait?`Inbox (${wait})`:"Inbox"],["notices","Send notice"]),
  el("div",{class:"stats"},tile(`${ids.filter(i=>got.has(i)).length}/${ids.length}`,"Registers done today","register","Open register",ids.some(i=>!got.has(i))),tile(String(told.length),"Absences reported by parents",jump("told"),"See who"),tile(String(h.count),"Learners to check in with",jump("check"),"See who"),tile(pct(h.average),"Average mark","marks","See the mark book")),
  help,cov,el("div",{class:"g2"},panel("My plan for today",plan.length?plan.map(x=>el("div",{class:"line"},el("b",{},String(x.period)),el("div",{class:"row bt"},el("span",{},`Grade ${nm(x.class_id).name}, ${x.subject}`),reg(x.class_id)))):none(wd===0||wd===6?"No lessons today. It is the weekend.":"No lessons are on the timetable for today."),sportLines(ok(sp))),
   panel("Get ready for",ready_.length?ready_.slice(0,6).map(([t,x])=>el("div",{class:"it"},el("b",{},x.topic),el("div",{class:"soft small"},`${t}, week ${x.week}`),x.prepare?el("p",{class:"pre small mt"},x.prepare):null)):[none("Your next topics show here."),el("p",{class:"mt"},el("button",{class:"btn s",type:"button",onclick:()=>nav(role,"plans")},"Add lesson plans"))]),
   el("section",{class:"p",id:"told"},el("h2",{},"Away today, says the parent"),told.length?told.map(x=>person(full(x.learners),full(x.learners),`Grade ${nm(x.cls).name}. ${x.reason}`,reg(x.cls))):none("No messages from parents for today.")),
   el("div",{id:"check"},checkIn(h))))});

const Q={q:""};
PAGE.learners=pageOf("Learners",async(late,again)=>{const[id,name]=theSchool(),q=Q.q.replace(/[^\p{L}\p{N} '\-]/gu,"").trim();
 let r=db.from("learners").select("id,first_name,last_name,admission_no,user_id,enrolments(class_id,left_on),guardians(user_id,profiles(full_name))",{count:"exact"}).eq("school_id",id).order("last_name").order("first_name").limit(100);
 for(const w of q.split(/\s+/).filter(Boolean).slice(0,3))r=r.or(`first_name.ilike."%${w}%",last_name.ilike."%${w}%",admission_no.ilike."${w}%"`);
 const res=await r;if(late())return;const ls=ok(res),mine=classes.filter(c=>c.school_id===id),opts=mine.map(c=>[c.id,"Grade "+c.name]);
 show("Learners",head("Learners",`${name}. ${res.count} ${q?"found":"in total"}${res.count>100?", first 100 shown":""}`),schoolRow(again),
  mine.length?adder("Add a learner",f=>db.rpc("add_learner",{p_class:v(f,"class"),p_admission_no:v(f,"no"),p_first:v(f,"first"),p_last:v(f,"last")}),again,field("First name",{name:"first",maxlength:80,...TX}),field("Last name",{name:"last",maxlength:80,...TX}),field("Admission number",{name:"no",maxlength:30,...TX}),pick("Class","class",opts)):panel("",none("Add a class first, under Classes.")),
  el("section",{class:"p"},el("form",{class:"row mb",role:"search",onsubmit:e=>{e.preventDefault();Q.q=new FormData(e.target).get("q");again()}},el("input",{class:"in",type:"search",name:"q",value:Q.q,"aria-label":"Find a learner",placeholder:"Name or admission number"}),el("button",{class:"btn",type:"submit"},"Find")),
   ls.length?ls.map(l=>{const now=l.enrolments.find(e=>!e.left_on)?.class_id||"",old=now&&!opts.some(o=>o[0]===now);
    return person(full(l),full(l),`Number ${l.admission_no}. ${l.guardians.length?l.guardians.length+(l.guardians.length>1?" parents":" parent")+" linked":"No parent linked"}${l.user_id?". Has own account":""}`,
     el("select",{class:"in fit","aria-label":"Class of "+full(l),onchange:async e=>{const to=e.target.value||null,t=e.target;if(!to){t.value=old?"old":now;return askLeave(l,now,again)}if(!confirm(`Move ${full(l)} to ${t.selectedOptions[0].text}?`)){t.value=old?"old":now;return}
       t.disabled=true;const{error}=await db.rpc("move_learner",{p_learner:l.id,p_class:to});toast(error?dbErr(error):"Saved");again()}},old?el("option",{value:"old",selected:true,disabled:true},"Class of an earlier year"):null,opts.map(([x,t])=>el("option",{value:x,selected:x===now},t)),el("option",{value:"",selected:!now},"Not in a class")),
     makeCode("Parent code",{p_kind:"parent",p_learner:l.id},"a parent of "+full(l)),l.user_id?null:makeCode("Learner code",{p_kind:"learner",p_learner:l.id},full(l)),l.user_id||l.guardians.length?el("details",{class:"wide"},el("summary",{class:"small"},"Forgotten password"),l.user_id?line(full(l),"Learner",resetCode(l.user_id,full(l))):null,l.guardians.map(g=>{const n=g.profiles?.full_name||"Parent";return line(n,"Parent",g.user_id===user.id?el("span",{class:"tag"},"You"):resetCode(g.user_id,n))})):null,el("details",{class:"wide"},el("summary",{class:"small"},"Their information"),line("Download a copy","Everything you may read about this learner, in one file.",copyBtn(l,"Download","btn s")),line("Delete for good","Only when the school may no longer keep it.",small("Delete",forget(l,again)))))}):none(q?"Nobody found with that name.":"No learners yet.")))});

PAGE.classes=pageOf("Classes",async(late,again)=>{const[id,name]=theSchool(),year=+today().slice(0,4),[c,m]=await Promise.all([db.from("classes").select("id,name,grade,year,class_teachers(user_id,subject,is_class_teacher),enrolments(count)").eq("school_id",id).is("enrolments.left_on",null).gte("year",year-1).order("year",{ascending:false}).order("grade").order("name"),
  db.from("memberships").select("user_id,active,profiles(full_name)").eq("school_id",id).eq("role","teacher")]);
 if(late())return;const cs=ok(c),ts=ok(m),nm=x=>ts.find(t=>t.user_id===x)?.profiles?.full_name||(x===user.id?"You":"Teacher"),opts=ts.filter(t=>t.active).map(t=>[t.user_id,nm(t.user_id)]);
 const redo=async()=>{classes=await myClasses();await again()};
 show("Classes",head("Classes and teachers",name),schoolRow(again),
  adder("Add a class",f=>db.from("classes").insert({school_id:id,name:v(f,"name"),grade:+f.get("grade"),year:+f.get("year")}),redo,field("Class name",{name:"name",maxlength:20,placeholder:"For example: 9B",...TX}),pick("Grade","grade",Array.from({length:13},(_,g)=>[g,g?"Grade "+g:"Grade R"]),9),pick("Year","year",[[year,year],[year+1,year+1]],year)),
  opts.length?null:panel("",none("To link teachers to classes, first invite them under Staff.")),
  cs.map(x=>panel(`Grade ${x.name}, ${x.year}`,el("p",{class:"soft"},`${x.enrolments[0]?.count??0} learners`),
   x.class_teachers.map(t=>line(t.subject,nm(t.user_id)+(t.is_class_teacher?", class teacher":""),act("Remove",()=>db.from("class_teachers").delete().eq("class_id",x.id).eq("user_id",t.user_id).eq("subject",t.subject).select("class_id"),"Removed",redo,`Remove ${nm(t.user_id)} from ${t.subject} in ${x.name}?`))),
   opts.length?el("details",{class:"mt"},el("summary",{},"Add a teacher or subject"),form(async f=>{const{error}=await db.from("class_teachers").insert({class_id:x.id,school_id:id,user_id:v(f,"who"),subject:v(f,"subject"),is_class_teacher:!!f.get("ct")});if(error)return dbErr(error);toast("Added");await redo()},"Add",pick("Teacher","who",opts),field("Subject",{name:"subject",maxlength:60,placeholder:"For example: Mathematics",...TX}),el("label",{class:"ck"},el("input",{type:"checkbox",name:"ct"}),"This is the class teacher"))):null)))});

const ROLE_NAME={principal:"Principal",teacher:"Teacher",coach:"Coach",adviser:"Career adviser"};
PAGE.staff=pageOf("Staff",async(late,again)=>{const[id,name]=theSchool(),r=await db.from("memberships").select("user_id,role,active,profiles(full_name)").eq("school_id",id),vac=await vacantPart(id,again);if(late())return;const ms=ok(r).sort((a,b)=>b.active-a.active||(a.profiles?.full_name||"").localeCompare(b.profiles?.full_name||""));
 show("Staff",head("Staff",name),schoolRow(again),panel("Invite someone",el("p",{class:"soft"},"Make a code and give it to that person. They use it once to join your school."),el("div",{class:"row mt"},Object.entries(ROLE_NAME).map(([k,t])=>makeCode(t+" code",{p_kind:k,p_school:id},"a "+t.toLowerCase())))),
  panel("People",ms.map(m=>{const n=m.profiles?.full_name||(m.user_id===user.id?"You":"No name"),sw=a=>()=>db.rpc("set_staff",{p_school:id,p_user:m.user_id,p_role:m.role,p_active:a});
   return person(n,n,ROLE_NAME[m.role]+(m.active?"":". Switched off"),m.user_id===user.id||m.role==="principal"?null:resetCode(m.user_id,n),m.user_id===user.id?el("span",{class:"tag"},"You"):m.active?act("Switch off",sw(false),"Switched off",again,`Stop ${n} from opening the school's information as ${ROLE_NAME[m.role].toLowerCase()}?`):act("Switch on",sw(true),"Switched on",again))})),vac)});

/* ---------- Timetable: the principal fills it in, everyone else reads it ---------- */
const TT={cls:""},WD=["Mon","Tue","Wed","Thu","Fri"];
const kidClass=k=>k.enrolments.find(e=>!e.left_on);
/* The week of one learner, with the times the school set */
const famWeek=async(late,again)=>{const k=theKid(),c=kidClass(k)?.class_id,[r,soon,staff]=await Promise.all([c?db.from("timetable").select("weekday,period,subject").eq("class_id",c).neq("subject",""):{data:[]},comingUp(k),staffOf(k)]);if(late())return;const at=Object.fromEntries(ok(r).map(x=>[x.weekday+"|"+x.period,x.subject])),n=Math.max(0,...r.data.map(x=>x.period)),times=k.schools?.times||[],wd=new Date(today()+"T12:00").getDay(),t=hhmm(),cur=times.findLastIndex((x,i)=>i<n&&x<=t)+1;
 show("Timetable and calendar",mineHead("Timetable and calendar",k,again),el("div",{class:"g2"},role==="parent"?comingPanel(soon):null,panel(role==="parent"?"This week":"My week",n?el("div",{class:"tw"},el("table",{class:"tt"},el("thead",{},el("tr",{},el("th",{}),WD.map(d=>el("th",{},d.slice(0,3))))),el("tbody",{},Array.from({length:n},(_,i)=>el("tr",{},el("th",{},times[i]||String(i+1)),WD.map((_,d)=>{const s=at[`${d+1}|${i+1}`];return el("td",{class:d+1===wd&&i+1===cur?"now":""},s?[short(s),el("br"),el("span",{class:"small soft"},staff(s).split(" ").at(-1))]:"")})))))):none("The timetable has not been filled in yet.")),role==="parent"?null:comingPanel(soon)))};
PAGE.timetable=pageOf("Timetable",async(late,again)=>{if(isFam())return famWeek(late,again);const fam=false,mineOnly=role==="teacher";let ids,title,top=null,c;
 if(fam){const k=theKid();ids=[kidClass(k)?.class_id].filter(Boolean);title=full(k);top=kidRow(again)}
 else if(mineOnly){ids=classes.map(x=>x.id);title="My week"}
 else{c=theClass(TT);ids=[c.id];title="Grade "+c.name;top=el("div",{class:"row mb tools"},pickOne("Class",TT,"cls",classes.map(x=>[x.id,"Grade "+x.name]),again))}
 const rows=ids.length?ok(await db.from("timetable").select("class_id,weekday,period,subject").in("class_id",ids).limit(1000)):[],soon=fam?await comingUp(theKid()):null,build=c?await ttBuilder(c,again):null;if(late())return;
 const at={};for(const r of rows){if(!r.subject)continue;const x=classes.find(y=>y.id===r.class_id);if(mineOnly&&!x?.subjects.includes(r.subject))continue;const k=r.weekday+"|"+r.period;at[k]=(at[k]?at[k]+", ":"")+(mineOnly?`${x.name} ${r.subject}`:r.subject)}
 let s=null,cell=k=>at[k]||"";
 if(c){load("tt|"+c.id,at);s=saver("Save timetable",()=>"",rs=>db.from("timetable").upsert(rs.map(([k,x])=>({class_id:c.id,school_id:c.school_id,weekday:+k[0],period:+k[2],subject:(x||"").trim()})),{onConflict:"class_id,weekday,period"}).select("class_id"),"Timetable saved");
  cell=k=>el("input",{class:"in",list:"subjects",maxlength:60,"aria-label":`${WD[k[0]-1]}, period ${k[2]}`,value:work.now[k]??"",oninput:e=>{work.now[k]=e.target.value;s.sync()}})}
 const ps=c?8:Math.max(0,...Object.keys(at).map(k=>+k[2]));
 show("Timetable",head(fam?"Timetable and calendar":mineOnly?"My timetable":"Timetable",title),top,build,c?el("datalist",{id:"subjects"},c.subjects.map(x=>el("option",{value:x}))):null,
  panel("",c&&role==="principal"?timesPart(c.school_id,again):null,ps?el("div",{class:"tt"+(c?" ed":"")},table(["",...WD],Array.from({length:ps},(_,i)=>[el("b",{},String(i+1)),...WD.map((_,d)=>cell(`${d+1}|${i+1}`))]))):none("The timetable has not been filled in yet."),s?.bar),soon?comingPanel(soon):null);
 s?.sync()});

/* The principal says when each period starts. Families and teachers see the time instead of a number */
const timesPart=(id,again)=>{const box_=el("p",{class:"mb"},small("Times of the lessons",async()=>{const{data,error}=await db.from("schools").select("times").eq("id",id).single();if(error)return toast(dbErr(error));const now=data.times;
 ask("Times of the lessons",async f=>{const l=Array.from({length:8},(_,i)=>v(f,"t"+i)),n=l.findLastIndex(Boolean)+1;if(l.slice(0,n).some(x=>!x))return"Fill in every period up to the last one.";if(l.slice(1,n).some((x,i)=>x<=l[i]))return"Each period must start later than the one before.";const{error:e}=await db.rpc("set_times",{p_school:id,p_times:l.slice(0,n)});if(!e)for(const k of family)if(k.school_id===id&&k.schools)k.schools.times=l.slice(0,n);return e},"Save","Saved. Learners and parents see the times",again,el("p",{class:"soft"},"When does each period start? Leave the ones you do not use empty."),Array.from({length:8},(_,i)=>el("label",{class:"l"},"Period "+(i+1),el("input",{type:"time",name:"t"+i,value:now[i]||""}))))}));return box_};

/* ---------- Notices ---------- */
PAGE.notices=pageOf("Notices",async(late,again)=>{if(role==="parent")return famNotices(late,again);const r=await db.from("notices").select("id,title,body,day,place,created_at,created_by,class_id,school_id,classes(name),schools(name)").order("created_at",{ascending:false}).limit(60);const slips=role==="teacher"||role==="principal"?await slipPart(again):null;if(late())return;
 const fam=role==="learner",kidIn=new Set(kids.map(k=>kidClass(k)?.class_id)),sch=new Set(fam?kids.map(k=>k.school_id):jobs.filter(j=>j.role===role).map(j=>j.school_id));
 const ns=ok(r).filter(n=>sch.has(n.school_id)&&(!n.class_id||(fam?kidIn.has(n.class_id):true)));
 const to=role==="principal"?[["","The whole school"],...classes.filter(c=>c.school_id===theSchool()[0]).map(c=>[c.id,"Grade "+c.name])]:role==="teacher"?classes.map(c=>[c.id,"Grade "+c.name]):[];
 show("Notices",head(slips?"Notices and slips":role==="learner"?"All school news":"Notices","The newest first"),role==="principal"?schoolRow(again):null,
  to.length?adder("Write a notice",f=>{const c=v(f,"to")||null;return db.from("notices").insert({class_id:c,school_id:c?classes.find(x=>x.id===c).school_id:theSchool()[0],title:v(f,"title"),body:v(f,"body"),day:v(f,"day")||null,place:v(f,"place")})},again,pick("For","to",to),field("Heading",{name:"title",maxlength:120,...TX}),area("Message",{name:"body",maxlength:2000}),el("label",{class:"l"},"Day of the event, to show it in the calendar (optional)",el("input",{name:"day",type:"date"})),el("label",{class:"l"},"Time and place of the event (optional)",el("input",{name:"place",maxlength:120,placeholder:"17:00, school hall"}))):null,
  slips,panel(slips?"Notices":"",ns.length?ns.map(n=>el("article",{class:"it"},el("div",{class:"row bt"},el("h2",{},n.title),el("span",{class:"tag"},n.classes?"Grade "+n.classes.name:"Whole school")),el("p",{class:"soft small"},`${n.schools?.name??""}. ${longDay(n.created_at.slice(0,10))}`),n.day?el("p",{class:"mt"},tag("On "+longDay(n.day)+(n.place?", "+n.place:""),"w")):null,n.body?el("p",{class:"mt pre"},n.body):null,
   role==="principal"||(role==="teacher"&&n.created_by===user.id)?el("p",{class:"mt"},act("Remove",()=>db.from("notices").delete().eq("id",n.id).select("id"),"Removed",again,"Remove this notice for everyone?")):null)):none("No notices yet.")))});

/* ---------- Homework ---------- */
const H={pair:""};
PAGE.homework=pageOf("Homework",async(late,again)=>{if(isFam())return famHomework(late,again);
 const pairs=classes.flatMap(c=>c.subjects.map(s=>[c.id+"|"+s,`Grade ${c.name}, ${s}`]));
 const hs=ok(await db.from("homework").select("id,class_id,subject,title,details,due,kind,homework_done(count)").in("class_id",classes.map(c=>c.id)).gte("due",addDays(today(),-14)).order("due",{ascending:false}).limit(200)).filter(h=>pairs.some(p=>p[0]===h.class_id+"|"+h.subject)),quiz=await quizPanel(pairs,again);if(late())return;
 show("Homework",head("Homework and quizzes","Parents and learners see this straight away"),
  adder("Set homework or a test",f=>{H.pair=v(f,"pair");const[c,...s]=H.pair.split("|");return db.from("homework").insert({class_id:c,school_id:classes.find(x=>x.id===c).school_id,subject:s.join("|"),title:v(f,"title"),details:v(f,"details"),due:v(f,"due"),kind:v(f,"kind")})},again,pick("What is it?","kind",Object.entries(KIND)),pick("Class and subject","pair",pairs,H.pair),field("What to do",{name:"title",maxlength:120,...TX}),area("Details",{name:"details",maxlength:2000}),field("Due on",{name:"due",type:"date",min:today(),value:addDays(today(),1)})),quiz,
  panel("Homework and tests",hs.length?hs.map(h=>line(`Grade ${classes.find(c=>c.id===h.class_id).name}, ${h.subject}: ${h.title}`,`${KIND[h.kind]}, ${longDay(h.due)}. ${h.kind==="test"||h.kind==="exam"?"":(h.homework_done[0]?.count??0)+" say it is done"}${h.details?". "+h.details:""}`,act("Remove",()=>db.from("homework").delete().eq("id",h.id).select("id"),"Removed",again,"Remove this homework?"))):none("No homework in the last two weeks.")))});

/* ---------- Absence notes from parents, inside the family page ---------- */
/* A parent says a child will be away. The register of the teacher confirms it */
const absTag=(n,at)=>{const s=at[n.from_day];return n.from_day>today()?tag("Reported","w"):s==="absent"?tag("Confirmed by teacher","g"):s==="late"?tag("Came late","b"):s==="present"?tag("Marked present","b"):tag("Waiting for the register","w")};
const ABS=["Ill","Appointment","Family matter","Bereavement","Religious observance","Other"];
const reportAbsence=(k,again)=>ask("Report an absence",async f=>{const x=kids.find(y=>y.id===v(f,"k")),a=v(f,"from"),b=v(f,"to")||a,n=v(f,"note");if(b<a)return"The last day must be on or after the first day.";if(b>addDays(a,60))return"Please report at most 60 days at a time.";
 const had=await db.from("absence_notes").select("id").eq("learner_id",x.id).lte("from_day",b).gte("to_day",a).limit(1);if(had.error)return had.error;if(had.data.length)return`${x.first_name} is already reported away then. To change it, open Attendance and take it back first.`;
 return(await db.from("absence_notes").insert({learner_id:x.id,school_id:x.school_id,from_day:a,to_day:b,reason:v(f,"why")+(n?". "+n:"")})).error},"Send to the school","Sent. The teacher will confirm it in the register",again,pick("Child","k",kids.map(x=>[x.id,full(x)]),k.id),el("div",{class:"g2 flat"},field("First day",{name:"from",type:"date",value:today(),min:addDays(today(),-14)}),field("Last day",{name:"to",type:"date",value:today(),min:addDays(today(),-14)})),pick("Reason","why",ABS.map(x=>[x,x])),area("Note to the teacher (optional)",{name:"note",maxlength:270,rows:2}));
const absBtn=(k,again)=>el("button",{class:"btn o",type:"button",onclick:()=>reportAbsence(k,again)},ic("user-x"),"Report an absence");
const absencePart=(k,notes,again,at)=>panel("Absences you reported",el("p",{class:"soft"},"An absence counts as excused once the teacher confirms it in class."),notes.length?notes.map(n=>el("div",{class:"it row bt"},el("span",{},`${shortDay(n.from_day)}${n.to_day===n.from_day?"":" to "+shortDay(n.to_day)}: ${n.reason.split(". ")[0]}`),el("span",{class:"row"},absTag(n,at),n.created_by===user.id&&n.to_day>=today()&&!at[n.from_day]?act("Take back",()=>db.from("absence_notes").delete().eq("id",n.id).select("id"),"Taken back",again):null))):none("Nothing here yet."),el("div",{class:"mt"},absBtn(k,again)));

/* ---------- Career guidance ---------- */
const ST={planning:"Planning",sent:"Submitted",accepted:"Offer received",declined:"Unsuccessful"};
const closes=d=>d?`Closes ${longDay(d)}`:"No closing date";

/* ---------- Joining with a code ---------- */
const joinPage=()=>show("Join your school",card(el("h1",{},"Join your school"),el("p",{class:"soft"},"Use the code your school gave you. If you already have an account, sign in first and choose “Use a code”."),
 form(async f=>{const email=v(f,"email"),password=f.get("password");let r,j={};
  try{r=await fetch(CONFIG.url+"/functions/v1/join",{method:"POST",headers:{"content-type":"application/json",apikey:CONFIG.key},body:JSON.stringify({code:v(f,"code"),name:v(f,"name"),email,password})});j=await r.json()}catch{return problem({message:"network"})}
  if(!r.ok)return{code:HINT.bad_code,exists:"This email already has an account. Sign in, then choose “Use a code”.",password:"Choose a longer or less common password, with at least 10 characters.",input:"Please check the code, your name and your email."}[j.error]||problem({});
  const{error}=await db.auth.signInWithPassword({email,password});if(error){signIn();toast("Your account is ready. Please sign in.");return}await start()},"Create my account",
  field("Code",{name:"code",maxlength:20,autocomplete:"off",autocapitalize:"characters",placeholder:"XXXX-XXXX-XXXX"}),field("Your name and surname",{name:"name",maxlength:100,autocomplete:"name",...TX}),field("Email",{name:"email",type:"email",autocomplete:"username"}),field("Choose a password, at least 10 characters",{name:"password",type:"password",minlength:10,maxlength:72,autocomplete:"new-password"})),
 el("p",{class:"mt"},el("button",{class:"lk",type:"button",onclick:()=>signIn()},"Back to sign in"))));
const askTwice=()=>[field("New password, at least 10 characters",{name:"password",type:"password",minlength:10,maxlength:72,autocomplete:"new-password"}),field("The same password again",{name:"again",type:"password",maxlength:72,autocomplete:"new-password"})];
const TWICE="The two passwords are not the same.",WEAK="Choose a longer or less common password, with at least 10 characters.";
const resetPage=()=>show("New password",card(el("h1",{},"Choose a new password"),el("p",{class:"soft"},"Use the reset code from your school office. It works for 24 hours."),
 form(async f=>{if(f.get("password")!==f.get("again"))return TWICE;let r,j={};
  try{r=await fetch(CONFIG.url+"/functions/v1/reset",{method:"POST",headers:{"content-type":"application/json",apikey:CONFIG.key},body:JSON.stringify({code:v(f,"code"),password:f.get("password")})});j=await r.json()}catch{return problem({message:"network"})}
  if(!r.ok)return{code:HINT.bad_code,password:WEAK}[j.error]||problem({});signIn();toast("Password changed. Please sign in.")},"Save new password",
  field("Reset code",{name:"code",maxlength:20,autocomplete:"off",autocapitalize:"characters",placeholder:"XXXX-XXXX-XXXX"}),askTwice()),
 el("p",{class:"mt"},el("button",{class:"lk",type:"button",onclick:()=>signIn()},"Back to sign in"))));
/* Asks for the old password too, so nobody can change it on a computer that was left signed in */
const newPassword=()=>{run++;page="";show("Change password",card(el("h1",{},"Change password"),form(async f=>{if(f.get("password")!==f.get("again"))return TWICE;
  const check=supabase.createClient(CONFIG.url,CONFIG.key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false,storageKey:"check"}}),a=await check.auth.signInWithPassword({email:user.email,password:f.get("old")});
  if(a.error)return a.error.status===400?"Your current password is not right.":a.error.status===429?"Too many tries. Wait a few minutes, then try again.":problem(a.error);await check.auth.signOut({scope:"local"});
  const{error}=await db.auth.updateUser({password:f.get("password")});if(error)return error.code==="weak_password"?WEAK:error.code==="same_password"?"That is your current password. Choose a new one.":problem(error);toast("Password changed");await start()},"Save new password",field("Current password",{name:"old",type:"password",autocomplete:"current-password"}),askTwice()),
 el("p",{class:"mt"},el("button",{class:"lk",type:"button",onclick:()=>start()},"Back"))))};
const useCode=()=>{run++;page="";show("Use a code",card(el("h1",{},"Use a code"),el("p",{class:"soft"},"Add another school, role or child to your account."),form(async f=>{const{error}=await db.rpc("use_code",{p_code:v(f,"code")});if(error)return dbErr(error);toast("Added to your account");await start()},"Use this code",field("Code",{name:"code",maxlength:20,autocomplete:"off",placeholder:"XXXX-XXXX-XXXX"})),el("p",{class:"mt"},el("button",{class:"lk",type:"button",onclick:()=>start()},"Back"))))};
