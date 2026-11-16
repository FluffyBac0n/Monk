'use client';
import {useEffect,useId,useRef,useState} from 'react';
import {createPortal} from 'react-dom';

/** A bounded point picker: even a 100,000-point route renders only nearby choices. */
export function EraPointSelect({value,total,disabled,onChange}:{value:number;total:number;disabled:boolean;onChange:(index:number)=>void}) {
  const id=useId(),root=useRef<HTMLDivElement>(null),input=useRef<HTMLInputElement>(null),menu=useRef<HTMLDivElement>(null);
  const [open,setOpen]=useState(false),[query,setQuery]=useState(''),[active,setActive]=useState(0),[position,setPosition]=useState({left:0,top:0,width:220});
  const valid=/^\d+$/.test(query) && Number(query)>=1 && Number(query)<=total;
  const start=Math.max(0,Math.min(active-10,total-40)),choices=Array.from({length:Math.min(40,total)},(_,i)=>start+i);
  function show(){if(disabled)return;setQuery(value>=0?String(value+1):'');setActive(Math.max(0,value));setOpen(true);}
  function choose(index:number){if(index<0 || index>=total)return;onChange(index);setOpen(false);input.current?.focus();}
  useEffect(()=>{
    if(!open)return;
    function place(){const box=root.current?.getBoundingClientRect();if(box)setPosition({left:Math.max(8,Math.min(box.left,window.innerWidth-228)),top:Math.min(box.bottom+6,window.innerHeight-210),width:Math.max(220,box.width)});}
    function outside(event:PointerEvent){if(!root.current?.contains(event.target as Node) && !menu.current?.contains(event.target as Node))setOpen(false);}
    place();document.addEventListener('pointerdown',outside);window.addEventListener('resize',place);window.addEventListener('scroll',place,true);
    return()=>{document.removeEventListener('pointerdown',outside);window.removeEventListener('resize',place);window.removeEventListener('scroll',place,true);};
  },[open]);
  useEffect(()=>{if(disabled)setOpen(false);},[disabled]);
  useEffect(()=>{menu.current?.querySelector(`[data-point="${active}"]`)?.scrollIntoView({block:'nearest'});},[active,open]);
  return <div className="era-gps-point" ref={root} onBlur={event=>{if(!root.current?.contains(event.relatedTarget) && !menu.current?.contains(event.relatedTarget))setOpen(false);}}>
    <label htmlFor={id}>GPS Point</label><div className="era-gps-input"><input id={id} ref={input} role="combobox" aria-autocomplete="list" aria-expanded={open} aria-controls={`${id}-list`} aria-activedescendant={open && valid?`${id}-point-${active}`:undefined} inputMode="numeric" autoComplete="off" disabled={disabled} value={open?query:value>=0?String(value+1):''} placeholder="Select" onFocus={event=>{show();event.currentTarget.select();}} onChange={event=>{const text=event.target.value;setQuery(text);setOpen(true);if(/^\d+$/.test(text))setActive(Math.max(0,Math.min(total-1,Number(text)-1)));}} onKeyDown={event=>{
      if(event.key==='Escape'){event.preventDefault();setOpen(false);}
      else if(event.key==='Enter'){event.preventDefault();if(open && valid)choose(active);else show();}
      else if(event.key==='ArrowDown' || event.key==='ArrowUp'){event.preventDefault();if(!open)show();else{const next=Math.max(0,Math.min(total-1,active+(event.key==='ArrowDown'?1:-1)));setActive(next);setQuery(String(next+1));}}
    }}/><button type="button" tabIndex={-1} aria-label="Show GPS points" disabled={disabled} onMouseDown={event=>event.preventDefault()} onClick={()=>{if(open)setOpen(false);else{show();input.current?.focus();}}}><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg></button></div>
    {open && createPortal(<div className="report-select-menu era-gps-menu" ref={menu} style={{position:'fixed',...position}} id={`${id}-list`} role="listbox" aria-label="GPS points">{(!query || valid)?choices.map(index=><div key={index} id={`${id}-point-${index}`} data-point={index} role="option" aria-selected={value===index} className={`report-select-option${active===index?' active':''}`} onPointerDown={event=>event.preventDefault()} onPointerMove={()=>setActive(index)} onClick={()=>choose(index)}><span>GPS Point {index+1}</span><span aria-hidden="true">{value===index?'✓':''}</span></div>):<p className="report-helper">Enter 1–{total.toLocaleString()}.</p>}</div>,document.body)}
  </div>;
}
