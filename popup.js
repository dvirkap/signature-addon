document.addEventListener("DOMContentLoaded", async () => {
  const signCurrentBtn = document.getElementById("sign-current");
  const openEditorBtn = document.getElementById("open-editor");
  const appTitle = document.getElementById("app-title");
  const creditsFooter = document.getElementById("credits-footer");
  const dropArea = document.getElementById("popup-drop-area");
  const fileInput = document.getElementById("popup-file-input");
  const dropLabel = document.getElementById("popup-drop-label");
  const pageLinksSection = document.getElementById("page-links-section");
  const pageLinksTitle = document.getElementById("page-links-title");
  const pageLinksList = document.getElementById("page-links-list");
  const downloadsSection = document.getElementById("downloads-section");
  const downloadsTitle = document.getElementById("downloads-title");
  const downloadsList = document.getElementById("downloads-list");
  const downloadsHint = document.getElementById("downloads-hint");

  const isEn = !navigator.language.startsWith("he");
  if (isEn) {
    document.documentElement.dir = "ltr";
    document.documentElement.lang = "en";
    appTitle.textContent = "FreeSign PDF";
    signCurrentBtn.textContent = "Sign document on current tab";
    openEditorBtn.textContent = "Open signature workspace";
    dropLabel.textContent = "Drop or pick PDF, Word, Excel or Image";
    pageLinksTitle.textContent = "Documents found on this page";
    downloadsTitle.textContent = "Recent downloads";
    creditsFooter.textContent = "FreeSign PDF by Dvir Kaplan";
  } else {
    document.documentElement.dir = "rtl";
    document.documentElement.lang = "he";
    appTitle.textContent = "פשוט לחתום";
    signCurrentBtn.textContent = "חתום על המסמך בעמוד הנוכחי";
    openEditorBtn.textContent = "פתח את לוח החתימות";
    dropLabel.textContent = "גרור או בחר PDF, Word, Excel או תמונה";
    pageLinksTitle.textContent = "מסמכים שנמצאו בעמוד";
    downloadsTitle.textContent = "הורדות אחרונות";
    creditsFooter.textContent = 'FreeSign PDF ע"י דביר קפלן';
  }

  function extBadge(name) {
    const ext = (name || "").split(".").pop()?.toUpperCase() || "DOC";
    return ext.slice(0, 4);
  }

  function openEditorUrl(targetUrl, fileName = "") {
    let url = chrome.runtime.getURL("editor.html") + "?file=" + encodeURIComponent(targetUrl);
    if (fileName) url += "&name=" + encodeURIComponent(fileName);
    chrome.tabs.create({ url });
  }

  function arrayBufferToBase64(buffer) {
    const bytes = new Uint8Array(buffer);
    const chunkSize = 0x8000;
    let binary = "";
    for (let i = 0; i < bytes.length; i += chunkSize) {
      binary += String.fromCharCode.apply(null, bytes.subarray(i, i + chunkSize));
    }
    return btoa(binary);
  }

  async function openPickedFile(file) {
    try {
      const buf = await file.arrayBuffer();
      await chrome.storage.local.set({
        pendingSignDoc: {
          base64: arrayBufferToBase64(buf),
          contentType: file.type || "",
          fileName: file.name || "document.pdf",
          ts: Date.now()
        }
      });
      chrome.tabs.create({ url: chrome.runtime.getURL("editor.html") + "?pending=1" });
    } catch {
      chrome.tabs.create({ url: chrome.runtime.getURL("editor.html") });
    }
  }

  openEditorBtn.addEventListener("click", () => {
    chrome.tabs.create({ url: chrome.runtime.getURL("editor.html") });
  });

  fileInput.addEventListener("change", (e) => {
    const file = e.target.files?.[0];
    if (file) openPickedFile(file);
  });
  dropArea.addEventListener("dragover", (e) => {
    e.preventDefault();
    dropArea.classList.add("dragover");
  });
  dropArea.addEventListener("dragleave", () => dropArea.classList.remove("dragover"));
  dropArea.addEventListener("drop", (e) => {
    e.preventDefault();
    dropArea.classList.remove("dragover");
    const file = e.dataTransfer?.files?.[0];
    if (file) openPickedFile(file);
  });

  // 1. Smart current-tab detection (direct PDF, embedded PDF/iframe, and doc links)
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  if (tab?.id != null && tab.url) {
    const lowerUrl = tab.url.toLowerCase();
    const urlLooksLikePdf =
      lowerUrl.endsWith(".pdf") ||
      lowerUrl.includes("content-type=application/pdf") ||
      (lowerUrl.startsWith("file://") && lowerUrl.endsWith(".pdf"));

    let detected = null;
    try {
      detected = await chrome.runtime.sendMessage({ action: "detectPageDocuments", tabId: tab.id });
    } catch {
      detected = null;
    }

    const activeTargetUrl = (urlLooksLikePdf || detected?.isDirectPdf)
      ? (detected?.directUrl || tab.url)
      : (detected?.embeddedPdfs?.[0] || null);

    if (activeTargetUrl) {
      signCurrentBtn.disabled = false;
      signCurrentBtn.addEventListener("click", async () => {
        if (activeTargetUrl.startsWith("blob:")) {
          const res = await chrome.runtime.sendMessage({
            action: "openBlobOrTabDocument",
            tabId: tab.id,
            url: activeTargetUrl,
            fileName: "document.pdf",
            mimeType: "application/pdf"
          });
          if (!res?.ok) {
            chrome.tabs.create({ url: chrome.runtime.getURL("editor.html") });
          }
        } else {
          openEditorUrl(activeTargetUrl);
        }
      });
    }

    const pageLinks = (detected?.docLinks || []).slice(0, 3);
    if (pageLinks.length > 0) {
      pageLinksSection.style.display = "block";
      pageLinks.forEach((doc) => {
        const btn = document.createElement("button");
        btn.className = "doc-item";
        btn.type = "button";
        const nameSpan = document.createElement("span");
        nameSpan.className = "doc-item-name";
        nameSpan.textContent = doc.label || doc.fileName;
        const badge = document.createElement("span");
        badge.className = "doc-item-badge";
        badge.textContent = extBadge(doc.fileName);
        btn.appendChild(nameSpan);
        btn.appendChild(badge);
        btn.addEventListener("click", () => openEditorUrl(doc.url, doc.fileName));
        pageLinksList.appendChild(btn);
      });
    }
  }

  // 2. Recent Chrome Downloads (1-click sign)
  if (chrome.downloads?.search) {
    try {
      const items = await chrome.downloads.search({
        orderBy: ["-startTime"],
        state: "complete",
        limit: 20
      });
      const supportedRe = /\.(pdf|docx|doc|xlsx|xls|png|jpg|jpeg|webp)$/i;
      const docDownloads = items
        .filter((d) => d.exists !== false && d.filename && supportedRe.test(d.filename))
        .slice(0, 4);

      if (docDownloads.length > 0) {
        downloadsSection.style.display = "block";
        docDownloads.forEach((d) => {
          const shortName = d.filename.split(/[/\\]/).pop() || d.filename;
          const btn = document.createElement("button");
          btn.className = "doc-item";
          btn.type = "button";
          const nameSpan = document.createElement("span");
          nameSpan.className = "doc-item-name";
          nameSpan.textContent = shortName;
          const badge = document.createElement("span");
          badge.className = "doc-item-badge";
          badge.textContent = extBadge(shortName);
          btn.appendChild(nameSpan);
          btn.appendChild(badge);
          btn.addEventListener("click", async () => {
            const fileUrl = d.filename.startsWith("file://")
              ? d.filename
              : "file:///" + d.filename.replace(/\\/g, "/").replace(/^\/+/, "");
            try {
              const res = await chrome.runtime.sendMessage({ action: "fetchResource", url: fileUrl });
              if (res?.ok && res.base64) {
                await chrome.storage.local.set({
                  pendingSignDoc: {
                    base64: res.base64,
                    contentType: res.contentType || d.mime || "",
                    fileName: shortName,
                    ts: Date.now()
                  }
                });
                chrome.tabs.create({ url: chrome.runtime.getURL("editor.html") + "?pending=1" });
                return;
              }
            } catch {
              // Fall through to workspace hint
            }
            downloadsHint.style.display = "block";
            downloadsHint.textContent = isEn
              ? 'Enable "Allow access to file URLs" in extension settings for 1-click local downloads, or pick the file above.'
              : 'כדי לפתוח הורדות מקומיות בקליק אחד, אפשר "גישה לכתובות URL של קבצים" בהגדרות התוסף או גרור את הקובץ למעלה.';
          });
          downloadsList.appendChild(btn);
        });
      }
    } catch {
      // ignore downloads query errors
    }
  }
});
