// Writes the page and logs each event that reaches the document.
export const run = () => {
  const document = globalThis.document;
  document.body.innerHTML = '<div id="pad"><span id="knob">knob</span></div><div id="held">held</div><button id="go">go</button>';
  document.getElementById("held").addEventListener("pointerdown", (event) => event.preventDefault());
  for (const name of ["pointerdown", "mousedown", "contextmenu", "pointerup", "mouseup", "click", "auxclick"]) {
    document.addEventListener(name, (event) => {
      const pointer = event.pointerType === undefined ? "" : `, pointer ${event.pointerId} ${event.pointerType} primary ${event.isPrimary}`;
      globalThis.console.log(`${name} #${event.target.id}: button ${event.button}, buttons ${event.buttons}, detail ${event.detail}, trusted ${event.isTrusted}${pointer}`);
    });
  }
  for (const name of ["focusin", "focusout"]) {
    document.addEventListener(name, (event) => globalThis.console.log(`${name} #${event.target.id}`));
  }
};
