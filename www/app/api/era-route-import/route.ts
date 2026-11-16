import type {Segment} from '@/lib/era';
import {osmSegments, routeSourceLink, waymarkedSegments, type OsmElement} from '@/lib/era-route-source';
export async function GET(request:Request) {
  try {
    const source=routeSourceLink(new URL(request.url).searchParams.get('url') || '');
    let bytes=0;
    const signal=AbortSignal.timeout(25000);
    async function read(url:string) {
      const response=await fetch(url,{signal,redirect:'error',headers:{Accept:'application/json','User-Agent':'EuroTrex trail route importer'}});
      if(!response.ok)throw new Error(`The source returned ${response.status}. Check the route link or upload its GPX file.`);
      const reader=response.body?.getReader();if(!reader)throw new Error('No route data was returned.');
      const chunks:Uint8Array[]=[];
      try {while(true){const {done,value}=await reader.read();if(done)break;bytes+=value.byteLength;if(bytes>8*1024*1024)throw new Error('The route exceeds the 8 MB import limit.');chunks.push(value);}}
      finally {await reader.cancel().catch(()=>{});}
      const decoder=new TextDecoder();return JSON.parse(chunks.map(chunk=>decoder.decode(chunk,{stream:true})).join('')+decoder.decode());
    }
    let segments:Segment[],name:string;
    if(source.provider==='waymarked') {
      const data=await read(`https://hiking.waymarkedtrails.org/api/v1/details/relation/${source.id}?geometry=geojson`);
      segments=waymarkedSegments(data.route);name=data.name || data.ref || `Route ${source.id}`;
    } else {
      const data=await read(`https://api.openstreetmap.org/api/0.6/${source.type}/${source.id}/full.json`);
      const elements:OsmElement[]=data.elements || [];
      const root=elements.find(row=>row.type===source.type && String(row.id)===source.id);
      if(source.type==='relation' && !['hiking','foot','walking'].includes(root?.tags?.route || ''))throw new Error('Choose an OSM hiking or walking route relation.');
      const fetched=new Set([source.id]);
      for(let i=0;i<elements.length;i++)if(elements[i].type==='relation')for(const member of elements[i].members || []) {
        if(member.type!=='relation' || fetched.has(String(member.ref)))continue;
        if(fetched.size>=20)throw new Error('This route has many subroutes. Use its Waymarked Trails link.');
        fetched.add(String(member.ref));
        const child=await read(`https://api.openstreetmap.org/api/0.6/relation/${member.ref}/full.json`);elements.push(...child.elements);
      }
      segments=osmSegments(elements,source.type,source.id);name=root?.tags?.name || root?.tags?.ref || `OSM ${source.id}`;
    }
    return Response.json({segments,source:`${source.provider==='osm'?'OpenStreetMap':'Waymarked Trails'} · ${name}`.slice(0,1000),sourceUrl:source.url,sourceType:'community',attribution:'© OpenStreetMap contributors · ODbL · https://www.openstreetmap.org/copyright'}, {headers:{'Cache-Control':'private, max-age=300'}});
  } catch(error) {
    return Response.json({error:error instanceof Error?error.message:'The route could not be imported. Try a GPX file.'},{status:400,headers:{'Cache-Control':'no-store'}});
  }
}
