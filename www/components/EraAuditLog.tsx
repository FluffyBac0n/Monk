'use client';
import {useEffect, useMemo, useRef, useState} from 'react';
import {watchEraAudit, type EraEvent} from '@/lib/era';
import {auditActionLabel, auditGroup, auditGroups, auditSection, auditSearchText, matchesAuditSearch} from '@/lib/audit-search';
import {ReportSelect} from './ReportSelect';
import {ReportDatePicker} from './ReportDatePicker';

export function EraAuditLog({trailId}: {trailId: string}) {
  const [rows, setRows] = useState<EraEvent[]>([]), [error, setError] = useState(''), [loading, setLoading] = useState(true);
  const [search, setSearch] = useState(''), [group, setGroup] = useState(''), [since, setSince] = useState('');
  const [page, setPage] = useState(0), [attempt, setAttempt] = useState(0);
  const input = useRef<HTMLInputElement>(null), pageSize = 25;
  useEffect(() => {
    setRows([]); setError(''); setLoading(true);
    return watchEraAudit(trailId, events => {setRows(events); setError(''); setLoading(false);}, () => {
      setRows([]); setLoading(false); setError('The audit log could not be loaded. Check your connection and trail access.');
    });
  }, [trailId, attempt]);
  const indexed = useMemo(() => rows.map(row => ({row, text: auditSearchText(row), group: auditGroup(row)})), [rows]);
  const filtered = useMemo(() => indexed.filter(item => (!group || item.group === group)
    && (!since || (item.row.createdAt?.toDate().getTime() ?? 0) >= new Date(`${since}T00:00:00`).getTime())
    && matchesAuditSearch(item.text, search)).map(item => item.row), [indexed, search, group, since]);
  useEffect(() => setPage(0), [search, group, since, trailId]);
  const pages = Math.max(1, Math.ceil(filtered.length / pageSize)), currentPage = Math.min(page, pages - 1);
  const visible = filtered.slice(currentPage * pageSize, (currentPage + 1) * pageSize);
  return <section className="era-audit" aria-label="Audit log">
    <div className="incident-search-toolbar" role="search" aria-label="Search and filter audit log">
      <div className="report-search">
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" aria-hidden="true"><circle cx="10.5" cy="10.5" r="6.5"/><path d="m16 16 5 5"/></svg>
        <input ref={input} type="search" aria-label="Search audit log" placeholder="Search incidents, uploads, names or dates…" value={search} onChange={event => setSearch(event.target.value)}/>
        <span className="report-search-count" role="status">{loading ? 'Loading…' : error ? 'Unavailable' : search || group || since ? `${filtered.length} / ${rows.length} events` : `${rows.length} events`}</span>
        {search && <button type="button" aria-label="Clear audit search" onClick={() => {setSearch(''); input.current?.focus();}}>×</button>}
      </div>
      <div className="incident-search-filters">
        <ReportSelect hideLabel label="Activity" value={group} onChange={setGroup} options={[{value: '', label: 'All activity'}, ...Object.entries(auditGroups).map(([value, label]) => ({value, label}))]}/>
        <ReportDatePicker hideLabel label="Activity since" value={since} onChange={setSince}/>
      </div>
    </div>
    {error && <div className="notice error" role="alert"><p>{error}</p><button type="button" className="button button-secondary" onClick={() => setAttempt(value => value + 1)}>Try again</button></div>}
    {!loading && !error && !filtered.length && <p role="status">{rows.length ? 'No matching activity.' : 'No activity recorded yet.'}</p>}
    {visible.length > 0 && <div className="table-wrap audit-table-wrap">
      <table className="audit-table" aria-label="Audit log entries" role="table">
        <thead role="rowgroup"><tr role="row">
          <th scope="col">Section</th><th scope="col">Activity</th><th scope="col">Reference</th><th scope="col">Performed by</th><th scope="col">Date and time</th>
        </tr></thead>
        <tbody role="rowgroup">{visible.map(event => {
          const timestamp = event.createdAt?.toDate();
          return <tr key={event.id} role="row">
            <td role="cell"><span className="audit-mobile-label" aria-hidden="true">Section</span>{auditSection(event)}</td>
            <td role="cell"><span className="audit-mobile-label" aria-hidden="true">Activity</span><strong>{auditActionLabel(event)}</strong>{event.note && <p className="audit-note">{event.note}</p>}</td>
            <td role="cell"><span className="audit-mobile-label" aria-hidden="true">Reference</span><span className="incident-row-reference">{event.ticketReference || event.recordId || '—'}</span>{event.sectionName && <small>{event.sectionName}</small>}</td>
            <td role="cell"><span className="audit-mobile-label" aria-hidden="true">Performed by</span>{event.actorName || event.actorEmail || event.actorId || '—'}</td>
            <td role="cell"><span className="audit-mobile-label" aria-hidden="true">Date and time</span>{timestamp ? <time dateTime={timestamp.toISOString()}>{timestamp.toLocaleDateString()}<span className="audit-time">{timestamp.toLocaleTimeString()}</span></time> : '—'}</td>
          </tr>;
        })}</tbody>
      </table>
    </div>}
    {pages > 1 && <nav className="incident-pagination" aria-label="Audit log pages">
      <span role="status">{currentPage * pageSize + 1}–{Math.min((currentPage + 1) * pageSize, filtered.length)} of {filtered.length}</span>
      <button type="button" className="button button-secondary" aria-label="Previous page" title="Previous page" disabled={currentPage === 0} onClick={() => setPage(currentPage - 1)}><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="m15 6-6 6 6 6"/></svg></button>
      <span>{currentPage + 1} / {pages}</span>
      <button type="button" className="button button-secondary" aria-label="Next page" title="Next page" disabled={currentPage >= pages - 1} onClick={() => setPage(currentPage + 1)}><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="m9 6 6 6-6 6"/></svg></button>
    </nav>}
  </section>;
}
