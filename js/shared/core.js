"use strict";
/* ---------- Rebrand here ---------- */
const NAME="Umkhondo",SCHOOL="Thornveld Combined School",KEY="umkhondo-demo-2";
/* The demo is fixed to one ordinary school day, so registers and timetables always make sense. */
const TAG="Together, We Shape the Future.",TODAY="2026-08-19",TERM=3,YEAR=2026;

/* ---------- Small tools ---------- */
/* The browser's own page history. learner-views.js later defines a function called history, which hides it */
const HIST=window.history;
const $=(s,e=document)=>e.querySelector(s),$$=(s,e=document)=>[...e.querySelectorAll(s)];
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>"&#"+c.charCodeAt()+";");
const clamp=(n,a,b)=>Math.max(a,Math.min(b,n)),sum=a=>a.reduce((x,y)=>x+y,0),mean=a=>a.length?sum(a)/a.length:0,rnd=n=>Math.round(n);
const h01=s=>{let h=2166136261;for(let i=0;i<s.length;i++){h^=s.charCodeAt(i);h=Math.imul(h,16777619)}h^=h>>>15;h=Math.imul(h,2246822507);h^=h>>>13;return(h>>>0)/4294967296};
const dt=s=>new Date(s+"T12:00"),iso=d=>`${d.getFullYear()}-${String(d.getMonth()+1).padStart(2,"0")}-${String(d.getDate()).padStart(2,"0")}`;
const D=n=>{const d=dt(TODAY);d.setDate(d.getDate()+n);return iso(d)};
const MON=["January","February","March","April","May","June","July","August","September","October","November","December"],DAY=["Monday","Tuesday","Wednesday","Thursday","Friday"];
const fd=(s,o={day:"numeric",month:"short",year:"numeric"})=>s?dt(s).toLocaleDateString("en-ZA",o):"",fdw=s=>fd(s,{weekday:"short",day:"numeric",month:"short"});
const R=n=>"R"+Math.round(n).toLocaleString("en-ZA").replace(/[\s\u00a0,]/g," "),days=(a,b=TODAY)=>Math.round((dt(a)-dt(b))/864e5);
const pl=(n,w,p)=>n+" "+(n===1?w:p||w+"s");

