'use client';
import {useEffect,useState} from 'react';
import {ReportSelect} from './ReportSelect';
import {EraPointsDialog} from './EraPointsDialog';
export type RouteAction={value:string;label:string;button:string;run:()=>void};
export function EraRouteNextSteps({actions,busy,summary}:{actions:RouteAction[];busy:boolean;summary:string}) {
  const [action,setAction]=useState(actions[0]?.value || ''),[workflow,setWorkflow]=useState(false),signature=actions.map(row=>row.value).join(',');
  useEffect(()=>setAction(actions[0]?.value || ''),[signature]);
  const selected=actions.find(row=>row.value===action);
  return <section className="report-review-workflow" aria-label="Next Steps"><div className="report-review-toolbar"><div className="report-transition-controls"><ReportSelect inlineLabel label="Next Steps" value={action} disabled={busy || !actions.length} onChange={setAction} options={actions.length?actions.map(({value,label})=>({value,label})):[{value:'',label:'No action required'}]}/><button type="button" className="text-button report-workflow-link" aria-haspopup="dialog" onClick={()=>setWorkflow(true)}>View workflow</button></div></div><p className="report-action-explanation" role="status">{summary}</p>{selected && <div className="report-transition-confirm"><button type="button" className="button button-primary" disabled={busy} onClick={selected.run}>{busy?'Please wait…':selected.button}</button></div>}{workflow && <EraPointsDialog title="Trail workflow" onClose={()=>setWorkflow(false)}><ol className="report-workflow-guide"><li><div><strong>Edit</strong><p>Import a version or edit the GPX points. Apply any proposed walking section.</p></div></li><li><div><strong>Save & review</strong><p>Save a separate draft, then check the route and its source.</p></div></li><li><div><strong>Approve</strong><p>The responsible organisation approves the version. Editors submit it for approval.</p></div></li><li><div><strong>Export to OSM</strong><p>Export the approved GPX for upload as an OSM trace.</p></div></li></ol></EraPointsDialog>}</section>;
}
