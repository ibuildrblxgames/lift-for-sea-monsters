// From the project root: npm install --no-save luau-web@1.5.1 && node tools/qa/Ocean.mjs
// --source DIR may point at a separate original src/ tree for the baseline run.
import {fileURLToPath} from 'node:url'
import {join,relative,resolve,sep} from 'node:path'
import {readFileSync,readdirSync,existsSync} from 'node:fs'
const here=fileURLToPath(new URL('.',import.meta.url))
const read=(file)=>readFileSync(file,'utf8')
const flag=process.argv.indexOf('--source')
const src=flag<0 ? join(here,'../../src') : resolve(process.argv[flag+1])
const {LuauState}=await import(process.env.LUAU_WEB_ENTRY || 'luau-web')
const vm=await LuauState.createAsync()
const list=[]
function scan(path){
    for(const f of readdirSync(path,{withFileTypes:true})){
        const file=join(path,f.name)
        if(f.isDirectory())scan(file)
        else if(f.isFile() && file.endsWith('.luau'))list.push(file)
    }
}
try{
    for(const zone of ['ReplicatedStorage','ServerScriptService','StarterPlayer']) scan(join(src,zone))
    let source=read(join(here,'Runtime.luau'))+'\n'
    const starts=[]
    for(const file of list){
        const name=relative(src,file).split(sep).join('/')
        const text=read(file)
        vm.loadstring(text,name,true)
        const key=name.replace(/(?:\/init)?(?:\.(?:server|client))?\.luau$/,'')
        if(!/^((ReplicatedStorage|ServerScriptService)\/Ocean\/|ReplicatedStorage\/Tidebound\/Shared\/)/.test(key))continue
        if(/\.server\.luau$/.test(name))continue
        starts.push([source.split('\n').length+1,name])
        source+='register("'+key+'",function(script)\n'+text+'\nend)\n'
    }
    console.log('Luau compiler:',list.length,'active-tree sources')
    source+='local ocean=game.ServerScriptService.Ocean\n'
    const custom=[]
    for(let i=0;i<process.argv.length;i++){
        if(process.argv[i]==='--suite') custom.push(resolve(process.argv[i+1]))
    }
    const skipOriginal=process.argv.includes('--only')
    if(process.argv.includes('--expansion')) source+='game.ReplicatedStorage.Ocean:SetAttribute("ExpansionEnabled",true)\n'
    if(!skipOriginal) source+='local run=require(ocean.Tests)\nlocal passed,failed=run()\nassert(failed==0 and passed>=150,tostring(passed).." passed, "..tostring(failed).." failed. Expected the full Ocean suite.")\n'
    if(!skipOriginal && !custom.length && !process.argv.includes('--baseline')){
        custom.push(join(here,'Tidebound.spec.luau'))
        const rounds=join(here,'Rounds.luau')
        if(existsSync(rounds)) custom.push(rounds)
    }
    if(skipOriginal && !custom.length) throw Error('--only requires --suite <path>')
    for(const test of custom){
        console.log('Suite:', relative(here,test))
        source+='do\n'
        starts.push([source.split('\n').length,test])
        source+=read(test)+'\nend\n'
    }
    if(process.env.OCEAN_MAP) console.log(starts)
    try{await vm.loadstring(source,'OceanOffline',true)()}
    catch(err){
        const line=Number(String(err).match(/OceanOffline.*?:(\d+):/)?.[1])
        const start=starts.findLast(x=>x[0]<=line)
        if(start) console.error('Source location',start[1],line-start[0]+1)
        throw err
    }
}catch(err){
    console.error(String(err).slice(0,2000))
    process.exitCode=1
}finally{vm.destroy()}
