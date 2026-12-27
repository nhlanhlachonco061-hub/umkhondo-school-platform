"use strict";
/* ================= DEMO START PAGE =================
   Shown at demo/index.html, and for any address that is not a portal page */
/* Opens a portal as its usual demo person */
const asUsual=r=>{if(r==="learner")S.me="L1";if(r==="parent")S.child="L9";if(r==="district")S.off="director";if(r==="admin")S.plat.as="full"};
ACT.demo=(r,p)=>{asUsual(r);go(p,r)};
/* Buttons on the website link to #open-<portal>-<page>. This does what ACT.demo does, then shows the normal address */
const openAt=()=>{const m=location.hash.match(/^#open-([a-z]+)(?:-(.+))?$/);if(!m||!Object.hasOwn(ROLE,m[1]))return;asUsual(m[1]);HIST.replaceState(null,"","#"+m[1]+"-"+(m[2]||"home"))};
const home=()=>`${shell(null)}<main class="walk"><div class="wrap"><h1 tabindex="-1">Explore the platform</h1><p>Every portal has its own colour and its own job. Open one and click around. There is nothing to sign up for. Please do not enter real learner or personal information.</p><div class="doors8">${Object.keys(ROLE).map(r=>`<button data-r="${r}" ${X("demo",r,"home")}><span class="sc">${photo(ROLE[r].scene,"50% 30%")}</span><span class="tx"><b>${ROLE[r].l}</b><span>${DD[r]}</span>${ic("arrow-right")}</span></button>`).join("")}</div></div></main>
<footer class="np"><div class="wrap"><img src="${PH.logo}" alt="Umkhondo. ${TAG}" class="lg" width="600" height="371"><div class="soft"><p>This is a demonstration, set on ${fd(TODAY)}. The schools, people, marks and messages are invented. The photos were made with AI and do not show real learners. What you enter stays in this browser.</p><div class="row mt">${btn("Reset demo",X("reset"),"s")}<a class="btn s" href="${SITE}">Umkhondo website</a></div><p class="mt"><a href="${BASE}THIRD-PARTY-NOTICES.txt">Font and icon licences</a></p></div></div></footer>`;
/* A link that leaves the demo asks about unsaved marks or attendance first */
document.addEventListener("click",e=>{const a=e.target.closest(`a[href="${SITE}"]`);if(!a||!waiting(1))return;e.preventDefault();$("#menu").open&&$("#menu").close();guardMarks(()=>{location.href=a.href},1)});
addEventListener("hashchange",()=>{openAt();if(holdMarks())return;stamp();trail();closeD();$("#menu").open&&$("#menu").close();ui.f="";ui.g=null;ui.ou="";render(1)});
fill(S);openAt();stamp();trail();render();
