// Emulator-only synthetic account and route data. Never uses production.
const {createRequire}=require('node:module');
const req=createRequire(require('node:path').resolve(__dirname, '../../../functions/package.json'));
process.env.FIRESTORE_EMULATOR_HOST='127.0.0.1:8080';process.env.FIREBASE_AUTH_EMULATOR_HOST='127.0.0.1:9099';
const app=req('firebase-admin/app').initializeApp({projectId:'demo-eurotrex'});
const db=req('firebase-admin/firestore').getFirestore(app), auth=req('firebase-admin/auth').getAuth(app);
(async()=>{
let user;
try { user=await auth.getUserByEmail('incident-qa@example.test'); }
catch(e) { if(e.code!=='auth/user-not-found')throw e; user=await auth.createUser({uid:'incident-lifecycle-qa',email:'incident-qa@example.test',password:'IncidentFixture123!',emailVerified:true}); }
const uid=user.uid;
await db.doc('admins/'+uid).set({});
for(const [id,name,lat,lng] of [['cyprus-e4','Cyprus E4',34.89,32.87],['germany-e4','Germany E4',47.55,10.02]]){
 await db.doc('trails/'+id).set({name,totalDistanceKm:2,country:id==='cyprus-e4'?'Cyprus':'Germany'});
 await db.doc(`trails/${id}/routeMetadata/main`).set({pointCount:3,chunkCount:1,pointStride:2,pointFormat:['lat','lng']});
 await db.doc(`trails/${id}/routeChunks/0000`).set({chunkIndex:0,points:[lat-.006,lng-.006,lat,lng,lat+.005,lng+.005]});
 await db.doc(`trails/${id}/stages/qa-start`).set({name:'QA Start',sequence:1,location:{latitude:lat,longitude:lng},services:{}});
}
console.log('Seeded isolated demo-eurotrex QA account and both trails');await app.delete();
})().catch(e=>{console.error(e.message);process.exit(1)});
