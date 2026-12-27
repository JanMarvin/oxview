import { getDocument, GlobalWorkerOptions, TextLayer } from "../../pdfjs/pdf.min.mjs";

GlobalWorkerOptions.workerSrc = "../../pdfjs/pdf.worker.min.mjs";

const PX_PER_PT = 96 / 72;

async function init() {
    const container = document.getElementById("pdf-scroll");
    const pageInput = document.getElementById("page-input");
    const zoomIndicator = document.getElementById("zoom-indicator");
    const status = document.getElementById("status");
    const searchInput = document.getElementById("search-input");
    const qs = new URLSearchParams(window.location.search);

    let doc;
    try {
        doc = await getDocument({
            url: "./workbook.pdf",
            standardFontDataUrl: "../../pdfjs/standard_fonts/",
            isEvalSupported: false
        }).promise;
    } catch (e) {
        status.textContent = e.name === "PasswordException" ?
            "Password-protected files are not supported" : "Could not load file: " + e.message;
        return;
    }

    const pages = [];
    for (let i = 1; i <= doc.numPages; i++) {
        const page = await doc.getPage(i);
        const div = document.createElement("div");
        div.className = "page";
        container.appendChild(div);
        pages.push({ page, div, visible: false, task: null, textLayer: null });
    }
    document.getElementById("page-count").textContent = "/ " + doc.numPages;
    status.textContent = "";

    let scale = parseFloat(qs.get("zoom")) || 1;
    let current = 0;
    let query = "";
    let matches = [];
    let matchIndex = -1;

    function highlight(entry) {
        if (!entry.textLayer) return;
        const index = pages.indexOf(entry);
        const match = matches[matchIndex];
        entry.textLayer.textDivs.forEach((span, i) => {
            const hit = query !== "" && entry.textLayer.textContentItemsStr[i].toLowerCase().includes(query);
            span.classList.toggle("hit", hit);
            span.classList.toggle("current", hit && !!match && match.page === index && match.item === i);
        });
    }

    function release(entry) {
        if (entry.task) entry.task.cancel();
        if (entry.textLayer) entry.textLayer.cancel();
        entry.task = null;
        entry.textLayer = null;
        entry.div.replaceChildren();
    }

    async function render(entry) {
        if (entry.task) return;
        const viewport = entry.page.getViewport({ scale: scale * PX_PER_PT });
        const ratio = window.devicePixelRatio || 1;
        const canvas = document.createElement("canvas");
        canvas.width = Math.floor(viewport.width * ratio);
        canvas.height = Math.floor(viewport.height * ratio);
        const textDiv = document.createElement("div");
        textDiv.className = "textLayer";
        entry.div.replaceChildren(canvas, textDiv);

        const task = entry.page.render({ canvas, viewport, transform: [ratio, 0, 0, ratio, 0, 0] });
        const textLayer = new TextLayer({
            textContentSource: entry.page.streamTextContent(),
            container: textDiv,
            viewport
        });
        entry.task = task;
        entry.textLayer = textLayer;
        try {
            const [annotations] = await Promise.all([
                entry.page.getAnnotations(), task.promise, textLayer.render()
            ]);
            if (entry.textLayer !== textLayer) return;
            highlight(entry);
            for (const annotation of annotations) {
                if (annotation.subtype !== "Link" || (!annotation.url && !annotation.dest)) continue;
                const [x1, y1] = viewport.convertToViewportPoint(annotation.rect[0], annotation.rect[1]);
                const [x2, y2] = viewport.convertToViewportPoint(annotation.rect[2], annotation.rect[3]);
                const link = document.createElement("a");
                link.className = "link";
                link.style.left = Math.min(x1, x2) + "px";
                link.style.top = Math.min(y1, y2) + "px";
                link.style.width = Math.abs(x2 - x1) + "px";
                link.style.height = Math.abs(y2 - y1) + "px";
                if (annotation.url) {
                    link.href = annotation.url;
                    link.title = annotation.url;
                    link.target = "_blank";
                    link.rel = "noopener noreferrer";
                } else {
                    link.href = "#";
                    link.addEventListener("click", (ev) => {
                        ev.preventDefault();
                        follow(annotation.dest);
                    });
                }
                entry.div.appendChild(link);
            }
        } catch (e) {
            if (e.name !== "RenderingCancelledException" && e.name !== "AbortException") {
                console.error("[oxview] pdf render failed:", e);
            }
        }
    }

    const observer = new IntersectionObserver((records) => {
        for (const record of records) {
            const entry = pages.find((p) => p.div === record.target);
            entry.visible = record.isIntersecting;
            if (entry.visible) render(entry);
            else release(entry);
        }
    }, { root: container, rootMargin: "400px 0px" });

    function scrollToPage(index) {
        current = Math.max(0, Math.min(pages.length - 1, index));
        pageInput.value = current + 1;
        container.scrollTop = pages[current].div.offsetTop - 10;
    }

    async function follow(dest) {
        const target = typeof dest === "string" ? await doc.getDestination(dest) : dest;
        if (!target) return;
        const [ref, mode] = target;
        const index = typeof ref === "object" ? await doc.getPageIndex(ref) : ref;
        scrollToPage(index);
        const top = mode.name === "XYZ" ? target[3] : mode.name === "FitH" ? target[2] : null;
        if (typeof top === "number") {
            const viewport = pages[current].page.getViewport({ scale: scale * PX_PER_PT });
            container.scrollTop += viewport.convertToViewportPoint(0, top)[1];
        }
    }

    function setScale(value) {
        const keep = current;
        scale = Math.max(0.1, Math.min(8, value));
        zoomIndicator.textContent = Math.round(scale * 100) + "%";
        for (const entry of pages) {
            const viewport = entry.page.getViewport({ scale: scale * PX_PER_PT });
            entry.div.style.width = Math.floor(viewport.width) + "px";
            entry.div.style.height = Math.floor(viewport.height) + "px";
            entry.div.style.setProperty("--total-scale-factor", scale * PX_PER_PT);
            entry.div.style.setProperty("--scale-round-x", "1px");
            entry.div.style.setProperty("--scale-round-y", "1px");
            release(entry);
        }
        scrollToPage(keep);
        for (const entry of pages) {
            if (entry.visible) render(entry);
        }
    }

    function fit(wholePage) {
        const viewport = pages[current].page.getViewport({ scale: PX_PER_PT });
        const width = (container.clientWidth - 24) / viewport.width;
        const height = (container.clientHeight - 20) / viewport.height;
        setScale(wholePage ? Math.min(width, height) : width);
    }

    async function search(direction) {
        const value = searchInput.value.toLowerCase();
        if (value !== query) {
            query = value;
            matches = [];
            matchIndex = -1;
            if (query !== "") {
                status.textContent = "Searching\u2026";
                const found = [];
                for (let p = 0; p < pages.length; p++) {
                    const content = await pages[p].page.getTextContent();
                    content.items.forEach((item, i) => {
                        if (item.str.toLowerCase().includes(value)) found.push({ page: p, item: i });
                    });
                }
                if (value !== query) return;
                matches = found;
            }
        }
        if (matches.length > 0) {
            if (matchIndex < 0) {
                const next = matches.findIndex((m) => m.page >= current);
                matchIndex = Math.max(0, next);
            } else {
                matchIndex = (matchIndex + direction + matches.length) % matches.length;
            }
            const match = matches[matchIndex];
            const entry = pages[match.page];
            scrollToPage(match.page);
            if (entry.textLayer) {
                const span = entry.textLayer.textDivs[match.item];
                if (span) span.scrollIntoView({ block: "center", inline: "nearest" });
            }
            status.textContent = (matchIndex + 1) + " / " + matches.length;
        } else {
            status.textContent = query === "" ? "" : "No matches";
        }
        pages.forEach(highlight);
    }

    container.addEventListener("scroll", () => {
        const middle = container.scrollTop + container.clientHeight / 2;
        const index = pages.findIndex((p) => p.div.offsetTop + p.div.offsetHeight >= middle);
        current = index < 0 ? pages.length - 1 : index;
        if (document.activeElement !== pageInput) pageInput.value = current + 1;
    });

    document.getElementById("btn-prev").addEventListener("click", () => scrollToPage(current - 1));
    document.getElementById("btn-next").addEventListener("click", () => scrollToPage(current + 1));
    document.getElementById("btn-zoom-in").addEventListener("click", () => setScale(scale * 1.2));
    document.getElementById("btn-zoom-out").addEventListener("click", () => setScale(scale / 1.2));
    document.getElementById("btn-fit-width").addEventListener("click", () => fit(false));
    document.getElementById("btn-fit-page").addEventListener("click", () => fit(true));
    document.getElementById("search-next").addEventListener("click", () => search(1));
    document.getElementById("search-prev").addEventListener("click", () => search(-1));
    searchInput.addEventListener("keydown", (ev) => {
        if (ev.key === "Enter") search(ev.shiftKey ? -1 : 1);
    });
    pageInput.addEventListener("keydown", (ev) => {
        if (ev.key !== "Enter") return;
        const p = parseInt(pageInput.value, 10);
        if (!isNaN(p)) scrollToPage(p - 1);
    });

    window.addEventListener("keydown", (ev) => {
        if (!ev.metaKey && !ev.ctrlKey) return;
        if (ev.key.toLowerCase() === "f") {
            ev.preventDefault();
            searchInput.focus();
            searchInput.select();
        } else if (ev.key === "+" || ev.key === "=") {
            ev.preventDefault();
            setScale(scale * 1.2);
        } else if (ev.key === "-") {
            ev.preventDefault();
            setScale(scale / 1.2);
        }
    });

    setScale(scale);
    scrollToPage((parseInt(qs.get("page"), 10) || 1) - 1);
    for (const entry of pages) observer.observe(entry.div);
}
init().catch(console.error);
