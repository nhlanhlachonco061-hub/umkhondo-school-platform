"use strict";
/* Sign-in, the second step for staff, and the class register.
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
const show=(title,...kids)=>{document.title=title+" | Umkhondo";root.replaceChildren(...kids);root.focus({preventScroll:true});scrollTo(0,0)};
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
const signIn=()=>show("Sign in",card(el("h1",{},"Sign in"),el("p",{class:"soft"},"Use the account your school gave you."),
 form(async f=>{const{error}=await db.auth.signInWithPassword({email:f.get("email").trim(),password:f.get("password")});
  if(!error)return start();
  if(offline(error))return problem(error);
  if(error.status===429)return"Too many tries. Wait a few minutes, then try again.";
  /* The same words for a wrong email and a wrong password, so nobody can find out who has an account */
  return error.status===400?"That email or password is not right.":problem(error)},"Sign in",
  field("Email",{name:"email",type:"email",autocomplete:"username"}),field("Password",{name:"password",type:"password",autocomplete:"current-password"})),
 el("p",{class:"soft small mt"},"Forgot your password? Ask your school office to reset it.")));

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

/* ---------- After signing in ---------- */
async function start(){const me=++run,late=()=>me!==run;
 try{const{data:{session}}=await db.auth.getSession();if(late())return;
  out.hidden=!session;if(!session){user=null;return signIn()}
  user=session.user;
  const jobs=ok(await db.from("memberships").select("school_id,role").eq("user_id",user.id).eq("active",true));if(late())return;
  if(!jobs.length)return show("Welcome",card(el("h1",{},"You are signed in"),el("p",{},"There are no screens for your account yet. If you work at a school, ask the school office to link your account.")));
  const level=ok(await db.auth.mfa.getAuthenticatorAssuranceLevel());
  if(level.currentLevel!=="aal2"){const f=ok(await db.auth.mfa.listFactors());if(late())return;
   const done=f.all.find(x=>x.factor_type==="totp"&&x.status==="verified");
   return done?askCode(done.id):await setUpCode(f.all.filter(x=>x.status!=="verified"))}
  await openClasses(jobs,late);
 }catch(e){if(!late())show("Problem",card(el("h1",{},"We could not open your page"),el("p",{class:"err",role:"alert"},problem(e)),el("p",{class:"mt"},el("button",{class:"btn m",type:"button",onclick:start},"Try again"))))}}

/* A teacher gets the classes they teach. A principal gets every class in the school.
   Asked for by job, because a teacher who is also a parent can see their own child's class too */
async function openClasses(jobs,late){const heads=jobs.filter(j=>j.role==="principal").map(j=>j.school_id),cols="id,name,grade,year,schools(name)",now=+today().slice(0,4);
 const a=heads.length?ok(await db.from("classes").select(cols).in("school_id",heads).lte("year",now)):[];
 const b=ok(await db.from("class_teachers").select(`classes(${cols})`).eq("user_id",user.id)).map(x=>x.classes).filter(c=>c&&c.year<=now);
 if(late())return;
 /* The newest school year that has classes, so January still works before the new classes are added */
 const year=Math.max(...[...a,...b].map(c=>c.year));
 const all=[...new Map([...a,...b].filter(c=>c.year===year).map(c=>[c.id,c])).values()].sort((x,y)=>x.grade-y.grade||x.name.localeCompare(y.name));
 if(!all.length)return show("Class register",card(el("h1",{},"No classes yet"),el("p",{},"You have no classes. Ask the school office to add them.")));
 /* Keep a register that was being filled in when the same person had to sign in again */
 if(reg?.uid!==user.id||!all.some(c=>c.id===reg.cls))reg={uid:user.id,cls:all[0].id,day:lastDay(all[0]),draft:{},was:{}};
 classes=all;await register()}

/* ---------- Class register ---------- */
let classes=[],reg=null;
const lastDay=c=>today()<c.year+"-12-31"?today():c.year+"-12-31";
const changed=()=>reg?Object.entries(reg.draft).filter(([id,v])=>v!==reg.was?.[id]):[];
const leaveOk=()=>!changed().length||confirm("This register is not saved yet. Leave without saving?");
const move=(k,v)=>{if(reg[k]===v)return true;if(!leaveOk())return false;reg={...reg,[k]:v,draft:{},was:{}};register();return true};
async function register(){const me=++run,late=()=>me!==run,{cls,day}=reg;
 try{const on=ok(await db.from("enrolments").select("learners(id,first_name,last_name)").eq("class_id",cls).is("left_on",null).lte("joined_on",day));
  const ls=on.map(x=>x.learners).sort((a,b)=>a.last_name.localeCompare(b.last_name)||a.first_name.localeCompare(b.first_name));
  const got=ls.length?ok(await db.from("attendance").select("learner_id,status").eq("day",day).in("learner_id",ls.map(l=>l.id))):[];
  if(late())return;
  /* Only this person's own unsaved choices are kept, so a colleague's newer register is not overwritten */
  const mine=Object.fromEntries(changed());
  reg.was=Object.fromEntries(got.map(x=>[x.learner_id,x.status]));reg.draft={...reg.was,...mine};paint(ls);
 }catch(e){if(!late())show("Class register",card(el("h1",{},"We could not open the register"),el("p",{class:"err",role:"alert"},problem(e)),el("p",{class:"mt"},el("button",{class:"btn m",type:"button",onclick:register},"Try again"))))}}
function paint(ls){const c=classes.find(x=>x.id===reg.cls),err=el("p",{class:"err",role:"alert"}),count=el("span",{class:"soft"}),btns=[];
 const save=el("button",{class:"btn m",type:"button",onclick:async()=>{const rows=changed(),r=reg;save.disabled=true;err.textContent="";
  try{const done=ok(await db.from("attendance").upsert(rows.map(([learner_id,status])=>({learner_id,status,class_id:r.cls,day:r.day})),{onConflict:"learner_id,day"}).select("learner_id"));
   if(done.length!==rows.length)throw new Error("Some rows were not saved");
   if(reg!==r)return;Object.assign(r.was,Object.fromEntries(rows));toast("Register saved")}
  catch(e){if(reg===r)err.textContent="Not saved. Your choices are still on this page. "+(e.code==="42501"?"You may no longer have access to this class.":problem(e))}
  sync()}},"Save register");
 const sync=()=>{for(const[b,id,v]of btns)b.setAttribute("aria-pressed",String(reg.draft[id]===v));const n=ls.filter(l=>reg.draft[l.id]).length,w=changed().length;
  count.textContent=`${n} of ${ls.length} marked. ${w?`${w} not saved yet`:n?"All saved":""}`;save.disabled=!w};
 const pick=(id,v)=>{reg.draft[id]=v;sync()};
 const row=(l,i)=>{const name=l.first_name+" "+l.last_name;return el("tr",{},el("td",{class:"no"},String(i+1)),el("td",{},name),el("td",{},el("div",{class:"seg",role:"group","aria-label":name},[["present","Here","P"],["late","Late","L"],["absent","Away","A"]].map(([v,t,k])=>{const b=el("button",{type:"button","data-v":k,onclick:()=>pick(l.id,v)},t);btns.push([b,l.id,v]);return b}))))};
 const cs=el("select",{class:"in",onchange:e=>{if(!move("cls",e.target.value))e.target.value=reg.cls}},classes.map(x=>el("option",{value:x.id,selected:x.id===reg.cls},"Grade "+x.name)));
 const ds=el("input",{class:"in",type:"date",value:reg.day,min:c.year+"-01-01",max:lastDay(c),onchange:e=>{const v=e.target.value;if(!v||v>lastDay(c)||v<e.target.min||!move("day",v))e.target.value=reg.day}});
 show("Class register",el("div",{class:"hd"},el("div",{},el("h1",{},"Class register"),el("p",{},`${c.schools?.name??""}. Grade ${c.name}, ${longDay(reg.day)}`))),
  el("section",{class:"p"},el("div",{class:"row mb tools"},el("label",{},"Class",cs),el("label",{},"Day",ds),ls.length?el("button",{class:"btn",type:"button",onclick:()=>{ls.forEach(l=>reg.draft[l.id]??="present");sync()}},"Mark the rest here"):null),
   ls.length?[el("table",{class:"reg"},el("thead",{},el("tr",{},el("th",{class:"no"},"No."),el("th",{},"Learner"),el("th",{},"Attendance"))),el("tbody",{},ls.map(row))),el("div",{class:"save"},err,el("div",{class:"row"},save,count))]:el("p",{},"No learners were in this class on this day.")));
 sync()}

/* ---------- Leaving ---------- */
out.addEventListener("click",async()=>{if(!leaveOk())return;reg=null;run++;const{error}=await db.auth.signOut({scope:"local"});if(error)sessionStorage.clear();location.reload()});
addEventListener("beforeunload",e=>{if(changed().length)e.preventDefault()});
/* When the sign-in ends by itself. The register being filled in is kept for the same person */
db.auth.onAuthStateChange(ev=>{if(ev==="SIGNED_OUT"&&user)setTimeout(()=>{user=null;run++;out.hidden=true;signIn()},0)});
$("#test").hidden=!CONFIG.test;
start();
})();
