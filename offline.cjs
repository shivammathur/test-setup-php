const fs=require('node:fs'),path=require('node:path');
const fetchFile=global.fetch;
global.fetch=async(url,...args)=>{
 if(!String(url).includes('/extensions'))return fetchFile(url,...args);
 const file=path.basename(new URL(url).pathname);
 return new Response(fs.readFileSync(path.join(process.env.BENCH_ROOT,'kit/packs',file)));
};
