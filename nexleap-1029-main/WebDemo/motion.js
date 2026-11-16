/* UI-DEV-035. Cancellable presentation transitions; no business-state ownership.
 * Logical modal stack changes synchronously in demo.js. Closing nodes stay inert
 * only until their visual exit is complete. No text glyph is ever scaled.
 */
(() => {
  'use strict';
  const ease='cubic-bezier(.2,.7,.2,1)', reduced=matchMedia('(prefers-reduced-motion: reduce)');
  const entries=new Map(), history=[];let host,screen,bar,root,backdrop,callback,serial=0,ambient=[],routeAnimations=[],savedOverflow=null,pageLock=null;
  const rect=r=>({x:r.x,y:r.y,left:r.left,top:r.top,width:r.width,height:r.height,right:r.right,bottom:r.bottom});
  const localRect=el=>{const a=el.getBoundingClientRect(),b=host.getBoundingClientRect();return {left:a.left-b.left-host.clientLeft,top:a.top-b.top-host.clientTop,width:a.width,height:a.height};};
  const frame=r=>({left:r.left+'px',top:r.top+'px',width:r.width+'px',height:r.height+'px'});
  const visible=el=>{if(!el?.isConnected)return false;const a=el.getBoundingClientRect(),b=screen.getBoundingClientRect();return a.width>0&&a.height>0&&a.bottom>b.top+12&&a.top<b.bottom-12&&a.right>b.left&&a.left<b.right;};
  const duration=(normal=280)=>reduced.matches?100:normal;
  function cancelAnimations(list){list.splice(0).forEach(a=>{try{a.cancel();}catch(_){}});}
  function animate(entry,node,frames,options={}){const a=node.animate(frames,{duration:duration(),easing:ease,fill:'both',...options});entry.animations.push(a);entry.frames.push({target:node.className||node.id,frames:structuredClone(frames),duration:a.effect.getTiming().duration,delay:a.effect.getTiming().delay});return a;}
  function remember(entry,reason){history.push({id:entry.id,kind:entry.kind,state:entry.state,reason,sourceRect:entry.sourceRect,targetRect:entry.targetRect,reduced:entry.reduced,frames:entry.frames.slice(-8)});if(history.length>30)history.shift();}
  function restoreSource(e){if(e.source&&e.sourceHidden){e.source.style.opacity=e.sourceOpacity;e.sourceHidden=false;}}
  function hideSource(e){if(e.source?.isConnected&&!e.sourceHidden){e.sourceOpacity=e.source.style.opacity;e.source.style.opacity='0';e.sourceHidden=true;}}
  function revealMedia(e){if(e.mediaHost){e.mediaHost.style.opacity=e.mediaOpacity||'';e.mediaHost=null;}}
  function unwrap(e){
    e.clone?.remove();e.clone=null;revealMedia(e);if(!e.shell)return;
    const focused=e.panel.contains(document.activeElement)?document.activeElement:null;
    e.shell.before(e.panel);e.shell.remove();e.shell=null;e.panel.removeAttribute('style');
    // Reparenting can blur a still-focused calendar control. Preserve that same
    // control only; never steal focus from another layer, navigation or editor.
    if(focused?.isConnected&&!e.layer.inert&&!e.panel.inert&&e.state!=='closing'&&!document.hidden)focused.focus({preventScroll:true});
  }
  function settleOpen(e,reason='completed'){
    if(!entries.has(e.layer)||e.state==='closing')return;
    const wasOpening=e.state==='opening';cancelAnimations(e.animations);unwrap(e);e.panel.inert=false;e.state='open';e.layer.dataset.motionState='open';remember(e,reason);callback?.();if(wasOpening)e.layer.dispatchEvent(new Event('motionready'));
  }
  function settleClose(e,reason='completed'){
    if(!entries.has(e.layer))return;
    cancelAnimations(e.animations);restoreSource(e);revealMedia(e);e.layer.remove();entries.delete(e.layer);remember(e,reason);const done=e.done;e.done=null;syncAmbient();callback?.();done?.();
  }
  function awaitAnimations(e,done){const ticket=++e.ticket;Promise.all(e.animations.map(a=>a.finished.catch(()=>{}))).then(()=>{if(e.ticket===ticket&&entries.has(e.layer))done();});}
  function lockPage(){
    if(pageLock)return;
    const html=document.documentElement,body=document.body,gutter=innerWidth-html.clientWidth,props=[];
    const set=(node,name,value)=>{props.push([node,name,node.style.getPropertyValue(name),node.style.getPropertyPriority(name)]);node.style.setProperty(name,value);};
    pageLock={x:scrollX,y:scrollY,props};
    if(gutter>0)set(body,'padding-right',(parseFloat(getComputedStyle(body).paddingRight)+gutter)+'px');
    set(html,'overflow','hidden');set(body,'overflow','hidden');
    set(html,'overscroll-behavior','none');set(body,'overscroll-behavior','none');
  }
  function unlockPage(){
    if(!pageLock)return;const saved=pageLock;pageLock=null;
    for(const[node,name,value,priority]of saved.props){if(value)node.style.setProperty(name,value,priority);else node.style.removeProperty(name);}
    window.scrollTo({left:saved.x,top:saved.y,behavior:'instant'});
  }
  function preventBackdropScroll(event){if(entries.size&&!event.target?.closest?.('.modal-panel'))event.preventDefault();}
  function startAmbient(active,instant=false){
    const was=host.classList.contains('motion-modal-active');if(was===active)return;
    const op=getComputedStyle(backdrop).opacity,blur=getComputedStyle(screen).filter;
    cancelAnimations(ambient);host.classList.toggle('motion-modal-active',active);
    if(active){lockPage();if(savedOverflow===null){savedOverflow=screen.style.overflow;screen.style.overflow='hidden';}}
    else{unlockPage();if(savedOverflow!==null){screen.style.overflow=savedOverflow;savedOverflow=null;}}
    if(!instant){
      ambient.push(backdrop.animate([{opacity:op},{opacity:active?1:0}],{duration:duration(260),easing:ease,fill:'none'}));
      [screen,bar].forEach(n=>ambient.push(n.animate([{filter:blur==='none'?'blur(0px)':blur},{filter:active?'blur('+(reduced.matches?3:4)+'px)':'blur(0px)'}],{duration:duration(260),easing:ease,fill:'none'})));
    }
  }
  function syncAmbient(instant=false){startAmbient(entries.size>0,instant);}
  function fadeAmbientOut(delay=0){
    if(!entries.size||[...entries.values()].some(e=>e.state!=='closing'))return;
    const op=getComputedStyle(backdrop).opacity,blur=getComputedStyle(screen).filter;cancelAnimations(ambient);
    ambient.push(backdrop.animate([{opacity:op},{opacity:0}],{duration:duration(260),delay,easing:ease,fill:'both'}));
    [screen,bar].forEach(n=>ambient.push(n.animate([{filter:blur==='none'?'blur(0px)':blur},{filter:'blur(0px)'}],{duration:duration(260),delay,easing:ease,fill:'both'})));
  }
  function geometrySource(source,kind){if(kind==='media')return source?.classList.contains('media-open')||source?.classList.contains('life-cover')?source:(source?.querySelector('img')||source);return kind==='aha'?(source?.closest('.aha-card')?.querySelector('.aha-art')||source):source;}
  function positionCalendar(e){
    const source=visible(e.source)?localRect(e.source):null;
    const desired=source?source.top+Math.min(source.height,76)+8:112;
    // Keep the complete month reachable on short screens; the panel scrolls if needed.
    const top=Math.max(58,Math.min(desired,host.clientHeight-370));
    e.layer.style.setProperty('--calendar-top',top+'px');
  }
  function prepareShell(e,from,to){
    if(!e.shell){const shell=document.createElement('div');shell.className='motion-shell';e.panel.before(shell);shell.appendChild(e.panel);e.shell=shell;}
    Object.assign(e.shell.style,frame(to));
    e.panel.style.width=to.width+'px';e.panel.style.height=to.height+'px';
    e.panel.style.maxHeight='none';e.panel.style.overflow='auto';
    e.sourceRect=from;e.targetRect=to;
  }
  function addSourceImage(e,from,to){
    const sourceImage=e.source?.querySelector('img,video')||(['IMG','VIDEO'].includes(e.source?.tagName)?e.source:null),destination=e.panel.querySelector('.aha-full-image,.shared-media');if(!sourceImage||!destination)return;
    e.clone?.remove();
    const image=document.createElement('img');image.className='motion-source-image';image.src=sourceImage.tagName==='VIDEO'?sourceImage.poster:(sourceImage.currentSrc||sourceImage.src);image.alt='';image.setAttribute('aria-hidden','true');image.style.objectPosition=getComputedStyle(sourceImage).objectPosition;Object.assign(image.style,frame(to));e.layer.appendChild(image);e.clone=image;
    // Keep the actual paused frame through the transition. A poster can differ
    // from the frame the user just tapped, especially in a short LIVE loop.
    const frameSource=e.state==='closing'&&destination.tagName==='VIDEO'?destination:sourceImage;
    if(frameSource.tagName==='VIDEO'&&frameSource.readyState>=2){try{const canvas=document.createElement('canvas');canvas.width=frameSource.videoWidth;canvas.height=frameSource.videoHeight;canvas.getContext('2d').drawImage(frameSource,0,0);image.src=canvas.toDataURL('image/jpeg',.85);}catch(_){/* Keep the approved poster when capture is unavailable. */}}
    if(!e.mediaHost){e.mediaHost=destination.closest('.brand-media')||destination;e.mediaOpacity=e.mediaHost.style.opacity;e.mediaHost.style.opacity='0';}
    e.imageSourceRect=from;e.imageTargetRect=to;
  }
  function open(layer,{kind='sheet',source=null}={}){
    // A new interaction completes previous exits before new geometry is captured.
    for(const e of [...entries.values()])if(e.state==='closing')settleClose(e,'superseded');
    const e={id:++serial,layer,panel:layer.querySelector('.modal-panel'),kind,source:geometrySource(source,kind),focusSource:source,animations:[],frames:[],state:'opening',ticket:0,reduced:reduced.matches,shell:null,done:null};
    entries.set(layer,e);layer.dataset.motionKind=kind;layer.dataset.motionState='opening';
    if(kind==='calendar')positionCalendar(e);
    syncAmbient();
    const to=localRect(e.panel);e.targetRect=to;e.sourceRect=visible(e.source)?localRect(e.source):null;
    if((kind==='aha'||kind==='media')&&e.sourceRect&&!reduced.matches){
      const imageTarget=localRect(e.panel.querySelector('.aha-full-image,.shared-media'));
      prepareShell(e,e.sourceRect,to);addSourceImage(e,e.sourceRect,imageTarget);hideSource(e);
      animate(e,e.shell,[{...frame(e.sourceRect),borderRadius:'18px'},{...frame(to),borderRadius:'24px'}],{duration:300});
      // Geometry finishes first. Text and controls never appear clipped by the
      // expanding shell, and cannot receive focus while visually hidden.
      e.panel.inert=true;
      animate(e,e.panel,[{opacity:0},{opacity:1}],{delay:300,duration:90});
      if(e.clone)animate(e,e.clone,[{...frame(e.sourceRect),borderRadius:'18px'},{...frame(imageTarget),borderRadius:'12px'}],{duration:300});
    }else if(kind==='calendar'&&!reduced.matches){
      const from=e.sourceRect?{...e.sourceRect}:{...to,height:Math.min(64,to.height)};
      prepareShell(e,from,to);animate(e,e.shell,[{...frame(from),borderRadius:'16px'},{...frame(to),borderRadius:'20px'}],{duration:280});
      // As with Aha, never expose full-width text through a half-open shell.
      // Calendar controls become focusable only after geometry + content settle.
      e.panel.inert=true;
      animate(e,e.panel,[{opacity:0},{opacity:1}],{delay:280,duration:90});
    }else{
      const shift=kind==='sheet'&&!reduced.matches?28:0;
      animate(e,e.panel,[{opacity:0,transform:'translateY('+shift+'px)'},{opacity:1,transform:'translateY(0px)'}],{duration:duration(kind==='sheet'?280:220)});
    }
    awaitAnimations(e,()=>settleOpen(e));return e;
  }
  function close(layer,{immediate=false,onDone=null}={}){
    const e=entries.get(layer);if(!e){layer.remove();onDone?.();return;}
    if(e.state==='closing')return;
    const from=localRect(e.shell||e.panel),opacity=getComputedStyle(e.panel).opacity,imageFrom=(e.kind==='aha'||e.kind==='media')?localRect(e.clone||e.panel.querySelector('.aha-full-image,.shared-media')):null;
    e.ticket++;cancelAnimations(e.animations);e.state='closing';e.done=onDone;e.layer.dataset.motionState='closing';if(e.layer.contains(document.activeElement))document.activeElement.blur();e.layer.inert=true;e.layer.setAttribute('aria-hidden','true');
    if(immediate||document.hidden){settleClose(e,'immediate');return;}
    let returnDelay=0;
    if((e.kind==='aha'||e.kind==='media')&&visible(e.source)&&!reduced.matches){
      const to=localRect(e.source),content=e.targetRect;
      prepareShell(e,from,content);e.targetRect=to;
      addSourceImage(e,imageFrom,to);hideSource(e);
      // Visible copy disappears while the panel is still full-sized. An early
      // cancellation with hidden copy returns immediately without an empty wait.
      returnDelay=parseFloat(opacity)>.001?90:0;
      animate(e,e.panel,[{opacity},{opacity:0}],{duration:returnDelay});
      animate(e,e.shell,[{...frame(from),borderRadius:'24px'},{...frame(to),borderRadius:'18px'}],{delay:returnDelay,duration:280});
      if(e.clone)animate(e,e.clone,[{...frame(imageFrom),borderRadius:'12px'},{...frame(to),borderRadius:'18px'}],{delay:returnDelay,duration:280});
    }else if(e.kind==='calendar'&&!reduced.matches){
      const to=visible(e.source)?localRect(e.source):{...from,height:Math.min(64,from.height)};
      // Month changes may alter the open panel's height. Use its current full
      // geometry; retain the opening target only when interrupted mid-expansion.
      const content=e.shell?e.targetRect:from;
      prepareShell(e,from,content);e.targetRect=to;
      returnDelay=parseFloat(opacity)>.001?90:0;
      animate(e,e.panel,[{opacity},{opacity:0}],{duration:returnDelay});
      animate(e,e.shell,[frame(from),frame(to)],{delay:returnDelay,duration:260});
    }else{
      unwrap(e);const shift=e.kind==='sheet'&&!reduced.matches?22:0;
      animate(e,e.panel,[{opacity},{opacity:0,transform:'translateY('+shift+'px)'}],{duration:duration(e.kind==='sheet'?240:180)});
    }
    fadeAmbientOut(returnDelay);awaitAnimations(e,()=>settleClose(e));callback?.();
  }
  function finish(reason='finish'){
    cancelAnimations(routeAnimations);cancelAnimations(ambient);
    for(const e of [...entries.values()]){e.ticket++;if(e.state==='closing')settleClose(e,reason);else settleOpen(e,reason);}
    // settleClose may have scheduled a normal veil exit. An interruption must
    // finish that too; otherwise a new route inherits the old page's blur.
    cancelAnimations(ambient);
    syncAmbient(true);callback?.();
  }
  function reflow(){finish('resize');for(const e of entries.values()){if(e.kind==='calendar')positionCalendar(e);restoreSource(e);e.sourceRect=visible(e.source)?localRect(e.source):null;e.targetRect=localRect(e.panel);}callback?.();}
  function route(kind='forward'){
    cancelAnimations(routeAnimations);const dx=reduced.matches||kind==='tab'?0:kind==='back'?-12:12;
    const a=screen.animate([{opacity:0,transform:'translateX('+dx+'px)'},{opacity:1,transform:'translateX(0px)'}],{duration:duration(kind==='tab'?140:240),easing:ease,fill:'none'});routeAnimations.push(a);
  }
  function init(options){({host,screen,bar,root,onChange:callback}=options);backdrop=document.createElement('div');backdrop.className='motion-backdrop';backdrop.setAttribute('aria-hidden','true');root.prepend(backdrop);addEventListener('resize',reflow);document.addEventListener('wheel',preventBackdropScroll,{passive:false});document.addEventListener('touchmove',preventBackdropScroll,{passive:false});document.addEventListener('visibilitychange',()=>{if(document.hidden)finish('hidden');});addEventListener('pagehide',()=>finish('pagehide'));reduced.addEventListener('change',reflow);}
  function readState(){return {reduced:reduced.matches,locked:savedOverflow!==null,active:entries.size,closing:[...entries.values()].filter(e=>e.state==='closing').length,entries:[...entries.values()].map(e=>({id:e.id,kind:e.kind,state:e.state,sourceRect:e.sourceRect,targetRect:e.targetRect,actualRect:rect((e.shell||e.panel).getBoundingClientRect()),animations:e.animations.map(a=>({playState:a.playState,currentTime:a.currentTime,progress:a.effect.getComputedTiming().progress,keyframes:a.effect.getKeyframes(),duration:a.effect.getTiming().duration}))})),history:structuredClone(history)};}
  window.NEXLEAP_MOTION={init,open,close,finish,reflow,route,readState,isClosing:()=>[...entries.values()].some(e=>e.state==='closing'),isActive:()=>entries.size>0,cancelRoute:()=>cancelAnimations(routeAnimations)};
})();
