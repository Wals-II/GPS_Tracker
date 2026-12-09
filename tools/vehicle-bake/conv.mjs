import obj2gltf from 'obj2gltf';
import fs from 'fs';
const src = '../car-kit/Models/OBJ format';
const models = fs.readdirSync(src).filter(f=>f.endsWith('.obj') && !/debris|cone|box/.test(f)).map(f=>f.replace('.obj',''));
for (const m of models){
  try { const glb = await obj2gltf(`${src}/${m}.obj`, {binary:true});
    fs.writeFileSync(`glb2/${m}.glb`, glb); console.log('conv', m, glb.length);
  } catch(e){ console.log('ERR', m, e.message); }
}
console.log('DONE', models.length);
