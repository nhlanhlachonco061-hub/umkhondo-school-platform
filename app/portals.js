"use strict";
/* The pages for each role that are not in app.js. Loaded after app.js, whose small tools it uses. */

/* ---------- Tools for these pages ---------- */
const HINT={pretend:"This part is switched off in the pretend school.",bad_code:"This code does not work. It may be used already or too old. Ask for a new one.",reset_elsewhere:"You cannot reset this account. It belongs to a principal, a district official or someone who is also at another school. Ask Umkhondo admin."};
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
const table=(heads,rows)=>el("div",{class:"tw"},el("table",{},el("thead",{},el("tr",{},heads.map(h=>el("th",{},h)))),el("tbody",{},rows.map(r=>el("tr",{},r.map(c=>el("td",{},c)))))));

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
 if(late())return;const s=ok(a),acts=ok(b),h=ok(c),open=s.classes.filter(c=>c.learners&&!c.taken),n=s.classes.filter(c=>c.learners).length;
 show("Dashboard",band(myName(),greet(),`${name}, ${longDay(today())}`),schoolRow(again),
  el("div",{class:"stats"},tile(pct(s.attendance),"Attendance, last 30 days","register","See the registers"),tile(`${n-open.length}/${n}`,"Registers in today",jump("regs"),"See classes",open.length>0),tile(pct(h.average),"Average mark","marks","See the mark book"),tile(String(s.learners),"Learners","learners","Find a learner"),tile(String(s.notes),"Absences reported for today","register","Open the registers")),
  el("div",{class:"g2"},el("section",{class:"p",id:"regs"},el("h2",{},"Today's registers"),el("p",{class:"soft"},!s.classes.length?"Add your first class under Classes.":open.length?`${open.length} of ${s.classes.length} classes have no register yet today.`:"Every register is in."),
    s.classes.map(c=>line("Grade "+c.name,`${c.learners} learners. Attendance over 30 days: ${pct(c.attendance)}`,el("span",{class:"tag "+(c.taken?"g":"w")},c.taken?(c.away?c.away+" away":"All here"):"No register yet"),el("button",{class:"btn s",type:"button",onclick:()=>{R.cls=c.id;R.day=today();nav(role,"register")}},"Open")))),
   checkIn(h),
   acts.length?panel("From the district",acts.map(x=>line(x.title,`${x.person?x.person+". ":""}By ${longDay(x.due)}${x.outcome?". "+x.outcome:""}`,x.done_on?el("span",{class:"tag g"},"Done"):act("Mark as done",()=>db.from("district_actions").update({done_on:today()}).eq("id",x.id).select("id"),"Marked as done",again)))):null))});

/* ---------- Teacher ---------- */
PAGE.home=pageOf("Dashboard",async(late,again)=>{const ids=classes.map(c=>c.id),wd=new Date(today()+"T12:00").getDay(),sch=[...new Set(jobs.filter(j=>j.role==="teacher").map(j=>j.schools.name))].join(", "),top=band(myName(),greet(),`${longDay(today())}. ${sch}`);
 if(!ids.length)return show("Dashboard",top,panel("Your classes",none("You are not linked to a class yet. Ask the principal to add you under Classes.")));
 const[a,b,c,d]=await Promise.all([db.from("attendance").select("class_id").eq("day",today()).in("class_id",ids),db.from("absence_notes").select("learner_id,reason,learners(first_name,last_name,enrolments(class_id,left_on))").lte("from_day",today()).gte("to_day",today()),db.from("timetable").select("class_id,period,subject").in("class_id",ids).eq("weekday",wd),db.rpc("class_health",{p_classes:ids})]);
 if(late())return;const got=new Set(ok(a).map(x=>x.class_id)),nm=i=>classes.find(c=>c.id===i),told=ok(b).map(x=>({...x,cls:x.learners?.enrolments.find(e=>!e.left_on&&ids.includes(e.class_id))?.class_id})).filter(x=>x.cls),plan=ok(c).filter(x=>x.subject&&nm(x.class_id)?.subjects.includes(x.subject)).sort((x,y)=>x.period-y.period),h=ok(d);
 const reg=i=>el("button",{class:"btn s",type:"button",onclick:()=>{R.cls=i;R.day=today();nav(role,"register")}},"Register");
 show("Dashboard",top,quick(["register","Take register"],["marks","Mark book"],["homework","Set homework"],["timetable","Timetable"],["notices","Send notice"]),
  el("div",{class:"stats"},tile(`${ids.filter(i=>got.has(i)).length}/${ids.length}`,"Registers done today","register","Open register",ids.some(i=>!got.has(i))),tile(String(told.length),"Absences reported by parents",jump("told"),"See who"),tile(String(h.count),"Learners to check in with",jump("check"),"See who"),tile(pct(h.average),"Average mark","marks","See the mark book")),
  el("div",{class:"g2"},panel("My plan for today",plan.length?plan.map(x=>el("div",{class:"line"},el("b",{},String(x.period)),el("div",{class:"row bt"},el("span",{},`Grade ${nm(x.class_id).name}, ${x.subject}`),reg(x.class_id)))):none(wd===0||wd===6?"No lessons today. It is the weekend.":"No lessons are on the timetable for today.")),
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
     el("select",{class:"in fit","aria-label":"Class of "+full(l),onchange:async e=>{const to=e.target.value||null,t=e.target;if(!confirm(to?`Move ${full(l)} to ${t.selectedOptions[0].text}?`:`Has ${full(l)} left the school? Their old marks and registers are kept.`)){t.value=old?"old":now;return}
       t.disabled=true;const{error}=await db.rpc("move_learner",{p_learner:l.id,p_class:to});toast(error?dbErr(error):"Saved");again()}},old?el("option",{value:"old",selected:true,disabled:true},"Class of an earlier year"):null,opts.map(([x,t])=>el("option",{value:x,selected:x===now},t)),el("option",{value:"",selected:!now},"Not in a class")),
     makeCode("Parent code",{p_kind:"parent",p_learner:l.id},"a parent of "+full(l)),l.user_id?null:makeCode("Learner code",{p_kind:"learner",p_learner:l.id},full(l)),l.user_id||l.guardians.length?el("details",{class:"wide"},el("summary",{class:"small"},"Forgotten password"),l.user_id?line(full(l),"Learner",resetCode(l.user_id,full(l))):null,l.guardians.map(g=>{const n=g.profiles?.full_name||"Parent";return line(n,"Parent",g.user_id===user.id?el("span",{class:"tag"},"You"):resetCode(g.user_id,n))})):null)}):none(q?"Nobody found with that name.":"No learners yet.")))});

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
PAGE.staff=pageOf("Staff",async(late,again)=>{const[id,name]=theSchool(),r=await db.from("memberships").select("user_id,role,active,profiles(full_name)").eq("school_id",id);if(late())return;const ms=ok(r).sort((a,b)=>b.active-a.active||(a.profiles?.full_name||"").localeCompare(b.profiles?.full_name||""));
 show("Staff",head("Staff",name),schoolRow(again),panel("Invite someone",el("p",{class:"soft"},"Make a code and give it to that person. They use it once to join your school."),el("div",{class:"row mt"},Object.entries(ROLE_NAME).map(([k,t])=>makeCode(t+" code",{p_kind:k,p_school:id},"a "+t.toLowerCase())))),
  panel("People",ms.map(m=>{const n=m.profiles?.full_name||(m.user_id===user.id?"You":"No name"),sw=a=>()=>db.rpc("set_staff",{p_school:id,p_user:m.user_id,p_role:m.role,p_active:a});
   return person(n,n,ROLE_NAME[m.role]+(m.active?"":". Switched off"),m.user_id===user.id||m.role==="principal"?null:resetCode(m.user_id,n),m.user_id===user.id?el("span",{class:"tag"},"You"):m.active?act("Switch off",sw(false),"Switched off",again,`Stop ${n} from opening the school's information as ${ROLE_NAME[m.role].toLowerCase()}?`):act("Switch on",sw(true),"Switched on",again))})))});

/* ---------- Timetable: the principal fills it in, everyone else reads it ---------- */
const TT={cls:""},WD=["Mon","Tue","Wed","Thu","Fri"];
const kidClass=k=>k.enrolments.find(e=>!e.left_on);
PAGE.timetable=pageOf("Timetable",async(late,again)=>{const fam=role==="parent"||role==="learner",mineOnly=role==="teacher";let ids,title,top=null,c;
 if(fam){const k=theKid();ids=[kidClass(k)?.class_id].filter(Boolean);title=full(k);top=kidRow(again)}
 else if(mineOnly){ids=classes.map(x=>x.id);title="My week"}
 else{c=theClass(TT);ids=[c.id];title="Grade "+c.name;top=el("div",{class:"row mb tools"},pickOne("Class",TT,"cls",classes.map(x=>[x.id,"Grade "+x.name]),again))}
 const rows=ids.length?ok(await db.from("timetable").select("class_id,weekday,period,subject").in("class_id",ids).limit(1000)):[];if(late())return;
 const at={};for(const r of rows){if(!r.subject)continue;const x=classes.find(y=>y.id===r.class_id);if(mineOnly&&!x?.subjects.includes(r.subject))continue;const k=r.weekday+"|"+r.period;at[k]=(at[k]?at[k]+", ":"")+(mineOnly?`${x.name} ${r.subject}`:r.subject)}
 let s=null,cell=k=>at[k]||"";
 if(c){load("tt|"+c.id,at);s=saver("Save timetable",()=>"",rs=>db.from("timetable").upsert(rs.map(([k,x])=>({class_id:c.id,school_id:c.school_id,weekday:+k[0],period:+k[2],subject:(x||"").trim()})),{onConflict:"class_id,weekday,period"}).select("class_id"),"Timetable saved");
  cell=k=>el("input",{class:"in",list:"subjects",maxlength:60,"aria-label":`${WD[k[0]-1]}, period ${k[2]}`,value:work.now[k]??"",oninput:e=>{work.now[k]=e.target.value;s.sync()}})}
 const ps=c?8:Math.max(0,...Object.keys(at).map(k=>+k[2]));
 show("Timetable",head("Timetable",title),top,c?el("datalist",{id:"subjects"},c.subjects.map(x=>el("option",{value:x}))):null,
  panel("",ps?el("div",{class:"tt"+(c?" ed":"")},table(["",...WD],Array.from({length:ps},(_,i)=>[el("b",{},String(i+1)),...WD.map((_,d)=>cell(`${d+1}|${i+1}`))]))):none("The timetable has not been filled in yet."),s?.bar));
 s?.sync()});

/* ---------- Notices ---------- */
PAGE.notices=pageOf("Notices",async(late,again)=>{const r=await db.from("notices").select("id,title,body,created_at,created_by,class_id,school_id,classes(name),schools(name)").order("created_at",{ascending:false}).limit(60);if(late())return;
 const fam=role==="parent"||role==="learner",kidIn=new Set(kids.map(k=>kidClass(k)?.class_id)),sch=new Set(fam?kids.map(k=>k.school_id):jobs.filter(j=>j.role===role).map(j=>j.school_id));
 const ns=ok(r).filter(n=>sch.has(n.school_id)&&(!n.class_id||(fam?kidIn.has(n.class_id):true)));
 const to=role==="principal"?[["","The whole school"],...classes.filter(c=>c.school_id===theSchool()[0]).map(c=>[c.id,"Grade "+c.name])]:role==="teacher"?classes.map(c=>[c.id,"Grade "+c.name]):[];
 show("Notices",head("Notices","The newest first"),role==="principal"?schoolRow(again):null,
  to.length?adder("Write a notice",f=>{const c=v(f,"to")||null;return db.from("notices").insert({class_id:c,school_id:c?classes.find(x=>x.id===c).school_id:theSchool()[0],title:v(f,"title"),body:v(f,"body")})},again,pick("For","to",to),field("Heading",{name:"title",maxlength:120,...TX}),area("Message",{name:"body",maxlength:2000})):null,
  panel("",ns.length?ns.map(n=>el("article",{class:"it"},el("div",{class:"row bt"},el("h2",{},n.title),el("span",{class:"tag"},n.classes?"Grade "+n.classes.name:"Whole school")),el("p",{class:"soft small"},`${n.schools?.name??""}. ${longDay(n.created_at.slice(0,10))}`),n.body?el("p",{class:"mt pre"},n.body):null,
   role==="principal"||(role==="teacher"&&n.created_by===user.id)?el("p",{class:"mt"},act("Remove",()=>db.from("notices").delete().eq("id",n.id).select("id"),"Removed",again,"Remove this notice for everyone?")):null)):none("No notices yet.")))});

/* ---------- Homework ---------- */
const H={pair:""};
PAGE.homework=pageOf("Homework",async(late,again)=>{const fam=role==="parent"||role==="learner";
 if(fam){const k=theKid(),c=kidClass(k)?.class_id,hs=c?ok(await db.from("homework").select("id,subject,title,details,due").eq("class_id",c).gte("due",addDays(today(),-7)).order("due")):[];if(late())return;const next=hs.filter(h=>h.due>=today()),old=hs.filter(h=>h.due<today()).reverse();
  const row=h=>el("div",{class:"it"},el("div",{class:"row bt"},el("b",{},`${h.subject}: ${h.title}`),el("span",{class:"tag "+(h.due<=addDays(today(),1)&&h.due>=today()?"w":"")},h.due===today()?"Due today":"Due "+shortDay(h.due))),h.details?el("p",{class:"pre"},h.details):null);
  return show("Homework",head("Homework",full(k)),kidRow(again),panel("Coming up",next.length?next.map(row):none("Nothing due. Enjoy the break.")),old.length?panel("Last week",old.map(row)):null)}
 const pairs=classes.flatMap(c=>c.subjects.map(s=>[c.id+"|"+s,`Grade ${c.name}, ${s}`]));
 const hs=ok(await db.from("homework").select("id,class_id,subject,title,details,due").in("class_id",classes.map(c=>c.id)).gte("due",addDays(today(),-14)).order("due",{ascending:false}).limit(200)).filter(h=>pairs.some(p=>p[0]===h.class_id+"|"+h.subject));if(late())return;
 show("Homework",head("Homework","Parents and learners see this straight away"),
  adder("Set homework",f=>{H.pair=v(f,"pair");const[c,...s]=H.pair.split("|");return db.from("homework").insert({class_id:c,school_id:classes.find(x=>x.id===c).school_id,subject:s.join("|"),title:v(f,"title"),details:v(f,"details"),due:v(f,"due")})},again,pick("Class and subject","pair",pairs,H.pair),field("What to do",{name:"title",maxlength:120,...TX}),area("Details",{name:"details",maxlength:2000}),field("Due on",{name:"due",type:"date",min:today(),value:addDays(today(),1)})),
  panel("",hs.length?hs.map(h=>line(`Grade ${classes.find(c=>c.id===h.class_id).name}, ${h.subject}: ${h.title}`,`Due ${longDay(h.due)}${h.details?". "+h.details:""}`,act("Remove",()=>db.from("homework").delete().eq("id",h.id).select("id"),"Removed",again,"Remove this homework?"))):none("No homework in the last two weeks.")))});

/* ---------- Absence notes from parents, inside the family page ---------- */
const absencePart=(k,notes,again)=>panel("Report an absence",notes.map(n=>line(n.from_day===n.to_day?longDay(n.from_day):`${shortDay(n.from_day)} to ${shortDay(n.to_day)}`,n.reason,n.created_by===user.id&&n.to_day>=today()?act("Take back",()=>db.from("absence_notes").delete().eq("id",n.id).select("id"),"Taken back",again):null)),
 el("details",{class:"mt"},el("summary",{},`Tell the teacher that ${k.first_name} will be away`),form(async f=>{const a=v(f,"from"),b=v(f,"to")||a;if(b<a)return"The last day is before the first day.";if(b>addDays(a,60))return"Please report at most 60 days at a time.";
  const{error}=await db.from("absence_notes").insert({learner_id:k.id,school_id:k.school_id,from_day:a,to_day:b,reason:v(f,"reason")});if(error)return dbErr(error);toast("The teacher can see this now");await again()},"Send",field("First day away",{name:"from",type:"date",value:today(),min:addDays(today(),-14)}),el("label",{class:"l"},"Last day away",el("input",{name:"to",type:"date",value:today()})),field("Reason, in a few words",{name:"reason",maxlength:300,...TX}))));

/* ---------- Coach ---------- */
const TM={id:"",ev:""};
PAGE.teams=pageOf("My teams",async(late,again)=>{const[id,name]=theSchool(),[t,p]=await Promise.all([db.from("teams").select("id,name,practice").eq("school_id",id).eq("coach_id",user.id).order("name"),db.rpc("school_names",{p_school:id})]);if(late())return;const ts=ok(t),all=ok(p);
 const hi=(t)=>band(myName(),greet(),t);const add=adder("Add a team",f=>db.from("teams").insert({school_id:id,name:v(f,"name"),practice:v(f,"practice")}),again,field("Team name",{name:"name",maxlength:80,placeholder:"For example: Under 15 soccer",...TX}),el("label",{class:"l"},"Practice times",el("input",{name:"practice",maxlength:120,placeholder:"For example: Tuesdays, 14:30"})));
 if(!ts.some(x=>x.id===TM.id))TM.id=ts[0]?.id||"";if(!TM.id)return show("Dashboard",hi(name),schoolRow(again),panel("My teams",none("Add your first team below.")),add);
 const tm=ts.find(x=>x.id===TM.id),[m,e]=await Promise.all([db.from("team_members").select("learner_id").eq("team_id",tm.id),db.from("team_events").select("id,kind,day,note,result").eq("team_id",tm.id).gte("day",addDays(today(),-60)).order("day",{ascending:false})]);if(late())return;
 const inn=new Set(ok(m).map(x=>x.learner_id)),evs=ok(e),who=all.filter(x=>inn.has(x.id)),rest=all.filter(x=>!inn.has(x.id));
 if(!evs.some(x=>x.id===TM.ev))TM.ev=(evs.find(x=>x.day<=today())||evs[0])?.id||"";const ev=evs.find(x=>x.id===TM.ev);let s=null;const btns=[],day=ev&&ev.day<=today()?ev.day:today(),away=new Set(ok(await db.rpc("team_away",{p_team:tm.id,p_day:day})));if(late())return;const isNow=day===today(),next=[...evs].reverse().find(x=>x.day>=today());
 if(ev){const got=ok(await db.from("team_attendance").select("learner_id,came").eq("event_id",ev.id));if(late())return;load("tm|"+ev.id,Object.fromEntries(got.map(x=>[x.learner_id,x.came?"yes":"no"])));
  s=saver("Save",()=>`${who.filter(l=>work.now[l.id]==="yes").length} of ${who.length} came.`,rs=>db.from("team_attendance").upsert(rs.map(([learner_id,x])=>({learner_id,came:x==="yes",event_id:ev.id,team_id:tm.id})),{onConflict:"event_id,learner_id"}).select("learner_id"),"Saved")}
 const sync=()=>{btns.forEach(([b,i,x])=>b.setAttribute("aria-pressed",String(work.now[i]===x)));s?.sync()},evName=x=>`${shortDay(x.day)}: ${x.kind==="match"?"Match":"Practice"}${x.note?", "+x.note:""}`;
 show("Dashboard",hi(`${tm.name}. ${tm.practice||name}`),schoolRow(again),el("div",{class:"stats"},box(next?next.day===today()?"Today":shortDay(next.day):"–",next?next.kind==="match"?"Next match":"Next practice":"Nothing planned yet"),box(String(who.length),"Learners in the team"),tile(String(away.size),isNow?"Away from school today":"Away from school on "+shortDay(day),null,"",away.size>0)),ts.length>1?el("div",{class:"row mb tools"},pickOne("Team",TM,"id",ts.map(x=>[x.id,x.name]),again)):null,
  panel("Who came",ev&&who.length?[el("div",{class:"row mb tools"},pickOne("Practice or match",TM,"ev",evs.map(x=>[x.id,evName(x)]),again)),
    who.map(l=>person(l.name,l.name,`Grade ${l.class}${away.has(l.id)?isNow?". Not at school today":". Not at school that day":""}`,el("div",{class:"seg",role:"group","aria-label":l.name},[["yes","Came","P"],["no","Did not","A"]].map(([x,t,k])=>{const b=el("button",{type:"button","data-v":k,onclick:()=>{work.now[l.id]=x;sync()}},t);btns.push([b,l.id,x]);return b})))),s.bar]:none(who.length?"Add a practice or match below.":"Add learners to the team below.")),
  adder("Add a practice or match",f=>db.from("team_events").insert({team_id:tm.id,school_id:id,kind:v(f,"kind"),day:v(f,"day"),note:v(f,"note")}),again,pick("What","kind",[["practice","Practice"],["match","Match"]]),field("Day",{name:"day",type:"date",value:today()}),el("label",{class:"l"},"Note or opponent",el("input",{name:"note",maxlength:120}))),
  el("div",{class:"g2"},panel("Matches",evs.some(x=>x.kind==="match")?evs.filter(x=>x.kind==="match").map(x=>line(x.note||"Match",longDay(x.day),el("form",{class:"row",onsubmit:async g=>{g.preventDefault();const{data,error}=await db.from("team_events").update({result:v(new FormData(g.target),"result")}).eq("id",x.id).select("id");toast(error||!data.length?dbErr(error||{code:"42501"}):"Result saved")}},el("input",{class:"in fit",name:"result",value:x.result,maxlength:60,size:10,"aria-label":"Result against "+(x.note||"opponent"),placeholder:"Result"}),el("button",{class:"btn s",type:"submit"},"Save")))):none("No matches yet.")),
   panel("Team",who.map(l=>person(l.name,l.name,"Grade "+l.class,act("Remove",()=>db.from("team_members").delete().eq("team_id",tm.id).eq("learner_id",l.id).select("learner_id"),"Removed",again,`Remove ${l.name} from the team?`))),
    rest.length?form(async f=>{const{error}=await db.from("team_members").insert({team_id:tm.id,school_id:id,learner_id:v(f,"who")});if(error)return dbErr(error);toast("Added");await again()},"Add to the team",pick("Learner","who",rest.map(l=>[l.id,`${l.name}, ${l.class}`]))):null)),
  add,el("p",{},act("Delete this team",()=>db.from("teams").delete().eq("id",tm.id).select("id"),"Deleted",again,`Delete ${tm.name}, with its practices and results?`)));
 sync()});

/* ---------- Career guidance ---------- */
const ST={planning:"Planning",sent:"Sent",accepted:"Accepted",declined:"Declined"};
const closes=d=>d?`Closes ${longDay(d)}`:"No closing date";
PAGE.guidance=pageOf("Learner questions",async(late,again)=>{const[id,name]=theSchool(),[a,b]=await Promise.all([db.from("questions").select("id,question,asked_at,answer,learners(first_name,last_name)").eq("school_id",id).order("asked_at",{ascending:false}).limit(100),db.from("applications").select("id,place,course,closes_on,status,advice,learners(first_name,last_name)").eq("school_id",id).order("closes_on").limit(200)]);if(late())return;
 const qs=ok(a),as=ok(b),open=qs.filter(q=>!q.answer),done=qs.filter(q=>q.answer);
 const reply=q=>el("div",{class:"it"},el("div",{class:"per"},pic(full(q.learners)),el("b",{},full(q.learners))),el("p",{class:"pre"},q.question),q.answer?el("p",{class:"note mt pre"},q.answer):null,el("details",{class:"mt",open:!q.answer},el("summary",{},q.answer?"Change the answer":"Answer"),form(async f=>{const{data,error}=await db.from("questions").update({answer:v(f,"answer")}).eq("id",q.id).select("id");if(error||!data.length)return dbErr(error||{code:"42501"});toast("Answer sent");await again()},"Send answer",area("Your answer",{name:"answer",required:true,maxlength:2000}))));
 show("Dashboard",band(myName(),greet(),"Career adviser, "+name),schoolRow(again),el("div",{class:"stats"},box(String(open.length),"Waiting for an answer"),box(String(as.length),"Applications"),box(String(as.filter(x=>x.status==="planning"&&x.closes_on&&x.closes_on>=today()&&x.closes_on<=addDays(today(),14)).length),"Close within two weeks, not sent")),
  panel("Waiting for an answer",open.length?open.map(reply):none("Nothing is waiting.")),
  panel("Applications",as.length?as.map(x=>el("div",{class:"it"},el("div",{class:"row bt"},el("b",{},`${full(x.learners)}: ${x.course}`),el("span",{class:"tag"},ST[x.status])),el("p",{class:"soft small"},`${x.place}. ${closes(x.closes_on)}`),el("details",{class:"mt"},el("summary",{},x.advice?"Your advice: "+x.advice:"Give advice"),form(async f=>{const{error}=await db.rpc("save_advice",{p_application:x.id,p_advice:v(f,"advice")});if(error)return dbErr(error);toast("Saved");await again()},"Save",area("Advice",{name:"advice",maxlength:1000}))))):none("No applications yet.")),
  done.length?panel("Answered",done.map(reply)):null)});
PAGE.career=pageOf("Career",async(late,again)=>{const k=theKid(),[a,b]=await Promise.all([db.from("questions").select("id,question,asked_at,answer").eq("learner_id",k.id).order("asked_at",{ascending:false}),db.from("applications").select("id,place,course,closes_on,status,advice").eq("learner_id",k.id).order("closes_on")]);if(late())return;const qs=ok(a),as=ok(b),who={learner_id:k.id,school_id:k.school_id};
 show("Career",head("Career and applications",full(k)),kidRow(again),strip("grad"),
  panel("Ask the career adviser",qs.map(q=>el("div",{class:"it"},el("b",{class:"pre"},q.question),q.answer?el("p",{class:"note mt pre"},q.answer):el("p",{class:"soft"},"Waiting for an answer"))),form(async f=>{const{error}=await db.from("questions").insert({...who,question:v(f,"q")});if(error)return dbErr(error);toast("Question sent");await again()},"Send question",area("Your question",{name:"q",required:true,maxlength:1000}))),
  panel("Applications",as.length?as.map(x=>el("div",{class:"it"},el("div",{class:"row bt"},el("b",{},x.course),el("select",{class:"in fit","aria-label":"Status of "+x.course,onchange:async e=>{const{data,error}=await db.from("applications").update({status:e.target.value}).eq("id",x.id).select("id");toast(error||!data.length?dbErr(error||{code:"42501"}):"Saved");if(error)again()}},Object.entries(ST).map(([s,t])=>el("option",{value:s,selected:s===x.status},t)))),el("p",{class:"soft small"},`${x.place}. ${closes(x.closes_on)}`),x.advice?el("p",{class:"note mt pre"},"Adviser: "+x.advice):null,act("Remove",()=>db.from("applications").delete().eq("id",x.id).select("id"),"Removed",again,"Remove this application?"))):none("Keep track of college, university or bursary applications here.")),
  adder("Add an application",f=>db.from("applications").insert({...who,place:v(f,"place"),course:v(f,"course"),closes_on:v(f,"closes")||null}),again,field("Where",{name:"place",maxlength:120,...TX}),field("Course or bursary",{name:"course",maxlength:120,...TX}),el("label",{class:"l"},"Closing date",el("input",{name:"closes",type:"date"}))))});

/* ---------- District official ---------- */
PAGE.district=pageOf("My district",async(late,again)=>{const[a,b]=await Promise.all([db.rpc("district_summary"),db.from("district_actions").select("id,school_id,title,person,due,done_on,outcome").order("due")]);if(late())return;const ss=ok(a),acts=ok(b).filter(x=>ss.some(s=>s.id===x.school_id)),on=ss.filter(s=>s.active),nm=x=>ss.find(s=>s.id===x)?.name,open=acts.filter(x=>!x.done_on),done=acts.filter(x=>x.done_on);
 const low=s=>s.attendance!=null&&s.attendance<85||s.average!=null&&s.average<50;
 show("Dashboard",band(myName(),greet(),`${[...new Set(ss.map(s=>s.district))].join(", ")||"My district"}. Totals only: learners' names are never shown here.`),
  el("div",{class:"stats"},box(String(on.length),"Schools"),box(String(on.reduce((n,s)=>n+s.learners,0)),"Learners"),box(String(on.filter(low).length),"Schools that need a look"),box(String(open.filter(x=>x.due<today()).length),"Actions past their date")),
  panel("Schools",el("p",{class:"soft"},"“Needs a look” means attendance under 85% or an average under 50%."),ss.length?table(["School","Learners","Attendance, 30 days","Average mark","Registers today",""],ss.map(s=>[el("b",{},s.name),String(s.learners),pct(s.attendance),pct(s.average),`${s.taken} of ${s.classes}`,s.active?low(s)?el("span",{class:"tag w"},"Needs a look"):el("span",{class:"tag g"},"On track"):el("span",{class:"tag"},"Switched off")])):none("No schools in this district yet.")),
  on.length?el("div",{class:"g2"},panel("Attendance by school",el("div",{class:"bars"},on.map(s=>bar(s.name,s.attendance,85)))),panel("Average mark by school",el("div",{class:"bars"},on.map(s=>bar(s.name,s.average,50))))):null,
  panel("Actions",open.length?open.map(x=>el("div",{class:"it"},el("div",{class:"row bt"},el("b",{},`${nm(x.school_id)}: ${x.title}`),el("span",{class:"tag "+(x.due<today()?"b":"w")},(x.due<today()?"Was due ":"By ")+shortDay(x.due))),x.person?el("p",{class:"soft small"},x.person):null,el("details",{class:"mt"},el("summary",{},"Finish this action"),form(async f=>{const{data,error}=await db.from("district_actions").update({done_on:today(),outcome:v(f,"o")}).eq("id",x.id).select("id");if(error||!data.length)return dbErr(error||{code:"42501"});toast("Finished");await again()},"Finish",area("Did it work?",{name:"o",required:true,maxlength:500}))))):none("No open actions.")),
  on.length?adder("Add an action",f=>{const s=on.find(x=>x.id===v(f,"s"));return db.from("district_actions").insert({school_id:s.id,district_id:s.district_id,title:v(f,"title"),person:v(f,"person"),due:v(f,"due")})},again,pick("School","s",on.map(s=>[s.id,s.name])),field("What must happen",{name:"title",maxlength:200,...TX}),el("label",{class:"l"},"Who will do it",el("input",{name:"person",maxlength:80})),field("By when",{name:"due",type:"date",value:addDays(today(),14),min:today()})):null,
  done.length?panel("Finished",done.reverse().slice(0,20).map(x=>line(`${nm(x.school_id)}: ${x.title}`,`${longDay(x.done_on)}${x.outcome?". "+x.outcome:""}`))):null)});

/* ---------- Umkhondo admin ---------- */
PAGE.admin=pageOf("Schools",async(late,again)=>{const[a,b,p]=await Promise.all([db.rpc("admin_summary"),db.rpc("my_districts"),db.rpc("admin_people")]);if(late())return;const ss=ok(a),ds=ok(b),ps=ok(p);
 show("Dashboard",band(myName(),greet(),"Every school on the platform. Learners' information is not shown here."),
  el("div",{class:"stats"},box(String(ss.filter(s=>s.active).length),"Schools switched on"),box(String(ss.reduce((n,s)=>n+s.learners,0)),"Learners"),box(String(ss.reduce((n,s)=>n+s.staff,0)),"Staff accounts"),box(String(ds.length),"Districts")),
  panel("Schools",ss.length?ss.map(s=>line(s.name,`${s.district??"No district"}. ${s.learners} learners, ${s.staff} staff${s.principals?"":". No principal yet"}`,el("span",{class:"tag "+(s.active?"g":"b")},s.active?"On":"Off"),makeCode("Principal code",{p_kind:"principal",p_school:s.id},"the principal of "+s.name),
   act(s.active?"Switch off":"Switch on",()=>db.rpc("set_school_active",{p_school:s.id,p_active:!s.active}),s.active?"Switched off":"Switched on",again,s.active?`Switch off ${s.name}? Nobody at the school can open its information until you switch it on again.`:""))):none("No schools yet.")),
  ds.length?adder("Add a school",f=>db.rpc("add_school",{p_name:v(f,"name"),p_district:v(f,"d")}),again,field("School name",{name:"name",maxlength:120,...TX}),pick("District","d",ds.map(d=>[d.id,d.name]))):null,
  ps.length?panel("Principals and officials",ps.map(x=>{const n=x.name||"No name";return line(n,x.what,x.user_id===user.id?el("span",{class:"tag"},"You"):resetCode(x.user_id,n))})):null,
  panel("Districts",ds.length?ds.map(d=>line(d.name,"",makeCode("Official code",{p_kind:"official",p_district:d.id},"an official of "+d.name))):none("Add a district first, then its schools.")),
  user.is_anonymous?null:adder("Add a district",f=>db.rpc("add_district",{p_name:v(f,"name")}),again,field("District name",{name:"name",maxlength:120,...TX})))});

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

start();
