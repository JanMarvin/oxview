// Navigation sidebar shared by the pdf, docx and pptx viewers. `entries` is a
// list of { title, level, go }.
export function initOutline(container, entries) {
    const button = document.getElementById("btn-outline");
    if (entries.length === 0) return;

    const sidebar = document.getElementById("outline");
    for (const entry of entries) {
        const item = document.createElement("button");
        item.textContent = entry.title;
        item.title = entry.title;
        item.style.paddingLeft = (8 + 12 * entry.level) + "px";
        item.addEventListener("click", () => {
            sidebar.querySelectorAll(".active").forEach((other) => other.classList.remove("active"));
            item.classList.add("active");
            entry.go();
            // on narrow panes the sidebar covers the page
            if (window.innerWidth < 600) toggle();
        });
        sidebar.appendChild(item);
    }

    function toggle() {
        const open = sidebar.style.display !== "block";
        sidebar.style.display = open ? "block" : "none";
        container.style.left = open && window.innerWidth >= 600 ? sidebar.offsetWidth + "px" : "0";
    }

    button.addEventListener("click", toggle);
    button.style.display = "";
}
