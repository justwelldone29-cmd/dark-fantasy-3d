import {build} from 'esbuild'
import {readFileSync as file,writeFileSync} from 'node:fs'
const html=file('index.html','utf8'), styles=file('style.css','utf8').replace('POSTER','data:image/jpeg;base64,'+file('cache/poster.jpg').toString('base64'))
const {outputFiles:[js]}=await build({entryPoints:['app.js'],minify:true,bundle:true,write:false,target:'es2020',legalComments:'inline'})
const assets=Object.fromEntries(['sky','wall','brick','lime','rust','moss','bark','concrete'].map(id=>[id,file('cache/'+id+'.jpg').toString('base64')]))
assets.data=file('cache/city.gz').toString('base64')
const str='const resources='+JSON.stringify(assets)+';\n'+js.text.replaceAll('</script','<\\/script')
const page=html.replace('/*STYLE*/',()=>styles).replace('/*BUNDLE*/',()=>str).replace('</body>',()=>'<\\!--'+file('node_modules/three/LICENSE','utf8')+file('node_modules/fflate/LICENSE','utf8')+'--></body>')
writeFileSync('../docs/index.html',page.replace('<\\!--','<!--'))
