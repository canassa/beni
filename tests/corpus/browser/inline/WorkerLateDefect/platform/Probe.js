export const install=()=>{
  const Native=globalThis.Worker;
  globalThis.Worker=function(url,options){
    const worker=new Native(url,options);
    worker.addEventListener("message",event=>{
      if(event.data?.probeCleanup){event.stopImmediatePropagation();globalThis.document.querySelector("#stage").textContent=event.data.probeCleanup}
    });
    return worker;
  };
};
// In the worker: the import throws; its finally's cleanup shows at once,
// and the throw reaches the page 200 ms later. The worker's error event is
// cancelled, so the parent gets no ErrorEvent: the late `Defect` frame is
// the only way the throw arrives.
export const fail=value=>{
  const remove=globalThis.removeEventListener.bind(globalThis);
  const post=globalThis.postMessage.bind(globalThis);
  const removed=[];
  globalThis.removeEventListener=(kind,callback)=>{
    remove(kind,callback);
    if(kind==="message"||kind==="messageerror"){
      removed.push(kind);
      if(removed.join(",")==="message,messageerror")post({probeCleanup:"both holds removed"});
    }
  };
  globalThis.postMessage=(data,...rest)=>{
    if(data?.kind==="Defect")globalThis.setTimeout(()=>post(data,...rest),200);
    else post(data,...rest);
  };
  globalThis.addEventListener("error",event=>event.preventDefault());
  throw new globalThis.Error(value);
};
