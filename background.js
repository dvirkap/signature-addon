// ============================================================
// FreeSign PDF - Chrome Extension Background Service Worker
// ============================================================

function setupContextMenus() {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: "sign-pdf-link",
      title: "חתום על מסמך מקישור (PDF / Word / Excel)",
      contexts: ["link"]
    });

    chrome.contextMenus.create({
      id: "sign-image",
      title: "חתום על תמונה זו (המר ל-PDF)",
      contexts: ["image"]
    });

    chrome.contextMenus.create({
      id: "sign-pdf-page",
      title: "חתום על המסמך בעמוד הנוכחי",
      contexts: ["page", "frame"]
    });

    chrome.contextMenus.create({
      id: "open-workspace",
      title: "פתח את לוח החתימות",
      contexts: ["action"]
    });
  });
}

chrome.runtime.onInstalled.addListener(setupContextMenus);

chrome.contextMenus.onClicked.addListener(async (info, tab) => {
  if (info.menuItemId === "open-workspace") {
    chrome.tabs.create({ url: chrome.runtime.getURL("editor.html") });
    return;
  }

  if (info.menuItemId === "sign-pdf-link" && info.linkUrl) {
    openEditorWithUrl(info.linkUrl, info.linkUrl.split("/").pop()?.split("?")[0] || "", "");
    return;
  }

  if (info.menuItemId === "sign-image" && info.srcUrl) {
    if (info.srcUrl.startsWith("blob:") && tab?.id != null) {
      await openBlobOrTabDocument(tab.id, info.srcUrl, "web_image.png", "image/png");
    } else {
      openEditorWithUrl(info.srcUrl, "web_image", "image");
    }
    return;
  }

  if (info.menuItemId === "sign-pdf-page" && tab) {
    const candidateUrl = info.frameUrl || tab.url || "";
    if (!candidateUrl) return;
    if (candidateUrl.startsWith("blob:")) {
      await openBlobOrTabDocument(tab.id, candidateUrl, "document.pdf", "application/pdf");
    } else {
      // Try smart detection first in case the page embeds a PDF
      const detected = await detectPageDocuments(tab.id);
      if (detected?.embeddedPdfs?.length > 0 && !detected.isDirectPdf) {
        const target = detected.embeddedPdfs[0];
        if (target.startsWith("blob:")) {
          await openBlobOrTabDocument(tab.id, target, "document.pdf", "application/pdf");
          return;
        }
        openEditorWithUrl(target, "", "");
        return;
      }
      openEditorWithUrl(candidateUrl, "", "");
    }
  }
});

chrome.commands.onCommand.addListener(async (command) => {
  if (command !== "sign-current-tab") return;
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  if (!tab?.id || !tab.url) return;
  const detected = await detectPageDocuments(tab.id);
  const targetUrl = detected?.isDirectPdf
    ? (detected.directUrl || tab.url)
    : (detected?.embeddedPdfs?.[0] || tab.url);
  if (targetUrl.startsWith("blob:")) {
    await openBlobOrTabDocument(tab.id, targetUrl, "document.pdf", "application/pdf");
  } else {
    openEditorWithUrl(targetUrl, "", "");
  }
});

function openEditorWithUrl(targetUrl, fileName, kind) {
  let editorUrl = chrome.runtime.getURL("editor.html") + "?file=" + encodeURIComponent(targetUrl);
  if (fileName) editorUrl += "&name=" + encodeURIComponent(fileName);
  if (kind) editorUrl += "&kind=" + encodeURIComponent(kind);
  chrome.tabs.create({ url: editorUrl });
}

function arrayBufferToBase64(buffer) {
  const bytes = new Uint8Array(buffer);
  const chunkSize = 0x8000;
  let binary = "";
  for (let i = 0; i < bytes.length; i += chunkSize) {
    const chunk = bytes.subarray(i, i + chunkSize);
    binary += String.fromCharCode.apply(null, chunk);
  }
  return btoa(binary);
}

function parseContentDispositionFileName(header) {
  if (!header) return "";
  const utf8Match = header.match(/filename\*\s*=\s*UTF-8''([^;]+)/i);
  if (utf8Match && utf8Match[1]) {
    try {
      return decodeURIComponent(utf8Match[1].trim());
    } catch {
      return utf8Match[1].trim();
    }
  }
  const plainMatch = header.match(/filename\s*=\s*"?([^";]+)"?/i);
  if (plainMatch && plainMatch[1]) {
    return plainMatch[1].trim();
  }
  return "";
}

async function fetchResourceWithCookies(url) {
  const resp = await fetch(url, { credentials: "include" });
  if (!resp.ok) {
    throw new Error(`HTTP ${resp.status}`);
  }
  const contentType = resp.headers.get("content-type") || "";
  const disposition = resp.headers.get("content-disposition") || "";
  let fileName = parseContentDispositionFileName(disposition);
  if (!fileName) {
    try {
      fileName = decodeURIComponent(new URL(url).pathname.split("/").pop() || "");
    } catch {
      fileName = "";
    }
  }
  const buffer = await resp.arrayBuffer();
  return {
    ok: true,
    base64: arrayBufferToBase64(buffer),
    contentType,
    fileName
  };
}

async function openBlobOrTabDocument(tabId, url, fileName, mimeType) {
  try {
    const results = await chrome.scripting.executeScript({
      target: { tabId },
      func: async (targetUrl) => {
        const resp = await fetch(targetUrl, { credentials: "include" });
        if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
        const ct = resp.headers.get("content-type") || "";
        const buf = await resp.arrayBuffer();
        const bytes = new Uint8Array(buf);
        const chunkSize = 0x8000;
        let binary = "";
        for (let i = 0; i < bytes.length; i += chunkSize) {
          binary += String.fromCharCode.apply(null, bytes.subarray(i, i + chunkSize));
        }
        return { base64: btoa(binary), contentType: ct };
      },
      args: [url]
    });
    const payload = results?.[0]?.result;
    if (payload?.base64) {
      await chrome.storage.local.set({
        pendingSignDoc: {
          base64: payload.base64,
          contentType: payload.contentType || mimeType || "",
          fileName: fileName || "document.pdf",
          sourceUrl: url,
          ts: Date.now()
        }
      });
      chrome.tabs.create({ url: chrome.runtime.getURL("editor.html") + "?pending=1" });
      return { ok: true };
    }
    return { ok: false, error: "Empty blob payload" };
  } catch (e) {
    return { ok: false, error: e?.message || String(e) };
  }
}

async function detectPageDocuments(tabId) {
  try {
    const results = await chrome.scripting.executeScript({
      target: { tabId },
      func: () => {
        const docExtRe = /\.(pdf|docx|doc|xlsx|xls|pptx|ppt|rtf|odt|ods)(\?|#|$)/i;
        const ct = (document.contentType || "").toLowerCase();
        const href = location.href || "";
        const isDirectPdf =
          ct.includes("application/pdf") ||
          /\.pdf(\?|#|$)/i.test(href) ||
          href.toLowerCase().includes("content-type=application/pdf");

        const embeddedSet = new Set();
        document.querySelectorAll("embed, object, iframe").forEach((el) => {
          const src = el.getAttribute("src") || el.getAttribute("data") || "";
          const type = (el.getAttribute("type") || "").toLowerCase();
          if (!src) return;
          try {
            const abs = new URL(src, href).href;
            if (type.includes("pdf") || docExtRe.test(abs) || abs.startsWith("blob:")) {
              embeddedSet.add(abs);
            }
          } catch {
            // ignore malformed URL
          }
        });

        const links = [];
        const seen = new Set();
        document.querySelectorAll("a[href]").forEach((a) => {
          const rawHref = a.getAttribute("href");
          if (!rawHref) return;
          try {
            const abs = new URL(rawHref, href).href;
            if (!docExtRe.test(abs) || seen.has(abs)) return;
            seen.add(abs);
            const fallbackName = decodeURIComponent(abs.split("/").pop()?.split("?")[0] || "document");
            const label = (a.innerText || "").trim().replace(/\s+/g, " ").slice(0, 60) || fallbackName;
            links.push({ url: abs, label, fileName: fallbackName });
          } catch {
            // ignore malformed URL
          }
        });

        return {
          isDirectPdf,
          directUrl: href,
          embeddedPdfs: Array.from(embeddedSet).slice(0, 5),
          docLinks: links.slice(0, 8)
        };
      }
    });
    return results?.[0]?.result || { isDirectPdf: false, directUrl: "", embeddedPdfs: [], docLinks: [] };
  } catch {
    return { isDirectPdf: false, directUrl: "", embeddedPdfs: [], docLinks: [] };
  }
}

chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (!message || !message.action) return false;

  if (message.action === "fetchResource" && message.url) {
    fetchResourceWithCookies(message.url)
      .then((res) => sendResponse(res))
      .catch((e) => sendResponse({ ok: false, error: e?.message || String(e) }));
    return true;
  }

  if (message.action === "openBlobOrTabDocument" && message.tabId != null && message.url) {
    openBlobOrTabDocument(message.tabId, message.url, message.fileName, message.mimeType)
      .then((res) => sendResponse(res))
      .catch((e) => sendResponse({ ok: false, error: e?.message || String(e) }));
    return true;
  }

  if (message.action === "detectPageDocuments" && message.tabId != null) {
    detectPageDocuments(message.tabId)
      .then((res) => sendResponse(res))
      .catch(() => sendResponse({ isDirectPdf: false, directUrl: "", embeddedPdfs: [], docLinks: [] }));
    return true;
  }

  return false;
});
