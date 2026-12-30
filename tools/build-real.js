// Makes the version of the app for real schools, in a new folder. The live test site is not changed.
//   node tools/build-real.js https://<project>.supabase.co sb_publishable_... <empty folder>
// Only the publishable key belongs here. Never a secret or service_role key.
const fs=require("fs"),path=require("path"),[url,key,out]=process.argv.slice(2),root=path.join(__dirname,"..");
const stop=m=>{console.error(m);process.exit(1)};
if(!/^https:\/\/[a-z0-9]{20}\.supabase\.co$/.test(url||""))stop("Give the address of the database first.");
if(!/^sb_publishable_[\w-]+$/.test(key||""))stop("Give the publishable key second. It starts with sb_publishable_.");
if(!out||fs.existsSync(out)&&fs.readdirSync(out).length)stop("Give a new or empty folder third.");
const test=fs.readFileSync(root+"/app/config.js","utf8").match(/https:\/\/\w+\.supabase\.co/)[0];
if(url===test)stop("This is the test database. Real learners never go there.");
const SITE="https://nhlanhlachonco061-hub.github.io/umkhondo-school-platform/";
const copy=f=>{fs.mkdirSync(path.dirname(path.join(out,f)),{recursive:true});fs.copyFileSync(path.join(root,f),path.join(out,f))};
const walk=d=>fs.readdirSync(path.join(root,d),{withFileTypes:true}).flatMap(e=>e.isDirectory()?walk(d+"/"+e.name):[d+"/"+e.name]);
// The portraits of invented people stay out
const people=/images\/(L\d+|g\d|[sou]_\w+|sh_\w+|head|parent)\.webp$/;
[...walk("app"),...walk("assets").filter(f=>!people.test(f)),"css/shared.css","css/demo.css","js/shared/icons.js","THIRD-PARTY-NOTICES.txt"].forEach(copy);
const edit=(f,g)=>{const p=path.join(out,f),a=fs.readFileSync(p,"utf8"),b=g(a);if(a===b)stop("Nothing changed in "+f);fs.writeFileSync(p,b)};
edit("app/config.js",()=>`"use strict";\n/* The database for real schools. The publishable key is meant to be public: the access rules in the database protect the data. */\nconst CONFIG={url:"${url}",key:"${key}",test:false};\n`);
edit("app/index.html",s=>s.replaceAll(test,url).replaceAll("../index.html",SITE));
const csp=fs.readFileSync(path.join(out,"app/index.html"),"utf8").match(/Content-Security-Policy" content="([^"]+)"/)[1];
fs.writeFileSync(path.join(out,"_headers"),`/*\n  Content-Security-Policy: ${csp}; frame-ancestors 'none'\n  Strict-Transport-Security: max-age=31536000\n  X-Content-Type-Options: nosniff\n  X-Frame-Options: DENY\n  Referrer-Policy: no-referrer\n  X-Robots-Tag: noindex, nofollow\n  Cache-Control: no-cache\n`);
fs.writeFileSync(path.join(out,"_redirects"),"/ /app/ 302\n");
for(const f of fs.readdirSync(out,{recursive:true}))if(/\.(js|html)$/.test(f)&&fs.readFileSync(path.join(out,f),"utf8").includes(test))stop("The test database is still named in "+f);
console.log("Ready in "+out);
