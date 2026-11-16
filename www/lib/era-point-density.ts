import type {Segment} from './era';
/** Nested screen-space samples: every point remains in the GPX, only display density changes. */
export function editablePointFeatures(segments:Segment[]) {
  const levels=Array.from({length:17},(_,i)=>i+2),cells=levels.map(()=>new Set<string>());
  return segments.flatMap((segment,si)=>segment.coordinates.map((point,pi)=>{
    const x=(point[0]+180)/360,sin=Math.sin(point[1]*Math.PI/180),y=0.5-Math.log((1+sin)/(1-sin))/(4*Math.PI);
    let minZoom=19;
    for(let i=0;i<levels.length;i++) {
      const scale=512*2**levels[i]/18,key=`${Math.floor(x*scale)}:${Math.floor(y*scale)}`;
      if(!cells[i].has(key)){minZoom=Math.min(minZoom,levels[i]);cells[i].add(key);}
    }
    if(pi===0 || pi===segment.coordinates.length-1)minZoom=2;
    return {type:'Feature' as const,properties:{segment:si,point:pi,minZoom},geometry:{type:'Point' as const,coordinates:point.slice(0,2)}};
  }));
}
