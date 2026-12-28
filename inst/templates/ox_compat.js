// written for old browsers, which cannot run the viewer modules at all
if (!String.prototype.replaceAll) {
    var note = document.createElement("p");
    note.style.cssText = "position: fixed; top: 0; left: 0; right: 0; z-index: 99999; margin: 0; padding: 16px; font: 14px sans-serif; color: #000; background: #fff;";
    note.textContent = "This viewer is too old to show the preview. " +
        "Run the ox_view function again with browser = TRUE to open it in your web browser.";
    document.body.insertBefore(note, document.body.firstChild);
}
