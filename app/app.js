"use strict";
/* Sign-in, the second step for staff, the class register, marks, and the page for parents and learners.
   What a person may see or change is decided by the database (supabase/migrations). Hiding something here is never the protection. */
(()=>{
const $=s=>document.querySelector(s),root=$("#root"),out=$("#signout");
/* sessionStorage: closing the tab signs you out, which matters on a shared school computer */
const db=supabase.createClient(CONFIG.url,CONFIG.key,{auth:{storage:sessionStorage,detectSessionInUrl:false}});

/* ---------- Small tools ---------- */
/* Builds page parts. Text always goes in as text, so a name can never run as code */
const el=(tag,at={},...kids)=>{const e=document.createElement(tag);
 for(const[k,v]of Object.entries(at)){if(k.startsWith("on"))e.addEventListener(k.slice(2),v);else if(v===true)e.setAttribute(k,"");else if(v!==false&&v!=null)e.setAttribute(k,v)}
 e.append(...kids.flat().filter(k=>k!=null&&k!==false));return e};
const show=(title,...kids)=>{document.title=title+" | Umkhondo";root.replaceChildren(...kids.filter(Boolean));root.focus({preventScroll:true});scrollTo(0,0)};
let tt;const toast=t=>{$("#toast").textContent=t;clearTimeout(tt);tt=setTimeout(()=>$("#toast").textContent="",4000)};
const today=()=>new Intl.DateTimeFormat("en-CA",{timeZone:"Africa/Johannesburg",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());
const longDay=d=>new Date(d+"T12:00").toLocaleDateString("en-ZA",{weekday:"long",day:"numeric",month:"long",year:"numeric"});
const offline=e=>e?.name==="AuthRetryableFetchError"||/fetch|network/i.test(e?.message||"");
const problem=e=>offline(e)?"We could not reach Umkhondo. Check your internet connection and try again.":"Something went wrong. Please try again.";
const ok=({data,error})=>{if(error)throw error;return data};
/* A form that shows its own error and cannot be sent twice */
const form=(send,label,...fields)=>{const err=el("p",{class:"err",role:"alert"}),b=el("button",{class:"btn m",type:"submit"},label);
 return el("form",{onsubmit:async e=>{e.preventDefault();if(b.disabled)return;b.disabled=true;err.textContent="";try{const m=await send(new FormData(e.target));if(m)err.textContent=m}catch(x){err.textContent=problem(x)}b.disabled=false}},...fields,err,b)};
const card=(...kids)=>el("section",{class:"p card"},...kids);
const field=(label,at)=>el("label",{class:"l"},label,el("input",{required:true,...at}));
const codeField=()=>field("6-digit code",{name:"code",class:"code",inputmode:"numeric",autocomplete:"one-time-code",pattern:"[0-9 ]{6,7}",title:"Six numbers",maxlength:7});

/* ---------- Sign in ---------- */
let user=null,run=0;
const signIn=()=>{const visit=el("div",{});tryIt(visit);show("Sign in",card(el("h1",{},"Sign in"),el("p",{class:"soft"},"Use the account your school gave you."),
 form(async f=>{const{error}=await db.auth.signInWithPassword({email:f.get("email").trim(),password:f.get("password")});
  if(!error)return start();
  if(offline(error))return problem(error);
  if(error.status===429)return"Too many tries. Wait a few minutes, then try again.";
  /* The same words for a wrong email and a wrong password, so nobody can find out who has an account */
  return error.status===400?"That email or password is not right.":problem(error)},"Sign in",
  field("Email",{name:"email",type:"email",autocomplete:"username"}),field("Password",{name:"password",type:"password",autocomplete:"current-password"})),
 el("p",{class:"soft small mt"},"Forgot your password? Ask your school office to reset it."),visit))};

/* Visitors: a private pretend school, with no account. The button shows only where visitors are allowed */
const tryIt=async box=>{try{const r=await fetch(CONFIG.url+"/auth/v1/settings",{headers:{apikey:CONFIG.key}});if(!(await r.json()).external?.anonymous_users)return}catch{return}
 const f=form(async()=>{const{error}=await db.auth.signInAnonymously();
  if(error)return error.status===429?"Many people are trying it right now. Please try again in a while.":problem(error);
  await start()},"Try it without an account");f.querySelector("button").classList.add("alt");
 box.className="visit";box.append(el("h2",{},"Just looking?"),el("p",{class:"soft"},"Explore a pretend school as a teacher and as a parent. Other visitors cannot see what you do."),f)};

const verify=factorId=>async f=>{const code=f.get("code").replace(/\D/g,"");const{error}=await db.auth.mfa.challengeAndVerify({factorId,code});
 if(!error)return start();
 return offline(error)?problem(error):error.status===429?"Too many tries. Wait a few minutes, then try again.":"That code is not right. Codes change every 30 seconds, so use the newest one."};
const askCode=id=>show("Enter your code",card(el("h1",{},"Enter your code"),el("p",{class:"soft"},"Open the authenticator app on your phone and type the code for Umkhondo."),
 form(verify(id),"Continue",codeField()),el("p",{class:"soft small mt"},"Lost your phone? Ask your school office for help.")));
const setUpCode=async old=>{
 /* An earlier set-up that was never finished cannot be shown again, so it is removed */
 for(const f of old)ok(await db.auth.mfa.unenroll({factorId:f.id}));
 const f=ok(await db.auth.mfa.enroll({factorType:"totp",issuer:"Umkhondo",friendlyName:"Phone"}));
 show("Protect your account",card(el("h1",{},"Protect your account"),el("p",{class:"soft"},"Staff can see learners' information, so you need a code from your phone as well as your password. You set this up once."),
  el("ol",{class:"steps"},el("li",{},"Install an authenticator app, such as Google Authenticator or Microsoft Authenticator."),el("li",{},"In the app, add an account and scan this picture."),el("li",{},"Type the 6-digit code the app shows.")),
  el("img",{class:"qr",src:f.totp.qr_code,alt:"QR code for your authenticator app"}),
  el("details",{},el("summary",{},"I cannot scan the picture"),el("p",{class:"small mt"},"Type this key into the app. Do not share it with anyone."),el("p",{class:"key mt"},f.totp.secret)),
  form(verify(f.id),"Finish",codeField())))};

/* The strip under the header */
const note=()=>{$("#test").hidden=!CONFIG.test;$("#test").textContent=user?.is_anonymous?"You are trying a pretend school. Use invented names only. Closing this tab ends your visit.":"Test system. Use invented people only."};

/* ---------- After signing in ---------- */
let jobs=[],classes=[],kids=[],page="";
const tryAgain=(title,e,again)=>show(title,tabs(),card(el("h1",{},"We could not open this page"),el("p",{class:"err",role:"alert"},problem(e)),el("p",{class:"mt"},el("button",{class:"btn m",type:"button",onclick:again},"Try again"))));
async function start(){const me=++run,late=()=>me!==run;
 try{const{data:{session}}=await db.auth.getSession();if(late())return;
  out.hidden=!session;if(!session){user=null;note();return signIn()}
  user=session.user;note();
  if(user.is_anonymous){const{error}=await db.rpc("start_trial");if(late())return;
   if(error&&!offline(error)){user=null;await db.auth.signOut({scope:"local"});out.hidden=true;note();signIn();toast(error.hint==="trial_full"?"Many people are trying it right now. Please try again later.":"This visit has ended. You can start a new one.");return}
   ok({error})}
  if(work.uid!==user.id)work={uid:user.id,key:"",was:{},now:{}};
  const[j,g,own]=await Promise.all([db.from("memberships").select("school_id,role").eq("user_id",user.id).eq("active",true),db.from("guardians").select("learner_id").eq("user_id",user.id),db.from("learners").select("id").eq("user_id",user.id)]);
  if(late())return;jobs=ok(j);const ids=[...new Set([...ok(g).map(x=>x.learner_id),...ok(own).map(x=>x.id)])];
  if(jobs.length&&ok(await db.rpc("second_step_on"))){
   const level=ok(await db.auth.mfa.getAuthenticatorAssuranceLevel());
   if(level.currentLevel!=="aal2"){const f=ok(await db.auth.mfa.listFactors());if(late())return;
    const done=f.all.find(x=>x.factor_type==="totp"&&x.status==="verified");
    return done?askCode(done.id):await setUpCode(f.all.filter(x=>x.status!=="verified"))}}
  kids=ids.length?ok(await db.from("learners").select("id,first_name,last_name,user_id,enrolments(left_on,classes(name)),schools(name)").in("id",ids)).sort((a,b)=>a.first_name.localeCompare(b.first_name)):[];
  classes=jobs.length?await myClasses():[];if(late())return;
  const open=pages();if(!open.length)return show("Welcome",card(el("h1",{},"You are signed in"),el("p",{},jobs.length?"You have no classes yet. Ask the school office to add them.":"Your account is not linked to a school yet. Ask the school office to link it.")));
  if(!open.some(p=>p[0]===page))page=open[0][0];
  await PAGE[page]();
 }catch(e){if(!late())tryAgain("Problem",e,start)}}

/* A teacher gets the classes and subjects they teach. A principal gets every class in the school.
   Asked for by job, because a teacher who is also a parent can see their own child's class too */
async function myClasses(){const heads=jobs.filter(j=>j.role==="principal").map(j=>j.school_id),cols="id,name,grade,year,schools(name)",now=+today().slice(0,4),m=new Map();
 const add=(c,s)=>{if(!c||c.year>now)return;if(!m.has(c.id))m.set(c.id,{...c,subjects:[]});const x=m.get(c.id).subjects;if(s&&!x.includes(s))x.push(s)};
 if(heads.length)for(const c of ok(await db.from("classes").select(cols+",class_teachers(subject)").in("school_id",heads))){add(c);c.class_teachers.forEach(t=>add(c,t.subject))}
 for(const t of ok(await db.from("class_teachers").select(`subject,classes(${cols})`).eq("user_id",user.id)))add(t.classes,t.subject);
 /* The newest school year that has classes, so January still works before the new classes are added */
 const year=Math.max(...[...m.values()].map(c=>c.year));
 return[...m.values()].filter(c=>c.year===year).sort((x,y)=>x.grade-y.grade||x.name.localeCompare(y.name))}

/* ---------- Pages and the row of buttons that opens them ---------- */
const pages=()=>[...(classes.length?[["register","Register"],["marks","Marks"]]:[]),...(kids.length?[["family",kids.every(k=>k.user_id===user.id)?"My record":kids.length>1?"My children":"My child"]]:[])];
const tabs=()=>pages().length>1?el("nav",{class:"pages","aria-label":"Pages"},pages().map(([p,t])=>el("button",{type:"button","aria-current":p===page?"page":null,onclick:()=>{if(p!==page&&leaveOk()){drop();page=p;PAGE[p]()}}},t))):null;

/* What is being filled in: how it was saved and how it is now. One at a time */
let work={uid:"",key:"",was:{},now:{}};
const changed=()=>Object.entries(work.now).filter(([id,v])=>(v??"")!==(work.was[id]??""));
const drop=()=>{work={...work,key:"",was:{},now:{}}};
/* Only this person's own unsaved choices are kept on a reload, so a colleague's newer work is not overwritten */
const load=(key,was)=>{const mine=work.key===key?Object.fromEntries(changed()):{};work={...work,key,was,now:{...was,...mine}}};
const leaveOk=()=>!changed().length||confirm("Your changes are not saved yet. Leave without saving?");
/* Changes a choice at the top of a page. Puts the old one back if the person wants to keep editing */
const choose=(at,k,again)=>e=>{const v=e.target.value;if(v===at[k])return;if(!leaveOk()){e.target.value=at[k];return}drop();at[k]=v;again()};
const pickOne=(label,at,k,opts,again)=>el("label",{},label,el("select",{class:"in",onchange:choose(at,k,again)},opts.map(([v,t])=>el("option",{value:v,selected:v===at[k]},t))));
const inClass=async(cls,day)=>{let q=db.from("enrolments").select("learners(id,first_name,last_name)").eq("class_id",cls).is("left_on",null);if(day)q=q.lte("joined_on",day);
 return ok(await q).map(x=>x.learners).sort((a,b)=>a.last_name.localeCompare(b.last_name)||a.first_name.localeCompare(b.first_name))};
const full=l=>l.first_name+" "+l.last_name;
/* Save button with a count. rows() gives what to send, or throws a message to show */
const saver=(label,count,send,done)=>{const err=el("p",{class:"err",role:"alert"}),n=el("span",{class:"soft"});
 const sync=()=>{const w=changed().length;n.textContent=count()+(w?` ${w} not saved yet`:Object.keys(work.was).length?" All saved":"");b.disabled=!w};
 const b=el("button",{class:"btn m",type:"button",onclick:async()=>{const rows=changed(),at=work;b.disabled=true;err.textContent="";
  try{const got=ok(await send(rows));if(got.length!==rows.length)throw new Error("Some rows were not saved");
   if(work.key!==at.key)return;Object.assign(work.was,Object.fromEntries(rows));toast(done)}
  catch(e){if(work.key===at.key)err.textContent=e.say||"Not saved. Your changes are still on this page. "+(e.code==="42501"?"You may no longer have access to this class.":problem(e))}
  sync()}},label);
 return{sync,bar:el("div",{class:"save"},err,el("div",{class:"row"},b,n))}};
const head=(t,s)=>el("div",{class:"hd"},el("div",{},el("h1",{},t),el("p",{},s)));

/* ---------- Class register ---------- */
const R={cls:"",day:""},M={cls:"",sub:"",as:""},PAGE={};
const lastDay=c=>today()<c.year+"-12-31"?today():c.year+"-12-31";
const theClass=at=>{let c=classes.find(x=>x.id===at.cls);if(!c){c=classes[0];at.cls=c.id}return c};
PAGE.register=async()=>{const me=++run,late=()=>me!==run,c=theClass(R);if(!R.day||R.day>lastDay(c))R.day=lastDay(c);
 try{const ls=await inClass(c.id,R.day),got=ls.length?ok(await db.from("attendance").select("learner_id,status").eq("day",R.day).in("learner_id",ls.map(l=>l.id))):[];
  if(late())return;load(`reg|${c.id}|${R.day}`,Object.fromEntries(got.map(x=>[x.learner_id,x.status])));
  const btns=[],day=R.day,s=saver("Save register",()=>`${ls.filter(l=>work.now[l.id]).length} of ${ls.length} marked.`,rows=>db.from("attendance").upsert(rows.map(([learner_id,status])=>({learner_id,status,class_id:c.id,day})),{onConflict:"learner_id,day"}).select("learner_id"),"Register saved");
  const sync=()=>{for(const[b,id,v]of btns)b.setAttribute("aria-pressed",String(work.now[id]===v));s.sync()};
  const row=(l,i)=>el("tr",{},el("td",{class:"no"},String(i+1)),el("td",{},full(l)),el("td",{},el("div",{class:"seg",role:"group","aria-label":full(l)},[["present","Here","P"],["late","Late","L"],["absent","Away","A"]].map(([v,t,k])=>{const b=el("button",{type:"button","data-v":k,onclick:()=>{work.now[l.id]=v;sync()}},t);btns.push([b,l.id,v]);return b}))));
  const pickDay=choose(R,"day",PAGE.register);
  show("Class register",tabs(),head("Class register",`${c.schools?.name??""}. Grade ${c.name}, ${longDay(R.day)}`),
   el("section",{class:"p"},el("div",{class:"row mb tools"},pickOne("Class",R,"cls",classes.map(x=>[x.id,"Grade "+x.name]),PAGE.register),
    el("label",{},"Day",el("input",{class:"in",type:"date",value:R.day,min:c.year+"-01-01",max:lastDay(c),onchange:e=>{const v=e.target.value;if(!v||v>lastDay(c)||v<e.target.min)e.target.value=R.day;else pickDay(e)}})),
    ls.length?el("button",{class:"btn",type:"button",onclick:()=>{ls.forEach(l=>work.now[l.id]??="present");sync()}},"Mark the rest here"):null),
    ls.length?[el("table",{class:"reg"},el("thead",{},el("tr",{},el("th",{class:"no"},"No."),el("th",{},"Learner"),el("th",{},"Attendance"))),el("tbody",{},ls.map(row))),s.bar]:el("p",{},"No learners were in this class on this day.")));
  sync()}catch(e){if(!late())tryAgain("Class register",e,PAGE.register)}};

/* ---------- Marks ---------- */
const markOf=v=>{const t=String(v??"").trim().replace(",",".");if(!t)return null;const n=Number(t);return/^\d{1,3}(\.\d{1,2})?$/.test(t)&&n<=100?n:NaN};
PAGE.marks=async()=>{const me=++run,late=()=>me!==run,c=theClass(M);if(!c.subjects.includes(M.sub))M.sub=c.subjects[0]||"";
 const top=()=>[pickOne("Class",M,"cls",classes.map(x=>[x.id,"Grade "+x.name]),PAGE.marks),M.sub?pickOne("Subject",M,"sub",c.subjects.map(s=>[s,s]),PAGE.marks):null];
 try{if(!M.sub)return show("Marks",tabs(),head("Marks","Grade "+c.name),el("section",{class:"p"},el("div",{class:"row mb tools"},top()),el("p",{},"No teacher or subject has been added to this class yet.")));
  const list=ok(await db.from("assessments").select("id,name,term,weight,released").eq("class_id",c.id).eq("subject",M.sub)).sort((a,b)=>b.term-a.term||a.name.localeCompare(b.name));
  if(!list.some(a=>a.id===M.as))M.as=list[0]?.id||"";const a=list.find(x=>x.id===M.as);
  const ls=await inClass(c.id),got=a?ok(await db.from("marks").select("learner_id,mark").eq("assessment_id",a.id)):[];if(late())return;
  const add=el("details",{class:"p",open:!a},el("summary",{},el("b",{},"Add a test or assignment")),form(async f=>{if(!leaveOk())return;
    const{data,error}=await db.from("assessments").insert({class_id:c.id,subject:M.sub,name:f.get("name").trim(),term:+f.get("term"),weight:+f.get("weight")}).select("id").single();
    if(error)return error.code==="23505"?"There is already one with this name in this term.":error.code==="42501"?"You may no longer have access to this class.":problem(error);
    drop();M.as=data.id;toast("Added");await PAGE.marks()},"Add",field("Name",{name:"name",maxlength:80,pattern:".*\\S.*",title:"Type a name",placeholder:"For example: Test 1"}),
    el("label",{class:"l"},"Term",el("select",{name:"term"},[1,2,3,4].map(t=>el("option",{value:t,selected:t===(a?.term||1)},"Term "+t)))),field("How much it counts, in %",{name:"weight",type:"number",min:1,max:100,value:25})));
  if(!a){show("Marks",tabs(),head("Marks",`Grade ${c.name}, ${M.sub}`),el("section",{class:"p"},el("div",{class:"row tools"},top())),add);return}
  load("mk|"+a.id,Object.fromEntries(got.filter(x=>x.mark!=null).map(x=>[x.learner_id,String(+x.mark)])));
  const s=saver("Save marks",()=>`${ls.filter(l=>String(work.now[l.id]??"").trim()).length} of ${ls.length} have a mark.`,rows=>{const bad=rows.find(([,v])=>Number.isNaN(markOf(v)));
    if(bad){const l=ls.find(x=>x.id===bad[0]);throw{say:`${l?full(l):"One learner"}: type a mark from 0 to 100.`}}
    return db.from("marks").upsert(rows.map(([learner_id,v])=>({learner_id,mark:markOf(v),class_id:c.id,assessment_id:a.id})),{onConflict:"assessment_id,learner_id"}).select("learner_id")},"Marks saved");
  const row=(l,i)=>el("tr",{},el("td",{class:"no"},String(i+1)),el("td",{},full(l)),el("td",{class:"n"},el("input",{class:"in mini",inputmode:"decimal",autocomplete:"off",maxlength:6,"aria-label":"Mark for "+full(l),value:work.now[l.id]??"",oninput:e=>{work.now[l.id]=e.target.value.trim();s.sync()}})));
  const rel=el("button",{class:"btn",type:"button",onclick:async()=>{if(changed().length)return toast("Save the marks first");
    if(!confirm(a.released?"Hide these marks from parents and learners?":"Show these marks to parents and learners?"))return;rel.disabled=true;
    const{data,error}=await db.from("assessments").update({released:!a.released}).eq("id",a.id).select("id");
    if(error||!data.length){rel.disabled=false;return toast(error?problem(error):"You may no longer have access to this class.")}
    toast(a.released?"Hidden from parents and learners":"Parents and learners can see these marks now");await PAGE.marks()}},a.released?"Hide from parents":"Show to parents");
  show("Marks",tabs(),head("Marks",`Grade ${c.name}, ${M.sub}`),el("section",{class:"p"},el("div",{class:"row mb tools"},top(),pickOne("Test or assignment",M,"as",list.map(x=>[x.id,`Term ${x.term}: ${x.name}`]),PAGE.marks)),
   el("div",{class:"row mb"},el("span",{class:"tag "+(a.released?"g":"w")},a.released?"Parents can see these":"Only staff can see these"),el("span",{class:"soft"},`Counts ${+a.weight}%`),rel),
   ls.length?[el("table",{class:"reg"},el("thead",{},el("tr",{},el("th",{class:"no"},"No."),el("th",{},"Learner"),el("th",{class:"n"},"Mark, %"))),el("tbody",{},ls.map(row))),s.bar]:el("p",{},"No learners are in this class.")),add);
  s.sync()}catch(e){if(!late())tryAgain("Marks",e,PAGE.marks)}};

/* ---------- Parents and learners ---------- */
const F={kid:""};
PAGE.family=async()=>{const me=++run,late=()=>me!==run,k=kids.find(x=>x.id===F.kid)||kids[0];F.kid=k.id;
 try{const[at,mk]=await Promise.all([db.from("attendance").select("day,status").eq("learner_id",k.id).gte("day",today().slice(0,4)+"-01-01").order("day",{ascending:false}),
   /* released is asked for here too: a parent who also teaches the class may see marks that are not out yet, but not on this page */
   db.from("marks").select("mark,assessments!inner(name,subject,term,weight,released)").eq("learner_id",k.id).eq("assessments.released",true).not("mark","is",null)]);
  if(late())return;const days=ok(at),marks=ok(mk),n=s=>days.filter(d=>d.status===s).length,by={};
  for(const m of marks)(by[m.assessments.subject]??=[]).push(m);
  const cls=k.enrolments.find(e=>!e.left_on)?.classes?.name,box=(b,t)=>el("div",{class:"stat"},el("b",{},b),el("span",{},t)),missed=days.filter(d=>d.status!=="present").slice(0,10);
  show(full(k),tabs(),head(full(k),`${k.schools?.name??""}${cls?". Grade "+cls:""}`),kids.length>1?el("div",{class:"row mb tools"},pickOne("Child",F,"kid",kids.map(x=>[x.id,full(x)]),PAGE.family)):null,
   el("div",{class:"stats"},box(days.length?Math.round((days.length-n("absent"))/days.length*100)+"%":"–","At school this year"),box(String(n("absent")),"Days away"),box(String(n("late")),"Days late")),
   el("div",{class:"g2"},el("section",{class:"p"},el("h2",{},"Marks"),marks.length?Object.keys(by).sort().map(s=>[el("h3",{class:"mt"},s),el("table",{},el("tbody",{},by[s].sort((a,b)=>b.assessments.term-a.assessments.term||a.assessments.name.localeCompare(b.assessments.name)).map(m=>el("tr",{},el("td",{},`Term ${m.assessments.term}: ${m.assessments.name}`),el("td",{class:"n"},el("b",{},+m.mark+"%"))))))]).flat():el("p",{class:"soft"},"No marks have been shared yet.")),
    el("section",{class:"p"},el("h2",{},"Away or late"),missed.length?missed.map(d=>el("div",{class:"it f"},el("span",{class:"grow"},longDay(d.day)),el("span",{class:"tag "+(d.status==="absent"?"b":"w")},d.status==="absent"?"Away":"Late"))):el("p",{class:"soft"},days.length?"Never away or late this year.":"No registers have been taken yet."))));
 }catch(e){if(!late())tryAgain("Problem",e,PAGE.family)}};

/* ---------- Leaving ---------- */
out.addEventListener("click",async()=>{if(!leaveOk())return;drop();run++;const{error}=await db.auth.signOut({scope:"local"});if(error)sessionStorage.clear();location.reload()});
addEventListener("beforeunload",e=>{if(changed().length)e.preventDefault()});
/* When the sign-in ends by itself. What was being filled in is kept for the same person */
db.auth.onAuthStateChange(ev=>{if(ev==="SIGNED_OUT"&&user)setTimeout(()=>{user=null;run++;out.hidden=true;note();signIn()},0)});
start();
})();
