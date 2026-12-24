// ============================================================
// FreeSign PDF - פשוט לחתום
// Dynamic bilingual (HE/EN) rendering, scrolling & rotation.
// ============================================================

// Polyfill chrome.storage for PWA and Mobile WebView
if (typeof chrome === 'undefined' || !chrome.storage) {
  const mockStorage = {
    get: (keys, callback) => {
      return new Promise((resolve) => {
        const result = {};
        const keyList = Array.isArray(keys) ? keys : (typeof keys === 'string' ? [keys] : Object.keys(keys || {}));
        keyList.forEach(key => {
          const val = localStorage.getItem(key);
          if (val !== null) {
            try {
              result[key] = JSON.parse(val);
            } catch {
              result[key] = val;
            }
          } else if (keys && typeof keys === 'object' && !Array.isArray(keys)) {
            result[key] = keys[key];
          }
        });
        if (callback) callback(result);
        resolve(result);
      });
    },
    set: (items, callback) => {
      return new Promise((resolve) => {
        Object.keys(items).forEach(key => {
          const val = items[key];
          localStorage.setItem(key, typeof val === 'string' ? val : JSON.stringify(val));
        });
        if (callback) callback();
        resolve();
      });
    },
    remove: (keys, callback) => {
      return new Promise((resolve) => {
        const keyList = Array.isArray(keys) ? keys : [keys];
        keyList.forEach(key => localStorage.removeItem(key));
        if (callback) callback();
        resolve();
      });
    }
  };

  window.chrome = window.chrome || {};
  window.chrome.storage = {
    local: mockStorage,
    sync: mockStorage
  };
}

let pdfBytes = null;
let pdfFileName = "document.pdf";
let activeFileHandle = null; // File System Access API handle for round-trip save-back
let totalPagesCount = 1;
let savedSignatures = [];
let defaultSignatureId = null;
let placedInstances = [];
let activeInstanceId = null;
let pageDimensions = []; // [{width, height}, ...] in PDF points
let currentLanguage = 'he';
let pdfZoom = 1.35; // Default zoom scale (135% for comfortable viewing width)

// Drawing Canvas variables for signature creator pad
const drawCanvas = document.getElementById('draw-canvas');
const drawCtx = drawCanvas ? drawCanvas.getContext('2d') : null;
let isDrawing = false;
let lastX = 0, lastY = 0;
let drawColor = '#000000';
let drawWeight = 4;
let uploadedOriginalImg = null;

// PDF.js
let pdfjsLib = null;
let pdfjsDoc = null;

// Advanced Drawing Pro and Page Manager State
let currentTool = 'select'; // 'select', 'pencil', 'eraser'
let brushColor = '#000000';
let brushSize = 4;
let eraserShape = 'square'; // 'square', 'circle'

// Axis Lock variables
let axisLockTimeout = null;
let isAxisLocked = false;
let lockedY = 0;
let lockStartPoint = null;
let drawingIsDrawing = false;
let drawingLastX = 0;
let drawingLastY = 0;

// Pages structure array mapping
let pagesStructure = [];

document.addEventListener("DOMContentLoaded", async () => {
  await loadPdfJs();

  initTabs();
  initDrawingPad();
  initSignatureCreator();
  initDropZone();
  initSidebarTabs();
  loadSavedSignatures();
  initScrollDetection();
  initThemes();
  initLanguages();
  initFloatingToolbar();
  initZoomControls();

  const menuToggle = document.getElementById('menu-toggle');
  if (menuToggle) {
    menuToggle.onclick = () => {
      document.querySelector('.sidebar').classList.toggle('active');
    };
  }

  const params = new URLSearchParams(window.location.search);
  const pendingFlag = params.get('pending');
  const pdfUrl = params.get('file');
  const paramName = params.get('name') || '';
  const paramKind = params.get('kind') || '';
  if (pendingFlag === '1') {
    await loadPendingStorageDocument();
  } else if (pdfUrl) {
    loadPdfFromUrl(pdfUrl, paramName, paramKind);
  }
});

async function loadPdfJs() {
  return new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = 'libs/pdf.min.js';
    script.onload = () => {
      pdfjsLib = window.pdfjsLib;
      pdfjsLib.GlobalWorkerOptions.workerSrc = 'libs/pdf.worker.min.js';
      resolve();
    };
    script.onerror = reject;
    document.head.appendChild(script);
  });
}

// ==================== Languages ====================
function initLanguages() {
  const select = document.getElementById('lang-select');
  if (!select) return;
  select.innerHTML = '';
  
  // Hebrew and English first
  const topCodes = ['he', 'en'];
  const otherCodes = Object.keys(appSupportedLanguages)
    .filter(code => !topCodes.includes(code));
    
  otherCodes.sort((a, b) => {
    const nameA = appSupportedLanguages[a] || '';
    const nameB = appSupportedLanguages[b] || '';
    return nameA.localeCompare(nameB);
  });
  
  const allCodes = [...topCodes, ...otherCodes];
  allCodes.forEach(code => {
    const opt = document.createElement('option');
    opt.value = code;
    opt.textContent = appSupportedLanguages[code] || code;
    select.appendChild(opt);
  });

  select.onchange = (e) => {
    const lang = e.target.value;
    currentLanguage = lang;
    chrome.storage.local.set({ selected_lang: lang });
    applyLanguage(lang);
  };
  
  chrome.storage.local.get(['selected_lang'], (r) => {
    const lang = r.selected_lang || 'he';
    currentLanguage = lang;
    select.value = lang;
    applyLanguage(lang);
  });
}

function applyLanguage(lang) {
  document.documentElement.dir = lang === 'he' ? 'rtl' : 'ltr';
  document.documentElement.lang = lang;
  document.title = translations[lang].appName + " - PDF";

  // Translate elements with data-i18n
  document.querySelectorAll('[data-i18n]').forEach(el => {
    const key = el.dataset.i18n;
    if (translations[lang][key]) {
      el.innerHTML = translations[lang][key];
    }
  });

  // Translate placeholders
  document.querySelectorAll('[data-i18n-placeholder]').forEach(el => {
    const key = el.dataset.i18nPlaceholder;
    if (translations[lang][key]) {
      el.placeholder = translations[lang][key];
    }
  });

  // Update dynamic content elements
  updatePageLabel();
  loadSavedSignatures();
}

// ==================== Zoom Controls ====================
function initZoomControls() {
  const zoomInBtn = document.getElementById('zoom-in-btn');
  const zoomOutBtn = document.getElementById('zoom-out-btn');
  
  if (zoomInBtn) {
    zoomInBtn.onclick = () => {
      if (pdfZoom < 3.0) {
        pdfZoom = parseFloat((pdfZoom + 0.15).toFixed(2));
        updateZoomUI();
      }
    };
  }
  
  if (zoomOutBtn) {
    zoomOutBtn.onclick = () => {
      if (pdfZoom > 0.6) {
        pdfZoom = parseFloat((pdfZoom - 0.15).toFixed(2));
        updateZoomUI();
      }
    };
  }
}

function updateZoomUI() {
  const label = document.getElementById('zoom-percent-label');
  if (label) {
    label.textContent = Math.round(pdfZoom * 100) + '%';
  }
  if (pdfjsDoc) {
    renderAllPages();
  }
}

function updatePageLabel() {
  if (!pdfjsDoc) return;
  const pageIdx = getMostVisiblePage();
  const labelEl = document.getElementById('page-num-container-label');
  if (labelEl) {
    labelEl.innerHTML = translations[currentLanguage].pageOf
      .replace('{current}', `<input type="number" id="current-page-num" value="${pageIdx + 1}" min="1" readonly>`)
      .replace('{total}', `<span id="total-pages">${totalPagesCount}</span>`);
  }
}

// ==================== Themes switching ====================
function initThemes() {
  const select = document.getElementById('theme-select');
  select.onchange = (e) => {
    const t = e.target.value;
    document.body.className = 'theme-' + t;
    chrome.storage.local.set({ selected_theme: t });
  };
  chrome.storage.local.get(['selected_theme'], (r) => {
    const t = r.selected_theme || 'light';
    select.value = t;
    document.body.className = 'theme-' + t;
  });
}

// ==================== Tab Switching ====================
function initTabs() {
  const tabMy = document.getElementById('tab-my-signatures');
  const tabNew = document.getElementById('tab-new-signature');
  const tabPM = document.getElementById('tab-page-manager');
  
  const contentMy = document.getElementById('content-my-signatures');
  const contentNew = document.getElementById('content-new-signature');
  const contentPM = document.getElementById('content-page-manager');
  
  tabMy.onclick = () => { setActiveTab(tabMy, contentMy); };
  tabNew.onclick = () => { setActiveTab(tabNew, contentNew); };
  tabPM.onclick = () => { 
    setActiveTab(tabPM, contentPM); 
    renderPageManagerThumbnails(); 
  };
  
  function setActiveTab(activeTab, activeContent) {
    [tabMy, tabNew, tabPM].forEach(t => t.classList.remove('active'));
    [contentMy, contentNew, contentPM].forEach(c => c.style.display = 'none');
    activeTab.classList.add('active');
    activeContent.style.display = 'block';
    if (activeTab === tabNew && document.getElementById('subtab-draw').classList.contains('active')) {
      resizeDrawingCanvas();
    }
  }
}

function initSidebarTabs() {
  const subtabs = ['subtab-draw','subtab-type','subtab-upload'];
  const modes = ['mode-draw','mode-type','mode-upload'];
  subtabs.forEach((tabId, idx) => {
    document.getElementById(tabId).onclick = () => {
      subtabs.forEach(t => document.getElementById(t).classList.remove('active'));
      modes.forEach(m => document.getElementById(m).style.display='none');
      document.getElementById(tabId).classList.add('active');
      document.getElementById(modes[idx]).style.display='flex';
      if (tabId === 'subtab-draw') resizeDrawingCanvas();
    };
  });
}

// ==================== Drawing Pad ====================
function initDrawingPad() {
  document.querySelectorAll('#mode-draw .color-dot').forEach(dot => {
    dot.onclick = () => { document.querySelectorAll('#mode-draw .color-dot').forEach(d => d.classList.remove('active')); dot.classList.add('active'); drawColor = dot.dataset.color; };
  });
  document.getElementById('draw-weight').onchange = e => drawWeight = parseInt(e.target.value);
  document.getElementById('btn-clear-draw').onclick = () => drawCtx.clearRect(0, 0, drawCanvas.width, drawCanvas.height);

  function startDraw(e) { isDrawing = true; const r = drawCanvas.getBoundingClientRect(); lastX = (e.clientX||e.touches[0].clientX) - r.left; lastY = (e.clientY||e.touches[0].clientY) - r.top; }
  function doDraw(e) {
    if (!isDrawing) return;
    const r = drawCanvas.getBoundingClientRect();
    const x = (e.clientX||e.touches[0].clientX) - r.left;
    const y = (e.clientY||e.touches[0].clientY) - r.top;
    drawCtx.beginPath(); drawCtx.moveTo(lastX, lastY); drawCtx.lineTo(x, y);
    drawCtx.strokeStyle = drawColor; drawCtx.lineWidth = drawWeight; drawCtx.lineCap = 'round'; drawCtx.lineJoin = 'round'; drawCtx.stroke();
    lastX = x; lastY = y;
  }
  function stopDraw() { isDrawing = false; }

  drawCanvas.addEventListener('mousedown', startDraw); drawCanvas.addEventListener('mousemove', doDraw);
  drawCanvas.addEventListener('mouseup', stopDraw); drawCanvas.addEventListener('mouseout', stopDraw);
  drawCanvas.addEventListener('touchstart', e => { startDraw(e.touches[0]); e.preventDefault(); }, {passive:false});
  drawCanvas.addEventListener('touchmove', e => { doDraw(e.touches[0]); e.preventDefault(); }, {passive:false});
  drawCanvas.addEventListener('touchend', stopDraw);
}

function resizeDrawingCanvas() {
  const r = drawCanvas.parentElement.getBoundingClientRect();
  drawCanvas.width = r.width; drawCanvas.height = 150;
}

// ==================== Canvas Helpers ====================
function cropCanvas(canvas) {
  const ctx = canvas.getContext("2d"), w = canvas.width, h = canvas.height;
  const data = ctx.getImageData(0, 0, w, h).data;
  let minX=w, minY=h, maxX=0, maxY=0, found=false;
  for (let y=0; y<h; y++) for (let x=0; x<w; x++) { const a = data[(y*w+x)*4+3]; if (a>5) { found=true; minX=Math.min(minX,x); minY=Math.min(minY,y); maxX=Math.max(maxX,x); maxY=Math.max(maxY,y); } }
  if (!found) return canvas;
  minX=Math.max(0,minX-5); minY=Math.max(0,minY-5); maxX=Math.min(w-1,maxX+5); maxY=Math.min(h-1,maxY+5);
  const c2 = document.createElement("canvas"); c2.width=maxX-minX+1; c2.height=maxY-minY+1;
  c2.getContext("2d").drawImage(canvas, minX, minY, c2.width, c2.height, 0, 0, c2.width, c2.height);
  return c2;
}

function compressSignature(canvas) {
  const maxW = 240; let tw = canvas.width, th = canvas.height;
  if (tw > maxW) { const s = maxW/tw; tw = maxW; th *= s; }
  const tc = document.createElement('canvas'); tc.width = tw; tc.height = th;
  tc.getContext('2d').drawImage(canvas, 0, 0, tw, th);
  // Compress as WebP with 0.4 quality (supports transparency, extremely small file size: 1-3KB)
  return tc.toDataURL("image/webp", 0.4);
}

function convertWebpToPng(webpDataUrl) {
  return new Promise(resolve => {
    const img = new Image(); img.src = webpDataUrl;
    img.onload = () => { const c = document.createElement('canvas'); c.width=img.naturalWidth; c.height=img.naturalHeight; c.getContext('2d').drawImage(img,0,0); resolve(c.toDataURL("image/png")); };
    img.onerror = () => resolve(webpDataUrl);
  });
}

// ==================== Signature Creator ====================
function initSignatureCreator() {
  // Save drawn
  document.getElementById('btn-save-draw').onclick = async () => {
    const defaultName = currentLanguage === 'he' ? "חתימה בציור" : "Drawn Signature";
    const name = document.getElementById('draw-name').value.trim() || defaultName;
    const buf = drawCtx.getImageData(0,0,drawCanvas.width,drawCanvas.height);
    if (!Array.prototype.some.call(buf.data, (v,i) => i%4===3 && v>0)) { alert(translations[currentLanguage].alertDrawSomething); return; }
    await saveSignatureToStorage({ id:"sig_"+Date.now(), name, imgData: compressSignature(cropCanvas(drawCanvas)), type:"draw" });
    document.getElementById('draw-name').value = ""; drawCtx.clearRect(0,0,drawCanvas.width,drawCanvas.height);
    document.getElementById('tab-my-signatures').click();
  };

  // Type signature
  const typeInput = document.getElementById('type-input');
  let selectedTypeColor = '#000000', selectedFontFamily = 'Caveat';
  document.querySelectorAll('#type-color-picker .color-dot').forEach(dot => {
    dot.onclick = () => { document.querySelectorAll('#type-color-picker .color-dot').forEach(d=>d.classList.remove('active')); dot.classList.add('active'); selectedTypeColor = dot.dataset.color; updatePreviews(); };
  });
  typeInput.oninput = updatePreviews;
  function updatePreviews() { 
    const fallbackText = currentLanguage === 'he' ? "החתימה שלי" : "My Signature";
    const t = typeInput.value.trim() || fallbackText; 
    document.querySelectorAll('.font-preview-card .preview-text').forEach(el => { el.textContent=t; el.style.color=selectedTypeColor; }); 
  }
  document.querySelectorAll('.font-preview-card').forEach(card => {
    card.onclick = () => { document.querySelectorAll('.font-preview-card').forEach(c=>c.classList.remove('active')); card.classList.add('active'); selectedFontFamily=card.dataset.font; };
  });
  document.getElementById('btn-save-type').onclick = async () => {
    const text = typeInput.value.trim(); if (!text) { alert(currentLanguage==='he'?"אנא הקלד טקסט!":"Please type text!"); return; }
    const defaultName = currentLanguage === 'he' ? "חתימת טקסט" : "Typed Signature";
    const name = document.getElementById('type-name').value.trim() || defaultName;
    const tc = document.createElement('canvas'); tc.width=600; tc.height=150; const tctx=tc.getContext('2d');
    tctx.font = `64px '${selectedFontFamily}', cursive`; tctx.fillStyle = selectedTypeColor; tctx.textBaseline='middle'; tctx.textAlign='center';
    tctx.fillText(text, 300, 75);
    await saveSignatureToStorage({ id:"sig_"+Date.now(), name, imgData: compressSignature(cropCanvas(tc)), type:"text" });
    typeInput.value=""; document.getElementById('type-name').value=""; document.getElementById('tab-my-signatures').click();
  };

  // Upload
  const uploadZone = document.getElementById('upload-dropzone'), imgInput = document.getElementById('image-upload-input');
  const previewContainer = document.getElementById('upload-preview-container'), previewImg = document.getElementById('upload-preview-img');
  const removeBgCb = document.getElementById('remove-bg-checkbox'), bgThreshold = document.getElementById('bg-threshold'), thresholdVal = document.getElementById('threshold-val');

  uploadZone.onclick = () => imgInput.click();
  imgInput.onchange = handleImgUpload;
  uploadZone.addEventListener('dragover', e => { e.preventDefault(); uploadZone.style.borderColor='var(--accent-color)'; });
  uploadZone.addEventListener('dragleave', () => uploadZone.style.borderColor='var(--border-color)');
  uploadZone.addEventListener('drop', e => { e.preventDefault(); uploadZone.style.borderColor='var(--border-color)'; if(e.dataTransfer.files.length){imgInput.files=e.dataTransfer.files; handleImgUpload();} });

  function handleImgUpload() {
    const file = imgInput.files[0]; if (!file) return;
    const reader = new FileReader();
    reader.onload = e => { uploadedOriginalImg = new Image(); uploadedOriginalImg.src = e.target.result; uploadedOriginalImg.onload = () => { uploadZone.style.display='none'; previewContainer.style.display='block'; processUploaded(); }; };
    reader.readAsDataURL(file);
  }
  removeBgCb.onchange = () => { document.getElementById('bg-threshold-group').style.opacity = removeBgCb.checked?"1":"0.5"; processUploaded(); };
  bgThreshold.oninput = e => { thresholdVal.textContent = e.target.value; processUploaded(); };

  window.handleScannedSignatureImage = (base64DataUrl) => {
    document.getElementById('tab-new-signature').click();
    document.getElementById('subtab-upload').click();
    
    uploadedOriginalImg = new Image();
    uploadedOriginalImg.src = base64DataUrl;
    uploadedOriginalImg.onload = () => {
      uploadZone.style.display = 'none';
      previewContainer.style.display = 'block';
      const nameInput = document.getElementById('upload-name');
      if (nameInput) {
        nameInput.value = `סריקה ${new Date().toLocaleDateString('he-IL')}`;
      }
      processUploaded();
    };
  };

  function processUploaded() {
    if (!uploadedOriginalImg) return;
    const c = document.createElement('canvas'); c.width=uploadedOriginalImg.naturalWidth; c.height=uploadedOriginalImg.naturalHeight;
    const ctx = c.getContext('2d'); ctx.drawImage(uploadedOriginalImg, 0, 0);
    if (removeBgCb.checked) {
      const threshold = parseInt(bgThreshold.value);
      const id = ctx.getImageData(0, 0, c.width, c.height); const d = id.data;
      for (let i=0; i<d.length; i+=4) { if ((d[i]+d[i+1]+d[i+2])/3 >= threshold) d[i+3]=0; }
      ctx.putImageData(id, 0, 0);
    }
    previewImg.src = c.toDataURL("image/png");
  }

  document.getElementById('btn-cancel-upload').onclick = () => {
    document.getElementById('upload-name').value = "";
    uploadedOriginalImg = null;
    document.getElementById('upload-dropzone').style.display = 'block';
    document.getElementById('upload-preview-container').style.display = 'none';
    document.getElementById('image-upload-input').value = "";
  };

  document.getElementById('btn-save-upload').onclick = async () => {
    const defaultName = currentLanguage === 'he' ? "חתימה שהועלתה" : "Uploaded Signature";
    const name = document.getElementById('upload-name').value.trim() || defaultName;
    const tc = document.createElement('canvas'); tc.width=previewImg.naturalWidth||400; tc.height=previewImg.naturalHeight||200;
    tc.getContext('2d').drawImage(previewImg, 0, 0);
    await saveSignatureToStorage({ id:"sig_"+Date.now(), name, imgData: compressSignature(cropCanvas(tc)), type:"upload" });
    document.getElementById('upload-name').value=""; uploadedOriginalImg=null; document.getElementById('upload-dropzone').style.display='block'; document.getElementById('upload-preview-container').style.display='none'; document.getElementById('image-upload-input').value="";
    document.getElementById('tab-my-signatures').click();
  };
}

// ==================== Storage ====================
async function saveSignatureToStorage(sig) {
  try {
    let useSync = true;
    let isLocalOnly = false;
    let imgData = sig.imgData;

    // Text signatures only save small metadata, always fits in sync storage
    if (sig.type === "text") {
      useSync = true;
    } else {
      // WebP compressed data check: sync storage quota is 8,192 bytes per item
      if (imgData && imgData.length < 8000) {
        useSync = true;
      } else {
        useSync = false;
        isLocalOnly = true;
      }
    }

    // Get lists
    const syncR = await chrome.storage.sync.get(['signature_list']);
    const localR = await chrome.storage.local.get(['signature_list']);
    
    const syncList = syncR.signature_list || [];
    const localList = localR.signature_list || [];

    if (syncList.length >= 15 || localList.length >= 15) {
      alert(translations[currentLanguage].maxQuota);
      return;
    }

    const newEntry = {
      id: sig.id,
      name: sig.name,
      type: sig.type,
      isLocalOnly: isLocalOnly
    };

    if (sig.type === "text") {
      newEntry.text = sig.text;
      newEntry.color = sig.color;
      newEntry.font = sig.font;
    }

    if (useSync) {
      // Save signature index & image to sync
      syncList.push(newEntry);
      const store = { signature_list: syncList };
      if (sig.type !== "text") {
        store['sigdata_' + sig.id] = imgData;
      }
      await chrome.storage.sync.set(store);

      // Keep local list in sync
      const existsInLocal = localList.some(l => l.id === sig.id);
      if (!existsInLocal) {
        localList.push(newEntry);
        await chrome.storage.local.set({ signature_list: localList });
      }
    } else {
      // Image too large, save image locally and mark metadata as local-only in sync list
      localList.push(newEntry);
      const localStore = { signature_list: localList };
      localStore['sigdata_' + sig.id] = imgData;
      await chrome.storage.local.set(localStore);

      // Save metadata entry in sync list so other devices know it exists (but won't show image)
      syncList.push(newEntry);
      await chrome.storage.sync.set({ signature_list: syncList });
    }

    loadSavedSignatures();
  } catch (e) {
    console.error("Storage save error:", e);
    alert(currentLanguage === 'he' ? "שגיאה בשמירת החתימה." : "Error saving signature.");
  }
}

async function loadSavedSignatures() {
  const container = document.getElementById('signatures-list');
  container.innerHTML = '';

  const syncR = await chrome.storage.sync.get(['signature_list', 'defaultSignatureId']);
  const localR = await chrome.storage.local.get(['signature_list']);
  defaultSignatureId = syncR.defaultSignatureId || null;
  const syncList = syncR.signature_list || [];
  const localList = localR.signature_list || [];
  
  // Merge lists (prefer local attributes if ID matches, in case local holds the image data)
  let merged = [...localList, ...syncList.filter(s => !localList.some(l => l.id === s.id))];
  if (defaultSignatureId) {
    const dIdx = merged.findIndex(s => s.id === defaultSignatureId);
    if (dIdx > 0) {
      const [defSig] = merged.splice(dIdx, 1);
      merged.unshift(defSig);
    }
  }
  savedSignatures = merged;

  if (!merged.length) {
    container.innerHTML = `<div class="empty-state">${translations[currentLanguage].emptyState}</div>`;
    return;
  }

  for (const sig of merged) {
    let imgData = null;

    if (sig.type === "text") {
      // Recreate typed signature image on the fly! Extremely light, syncs perfectly.
      const tc = document.createElement('canvas');
      tc.width = 300;
      tc.height = 80;
      const tctx = tc.getContext('2d');
      tctx.font = `36px '${sig.font}', Pacifico, Caveat, cursive`;
      tctx.fillStyle = sig.color || '#000000';
      tctx.textBaseline = 'middle';
      tctx.textAlign = 'center';
      tctx.fillText(sig.text, 150, 40);
      imgData = compressSignature(cropCanvas(tc));
      sig.imgData = imgData;
    } else {
      // Load drawing/uploaded image
      imgData = (await chrome.storage.local.get(['sigdata_' + sig.id]))['sigdata_' + sig.id]
             || (await chrome.storage.sync.get(['sigdata_' + sig.id]))['sigdata_' + sig.id];
      sig.imgData = imgData;
    }

    // If it's local only, and we are on a device without the image data
    if (!imgData) {
      if (sig.isLocalOnly) {
        // Render a placeholder explaining this is local to another machine
        const card = document.createElement('div');
        card.className = 'sig-card sig-card-local-disabled';
        const titleText = currentLanguage === 'he' ? 'זמין במכשיר המקור בלבד' : 'Available on source device only';
        card.innerHTML = `
          <div class="sig-card-img-wrapper sig-card-local-disabled-wrapper">
            <span style="font-size:24px;">💻</span>
          </div>
          <div class="sig-card-info">
            <span class="sig-card-name">${sig.name} <span class="local-indicator" title="${titleText}">⚠️</span></span>
            <button class="sig-card-delete" data-id="${sig.id}">🗑️</button>
          </div>`;
        card.querySelector('.sig-card-delete').onclick = async e => {
          e.stopPropagation();
          if (confirm(translations[currentLanguage].deleteConfirm.replace('{name}', sig.name))) {
            await deleteSig(sig.id);
          }
        };
        container.appendChild(card);
        continue;
      }
      continue;
    }

    const card = document.createElement('div');
    const isDefault = sig.id === defaultSignatureId;
    card.className = 'sig-card' + (isDefault ? ' is-default' : '');
    const indicatorText = currentLanguage === 'he' ? 'זמין במכשיר זה בלבד' : 'Local machine only';
    const localIndicator = sig.isLocalOnly ? `<span class="local-indicator" title="${indicatorText}">💻</span>` : '';
    const starTitle = isDefault
      ? (currentLanguage === 'he' ? 'בטל חתימת ברירת מחדל' : 'Remove default signature')
      : (currentLanguage === 'he' ? 'הגדר כחתימת ברירת מחדל' : 'Set as default signature');
    const defaultBadge = isDefault
      ? `<span class="sig-default-badge">${currentLanguage === 'he' ? 'ברירת מחדל' : 'Default'}</span>`
      : '';
    
    card.innerHTML = `
      <div class="sig-card-img-wrapper">
        <button class="sig-card-star${isDefault ? ' active' : ''}" data-id="${sig.id}" title="${starTitle}" type="button">${isDefault ? '★' : '☆'}</button>
        ${defaultBadge}
        <img src="${imgData}" alt="${sig.name}">
      </div>
      <div class="sig-card-info">
        <span class="sig-card-name">${sig.name} ${localIndicator}</span>
        <button class="sig-card-delete" data-id="${sig.id}" type="button">🗑️</button>
      </div>`;

    card.onclick = e => {
      if (e.target.closest('.sig-card-delete') || e.target.closest('.sig-card-star')) return;
      placeSignature(sig);
    };

    card.querySelector('.sig-card-star').onclick = async e => {
      e.stopPropagation();
      const nextDefault = sig.id === defaultSignatureId ? null : sig.id;
      defaultSignatureId = nextDefault;
      if (nextDefault) {
        await chrome.storage.sync.set({ defaultSignatureId: nextDefault });
      } else {
        await chrome.storage.sync.remove(['defaultSignatureId']);
      }
      loadSavedSignatures();
    };

    card.querySelector('.sig-card-delete').onclick = async e => {
      e.stopPropagation();
      if (confirm(translations[currentLanguage].deleteConfirm.replace('{name}', sig.name))) {
        await deleteSig(sig.id);
      }
    };
    container.appendChild(card);
  }
}

async function deleteSig(id) {
  try {
    if (defaultSignatureId === id) {
      defaultSignatureId = null;
      await chrome.storage.sync.remove(['defaultSignatureId']);
    }
    // Delete from sync list & data
    const syncR = await chrome.storage.sync.get(['signature_list']);
    if (syncR.signature_list) {
      const newList = syncR.signature_list.filter(s => s.id !== id);
      await chrome.storage.sync.set({ signature_list: newList });
      await chrome.storage.sync.remove(['sigdata_' + id]);
    }
    
    // Delete from local list & data
    const localR = await chrome.storage.local.get(['signature_list']);
    if (localR.signature_list) {
      const newList = localR.signature_list.filter(s => s.id !== id);
      await chrome.storage.local.set({ signature_list: newList });
      await chrome.storage.local.remove(['sigdata_' + id]);
    }

    loadSavedSignatures();
  } catch (e) {
    console.error("Delete signature error:", e);
  }
}

// ==================== PDF Loading ====================
function initDropZone() {
  const dz = document.getElementById('drop-zone'), fi = document.getElementById('pdf-file-input');
  const loadLabel = document.getElementById('load-file-label');

  async function pickWithHandleOrFallback(fallbackClick) {
    if (window.showOpenFilePicker) {
      try {
        const handles = await window.showOpenFilePicker({
          multiple: true,
          types: [
            {
              description: 'Documents & Images',
              accept: {
                'application/pdf': ['.pdf'],
                'application/vnd.openxmlformats-officedocument.wordprocessingml.document': ['.docx'],
                'application/msword': ['.doc'],
                'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': ['.xlsx'],
                'application/vnd.ms-excel': ['.xls'],
                'image/*': ['.png', '.jpg', '.jpeg', '.webp']
              }
            }
          ]
        });
        if (!handles || !handles.length) return;
        const files = [];
        for (const h of handles) {
          files.push(await h.getFile());
        }
        activeFileHandle = handles.length === 1 && files[0].name.toLowerCase().endsWith('.pdf') ? handles[0] : null;
        if (files.length > 1 && files.every(isImageFile)) {
          await loadImagesAsPdf(files);
        } else {
          await loadPdfFile(files[0], activeFileHandle);
        }
        return;
      } catch (e) {
        if (e?.name === 'AbortError') return;
      }
    }
    fallbackClick();
  }

  dz.onclick = () => pickWithHandleOrFallback(() => fi.click());
  if (loadLabel) {
    loadLabel.addEventListener('click', (e) => {
      if (window.showOpenFilePicker && e.target !== fi) {
        e.preventDefault();
        pickWithHandleOrFallback(() => fi.click());
      }
    });
  }
  fi.onchange = async e => {
    const files = Array.from(e.target.files || []);
    if (!files.length) return;
    activeFileHandle = null;
    if (files.length > 1 && files.every(isImageFile)) {
      await loadImagesAsPdf(files);
    } else {
      await loadPdfFile(files[0], null);
    }
  };
  window.addEventListener('dragover', e => e.preventDefault());
  window.addEventListener('drop', e => e.preventDefault());
  dz.addEventListener('dragover', e => { e.preventDefault(); dz.classList.add('dragover'); });
  dz.addEventListener('dragleave', () => dz.classList.remove('dragover'));
  dz.addEventListener('drop', async e => {
    e.preventDefault();
    dz.classList.remove('dragover');
    const files = Array.from(e.dataTransfer?.files || []);
    if (!files.length) return;
    activeFileHandle = null;
    if (files.length > 1 && files.every(isImageFile)) {
      await loadImagesAsPdf(files);
    } else {
      await loadPdfFile(files[0], null);
    }
  });

  // Clipboard paste (Ctrl+V screenshots, images, or PDFs)
  window.addEventListener('paste', async e => {
    if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA')) return;
    const items = Array.from(e.clipboardData?.items || []);
    const files = [];
    for (const item of items) {
      if (item.kind === 'file') {
        const f = item.getAsFile();
        if (f) files.push(f);
      }
    }
    if (!files.length) return;
    e.preventDefault();
    activeFileHandle = null;
    if (files.every(isImageFile)) {
      await loadImagesAsPdf(files);
    } else {
      await loadPdfFile(files[0], null);
    }
  });
}

function isImageFile(fileOrName, contentType = '') {
  const name = typeof fileOrName === 'string' ? fileOrName : (fileOrName?.name || '');
  const type = contentType || (typeof fileOrName === 'object' ? (fileOrName?.type || '') : '');
  if (type.toLowerCase().startsWith('image/')) return true;
  return /\.(png|jpe?g|webp|gif|bmp)$/i.test(name);
}

function base64ToUint8Array(base64) {
  const binary = atob(base64);
  const len = binary.length;
  const bytes = new Uint8Array(len);
  for (let i = 0; i < len; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

async function imageBytesToPngBytes(bytes, mimeType) {
  return new Promise((resolve, reject) => {
    const blob = new Blob([bytes], { type: mimeType || 'image/png' });
    const url = URL.createObjectURL(blob);
    const img = new Image();
    img.onload = () => {
      try {
        const c = document.createElement('canvas');
        c.width = img.naturalWidth || 1024;
        c.height = img.naturalHeight || 1024;
        const ctx = c.getContext('2d');
        ctx.fillStyle = '#FFFFFF';
        ctx.fillRect(0, 0, c.width, c.height);
        ctx.drawImage(img, 0, 0);
        c.toBlob(async (pngBlob) => {
          URL.revokeObjectURL(url);
          if (!pngBlob) { reject(new Error('PNG conversion failed')); return; }
          resolve(new Uint8Array(await pngBlob.arrayBuffer()));
        }, 'image/png');
      } catch (err) {
        URL.revokeObjectURL(url);
        reject(err);
      }
    };
    img.onerror = () => {
      URL.revokeObjectURL(url);
      reject(new Error('Failed to decode image'));
    };
    img.src = url;
  });
}

async function loadImageBytesAsPdf(imageItems, suggestedName = 'image_document.pdf') {
  const doc = await PDFLib.PDFDocument.create();
  for (const item of imageItems) {
    const bytes = item.bytes;
    const lowerType = (item.type || '').toLowerCase();
    const lowerName = (item.name || '').toLowerCase();
    let embedded;
    if (lowerType.includes('jpeg') || lowerType.includes('jpg') || /\.jpe?g$/.test(lowerName)) {
      embedded = await doc.embedJpg(bytes);
    } else if (lowerType.includes('png') || lowerName.endsWith('.png')) {
      embedded = await doc.embedPng(bytes);
    } else {
      const pngBytes = await imageBytesToPngBytes(bytes, lowerType || 'image/png');
      embedded = await doc.embedPng(pngBytes);
    }
    const { width, height } = embedded.scale(1);
    const page = doc.addPage([width, height]);
    page.drawImage(embedded, { x: 0, y: 0, width, height });
  }
  const dotIdx = suggestedName.lastIndexOf('.');
  const base = dotIdx !== -1 ? suggestedName.substring(0, dotIdx) : suggestedName;
  pdfFileName = `${base}.pdf`;
  pdfBytes = new Uint8Array(await doc.save());
  renderPdf();
}

async function loadImagesAsPdf(files) {
  const items = [];
  for (const f of files) {
    items.push({
      bytes: new Uint8Array(await f.arrayBuffer()),
      type: f.type || '',
      name: f.name || 'image.png'
    });
  }
  await loadImageBytesAsPdf(items, files[0]?.name || 'scanned_images.pdf');
}

async function loadPendingStorageDocument() {
  try {
    const res = await chrome.storage.local.get('pendingSignDoc');
    const doc = res?.pendingSignDoc;
    if (!doc?.base64) return;
    await chrome.storage.local.remove('pendingSignDoc');
    const bytes = base64ToUint8Array(doc.base64);
    const name = doc.fileName || 'document.pdf';
    const ct = doc.contentType || '';
    const file = new File([bytes], name, { type: ct });
    await routeLoadedBytes(bytes, name, ct, file);
  } catch (e) {
    console.error('Failed loading pending document:', e);
  }
}

async function routeLoadedBytes(bytes, fileName, contentType = '', fileObj = null) {
  const lowerName = (fileName || '').toLowerCase();
  const lowerType = (contentType || '').toLowerCase();
  const isPdfMagic = bytes.length >= 4 && bytes[0] === 0x25 && bytes[1] === 0x50 && bytes[2] === 0x44 && bytes[3] === 0x46;

  if (isPdfMagic || lowerType.includes('application/pdf') || lowerName.endsWith('.pdf')) {
    pdfFileName = lowerName.endsWith('.pdf') ? fileName : `${fileName || 'document'}.pdf`;
    pdfBytes = bytes;
    renderPdf();
    return;
  }

  if (isImageFile(fileName, contentType)) {
    await loadImageBytesAsPdf([{ bytes, type: contentType, name: fileName }], fileName || 'image.pdf');
    return;
  }

  const fakeFile = fileObj || new File([bytes], fileName || 'document', { type: contentType });
  await loadPdfFile(fakeFile, null);
}

async function loadPdfFile(file, fileHandle = null) {
  const fileName = file.name || 'document';
  if (fileHandle !== undefined) activeFileHandle = fileHandle;

  if (isImageFile(file)) {
    try {
      await loadImagesAsPdf([file]);
    } catch (e) {
      console.error('Image-to-PDF conversion error:', e);
      alert('שגיאה בטעינת התמונה: ' + (e.message || e));
    }
    return;
  }
  
  if (typeof LocalOfficeEngine !== 'undefined' && LocalOfficeEngine.isOfficeFile(fileName)) {
    const fileInfo = document.getElementById('file-info');
    if (fileInfo) {
      fileInfo.innerHTML = `<span style="color:var(--accent-color); font-weight:bold;">⏳ מעבד מסמך (${fileName}) מקומית במכשיר...</span>`;
    }
    
    const dz = document.getElementById('drop-zone');
    const origDzContent = dz ? dz.innerHTML : '';
    if (dz) {
      dz.innerHTML = `
        <span class="drop-zone-icon">⚡</span>
        <h3 id="local-convert-status">ממיר את מסמך ה-Office ל-PDF במכשיר...</h3>
        <p>100% מקומי ללא אינטרנט • פונטים ועברית מלאה (RTL)</p>
      `;
    }

    try {
      const statusEl = document.getElementById('local-convert-status');
      const onProgress = msg => {
        if (statusEl) statusEl.textContent = msg;
        if (fileInfo) fileInfo.innerHTML = `<span style="color:var(--accent-color); font-weight:bold;">⏳ ${msg}</span>`;
      };

      const pdfData = await LocalOfficeEngine.convertToPdf(file, fileName, onProgress);
      const dotIdx = fileName.lastIndexOf('.');
      const baseName = dotIdx !== -1 ? fileName.substring(0, dotIdx) : fileName;
      pdfFileName = `${baseName}.pdf`;
      pdfBytes = new Uint8Array(pdfData);
      renderPdf();
    } catch (e) {
      console.error("Local Office conversion error:", e);
      alert('שגיאה בהמרת המסמך ל-PDF: ' + (e.message || e));
      if (dz) {
        dz.innerHTML = origDzContent;
      }
    }
    return;
  }

  if (typeof OfficeConverter !== 'undefined' && OfficeConverter.isOfficeFile(fileName)) {
    const fileInfo = document.getElementById('file-info');
    if (fileInfo) {
      fileInfo.innerHTML = `<span style="color:var(--accent-color); font-weight:bold;">⏳ ממיר מסמך (${fileName}) ל-PDF...</span>`;
    }
    
    const dz = document.getElementById('drop-zone');
    const origDzContent = dz ? dz.innerHTML : '';
    if (dz) {
      dz.innerHTML = `
        <span class="drop-zone-icon">⚙️</span>
        <h3>ממיר את מסמך ה-Office ל-PDF...</h3>
        <p>שומר על פונטים וכיווניות עברית מלאה (RTL)</p>
      `;
    }

    try {
      const pdfArrayBuffer = await OfficeConverter.convertToPdf(file, fileName);
      const dotIdx = fileName.lastIndexOf('.');
      const baseName = dotIdx !== -1 ? fileName.substring(0, dotIdx) : fileName;
      pdfFileName = `${baseName}.pdf`;
      pdfBytes = new Uint8Array(pdfArrayBuffer);
      renderPdf();
    } catch (e) {
      console.error("Office conversion error:", e);
      alert('שגיאה בהמרת המסמך ל-PDF: ' + (e.message || e));
      if (dz) {
        dz.innerHTML = origDzContent;
      }
    }
    return;
  }

  pdfFileName = file.name;
  const reader = new FileReader();
  reader.onload = e => { pdfBytes = new Uint8Array(e.target.result); renderPdf(); };
  reader.readAsArrayBuffer(file);
}

async function loadPdfFromUrl(url, preferredName = '', preferredKind = '') {
  document.getElementById('file-info').innerHTML = `<span>${translations[currentLanguage].loadingPdfText}</span>`;
  try {
    let bytes = null;
    let contentType = '';
    let resolvedName = preferredName || '';

    try {
      const resp = await fetch(url, { credentials: 'include' });
      if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
      contentType = resp.headers.get('content-type') || '';
      bytes = new Uint8Array(await resp.arrayBuffer());
    } catch (directErr) {
      // Fallback via background service worker (bypasses page CORS and carries cookies)
      if (chrome?.runtime?.sendMessage) {
        const bgRes = await chrome.runtime.sendMessage({ action: 'fetchResource', url });
        if (!bgRes?.ok || !bgRes.base64) throw new Error(bgRes?.error || directErr.message);
        bytes = base64ToUint8Array(bgRes.base64);
        contentType = bgRes.contentType || '';
        if (!resolvedName && bgRes.fileName) resolvedName = bgRes.fileName;
      } else {
        throw directErr;
      }
    }

    if (!resolvedName) {
      try { resolvedName = decodeURIComponent(new URL(url).pathname.split('/').pop() || 'document.pdf'); }
      catch { resolvedName = 'download.pdf'; }
    }
    if (preferredKind === 'image' && !contentType.startsWith('image/')) {
      contentType = 'image/png';
    }
    await routeLoadedBytes(bytes, resolvedName, contentType);
  } catch (e) {
    console.error("Fetch error:", e);
    document.getElementById('file-info').innerHTML = `<span style="color:var(--error-color);">${translations[currentLanguage].loadingError}</span>`;
    alert(translations[currentLanguage].loadPdfFailed);
  }
}

// ==================== PDF Rendering (Multi-page scrolling) ====================
async function renderPdf() {
  document.getElementById('drop-zone').style.display = 'none';
  document.getElementById('pages-container').style.display = 'flex';
  document.getElementById('page-controls').style.display = 'flex';
  document.getElementById('download-pdf').style.display = 'inline-flex';
  const saveAsBtn = document.getElementById('save-as-pdf');
  if (saveAsBtn && (window.showSaveFilePicker || activeFileHandle)) saveAsBtn.style.display = 'inline-flex';
  const shareBtn = document.getElementById('share-pdf');
  if (shareBtn && typeof navigator.share === 'function') shareBtn.style.display = 'inline-flex';
  document.getElementById('file-info').innerHTML = `<span>${pdfFileName}</span>`;
  document.getElementById('floating-toolbar').style.display = 'flex';
  document.getElementById('zoom-controls').style.display = 'flex';

  placedInstances = [];
  pageDimensions = [];
  
  const container = document.getElementById('pages-container');

  try {
    // Load with PDF.js
    pdfjsDoc = await pdfjsLib.getDocument({
      data: pdfBytes.slice(0),
      cMapUrl: 'https://cdn.jsdelivr.net/npm/pdfjs-dist@3.11.174/cmaps/',
      cMapPacked: true,
      standardFontDataUrl: 'https://cdn.jsdelivr.net/npm/pdfjs-dist@3.11.174/standard_fonts/',
      disableFontFace: true
    }).promise;

    totalPagesCount = pdfjsDoc.numPages;
    
    // Load PDF-lib for dimensions
    const pdfLibDoc = await PDFLib.PDFDocument.load(pdfBytes.slice(0));
    for (let i = 0; i < pdfLibDoc.getPageCount(); i++) {
      const pg = pdfLibDoc.getPage(i);
      const { width, height } = pg.getSize();
      pageDimensions.push({ width, height });
    }

    // Initialize Pages Structure
    pagesStructure = [];
    for (let i = 1; i <= totalPagesCount; i++) {
      pagesStructure.push({
        id: `p_${Date.now()}_${i}_${Math.floor(Math.random()*1000)}`,
        originalIndex: i - 1,
        rotation: 0,
        drawingDataUrl: null
      });
    }

    await renderAllPages();

  } catch (err) {
    console.error("PDF load error:", err);
    alert(translations[currentLanguage].loadingPdfAlert);
  }
}

async function renderAllPages() {
  // Save drawing content of current view canvases before re-rendering
  saveAllDrawingCanvases();

  const container = document.getElementById('pages-container');
  container.innerHTML = ''; // Clear viewport

  // Update total pages label
  const totalPagesLabel = document.getElementById('total-pages');
  if (totalPagesLabel) totalPagesLabel.textContent = pagesStructure.length;

  for (let idx = 0; idx < pagesStructure.length; idx++) {
    const p = pagesStructure[idx];
    await renderPageStructure(p, idx);
  }

  // Restore placed instances
  placedInstances.forEach(inst => {
    if (pagesStructure.some(p => p.id === inst.pageId)) {
      renderPlacedInstance(inst);
    }
  });

  updatePageLabel();
  
  // Update Page Manager Sidebar if it is visible
  if (document.getElementById('content-page-manager').style.display === 'block') {
    renderPageManagerThumbnails();
  }
}

async function renderPageStructure(p, idx) {
  const container = document.getElementById('pages-container');
  const pageNum = idx + 1;

  // Create page DOM structure
  const pageContainer = document.createElement('div');
  pageContainer.className = 'page-container';
  pageContainer.id = `page-container-${p.id}`;
  pageContainer.dataset.pageId = p.id;
  pageContainer.dataset.pageIndex = idx;

  const label = document.createElement('div');
  label.className = 'page-number-label';
  label.textContent = currentLanguage === 'he' ? `עמוד ${pageNum} מתוך ${pagesStructure.length}` : `Page ${pageNum} of ${pagesStructure.length}`;
  pageContainer.appendChild(label);

  const renderArea = document.createElement('div');
  renderArea.className = 'page-render-area';
  renderArea.id = `page-render-area-${p.id}`;

  const canvas = document.createElement('canvas');
  canvas.id = `page-canvas-${p.id}`;
  canvas.style.display = 'none';
  renderArea.appendChild(canvas);

  const img = document.createElement('img');
  img.id = `page-image-${p.id}`;
  img.className = 'page-image';
  img.alt = `עמוד ${pageNum}`;
  renderArea.appendChild(img);

  // Drawing Canvas (Pencil Pro / Eraser Pro Layer)
  const drawingCanvas = document.createElement('canvas');
  drawingCanvas.id = `drawing-canvas-${p.id}`;
  drawingCanvas.className = 'drawing-canvas';
  renderArea.appendChild(drawingCanvas);

  // Signature overlay
  const overlay = document.createElement('div');
  overlay.id = `signature-overlay-${p.id}`;
  overlay.className = 'signature-overlay';
  overlay.dataset.pageId = p.id;
  overlay.addEventListener('click', (e) => {
    if (currentTool !== 'select') return;
    if (e.target !== overlay) return;
    const validSigs = savedSignatures.filter(s => s && s.imgData);
    const chosen = (defaultSignatureId && validSigs.find(s => s.id === defaultSignatureId))
      || (validSigs.length === 1 ? validSigs[0] : null);
    if (!chosen) return;
    const rect = overlay.getBoundingClientRect();
    if (!rect.width || !rect.height) return;
    const rx = (e.clientX - rect.left) / rect.width;
    const ry = (e.clientY - rect.top) / rect.height;
    placeSignature(chosen, { pageId: p.id, rx, ry });
  });
  renderArea.appendChild(overlay);

  pageContainer.appendChild(renderArea);
  container.appendChild(pageContainer);

  // Load using PDF.js
  const page = await pdfjsDoc.getPage(p.originalIndex + 1);
  const RENDER_SCALE = 1.8;
  const viewport = page.getViewport({ scale: RENDER_SCALE * pdfZoom });

  canvas.width = viewport.width;
  canvas.height = viewport.height;
  const ctx = canvas.getContext('2d');

  await page.render({
    canvasContext: ctx,
    viewport: viewport,
    intent: 'display'
  }).promise;

  img.src = canvas.toDataURL('image/png');

  const displayW = viewport.width / RENDER_SCALE;
  const displayH = viewport.height / RENDER_SCALE;

  img.style.width = displayW + 'px';
  img.style.height = displayH + 'px';
  renderArea.style.width = displayW + 'px';
  renderArea.style.height = displayH + 'px';
  overlay.style.width = displayW + 'px';
  overlay.style.height = displayH + 'px';

  // Set drawing canvas internal resolution matching rendering
  drawingCanvas.width = viewport.width;
  drawingCanvas.height = viewport.height;
  
  // Set pointerEvents and state
  drawingCanvas.style.pointerEvents = currentTool === 'select' ? 'none' : 'auto';

  // Restore drawing (if exists)
  if (p.drawingDataUrl) {
    const dImg = new Image();
    dImg.src = p.drawingDataUrl;
    dImg.onload = () => {
      drawingCanvas.getContext('2d').drawImage(dImg, 0, 0);
    };
  }

  // Apply UI rotation (handles swaped width/height cleanly)
  applyRotationUI(renderArea, p.rotation, displayW, displayH);

  // Setup canvas drawing events
  setupDrawingEvents(drawingCanvas, p.id);
}

function applyRotationUI(renderArea, rotation, w, h) {
  rotation = (rotation % 360 + 360) % 360;
  renderArea.style.transform = `rotate(${rotation}deg)`;
  
  const container = renderArea.parentElement;
  if (rotation === 90 || rotation === 270) {
    container.style.width = h + 'px';
    container.style.height = w + 'px';
    const diff = (w - h) / 2;
    renderArea.style.left = -diff + 'px';
    renderArea.style.top = diff + 'px';
  } else {
    container.style.width = w + 'px';
    container.style.height = h + 'px';
    renderArea.style.left = '0px';
    renderArea.style.top = '0px';
  }
}

// ==================== Scroll Detection ====================
function initScrollDetection() {
  const viewport = document.getElementById('pdf-viewport');
  viewport.addEventListener('scroll', () => {
    if (!pdfjsDoc) return;
    const pageIdx = getMostVisiblePage();
    const pageNumInput = document.getElementById('current-page-num');
    if (pageNumInput) pageNumInput.value = pageIdx + 1;
  });
}

function getMostVisiblePage() {
  const viewport = document.getElementById('pdf-viewport');
  const rect = viewport.getBoundingClientRect();
  const viewportCenter = rect.top + rect.height / 2;

  let closestPageIdx = 0;
  let closestDist = Infinity;

  const pageContainers = document.querySelectorAll('.page-container');
  pageContainers.forEach((container, idx) => {
    const r = container.getBoundingClientRect();
    const pageCenter = r.top + r.height / 2;
    const dist = Math.abs(viewportCenter - pageCenter);
    if (dist < closestDist) {
      closestDist = dist;
      closestPageIdx = idx;
    }
  });
  return closestPageIdx;
}

// ==================== Signature Placement ====================
function placeSignature(sig, clickPos = null) {
  if (!pdfjsDoc) { alert(translations[currentLanguage].loadPdfFirst); return; }

  const p = clickPos?.pageId
    ? pagesStructure.find(pg => pg.id === clickPos.pageId)
    : pagesStructure[getMostVisiblePage()];
  if (!p) return;

  const overlay = document.getElementById(`signature-overlay-${p.id}`);
  if (!overlay) return;

  const img = new Image(); img.src = sig.imgData;
  img.onload = () => {
    const aspect = img.naturalWidth / img.naturalHeight;
    const defaultW = 130, defaultH = defaultW / aspect;
    const oW = overlay.clientWidth, oH = overlay.clientHeight;
    const rw = defaultW / oW;
    const rh = defaultH / oH;

    let rx = ((oW - defaultW) / 2) / oW;
    let ry = ((oH - defaultH) / 2) / oH;
    if (clickPos && typeof clickPos.rx === 'number' && typeof clickPos.ry === 'number') {
      rx = Math.max(0, Math.min(1 - rw, clickPos.rx - rw / 2));
      ry = Math.max(0, Math.min(1 - rh, clickPos.ry - rh / 2));
    }

    const inst = {
      id: "placed_" + Date.now() + "_" + Math.floor(Math.random()*1000),
      pageId: p.id,
      rx,
      ry,
      rw,
      rh,
      aspectRatio: aspect,
      rotation: 0,
      imgData: sig.imgData
    };
    placedInstances.push(inst);
    renderPlacedInstance(inst);
    selectInstance(inst.id);
  };
}

function renderPlacedInstance(inst) {
  const overlay = document.getElementById(`signature-overlay-${inst.pageId}`);
  if (!overlay) return;

  const existingEl = document.getElementById(inst.id);
  if (existingEl) existingEl.remove();

  const oW = overlay.clientWidth, oH = overlay.clientHeight;

  const el = document.createElement('div');
  el.className = 'sig-instance'; el.id = inst.id;
  el.style.left = (inst.rx * oW) + 'px';
  el.style.top = (inst.ry * oH) + 'px';
  el.style.width = (inst.rw * oW) + 'px';
  el.style.height = (inst.rh * oH) + 'px';
  el.style.transform = `rotate(${inst.rotation}deg)`;
  
  if (currentTool !== 'select') {
    el.style.pointerEvents = 'none';
  }

  el.innerHTML = `<img src="${inst.imgData}" draggable="false"><button class="delete-btn" title="${translations[currentLanguage].deleteTooltip}">×</button>
    <div class="rotate-line"></div><div class="rotate-handle" title="${translations[currentLanguage].snapTooltip}"></div>
    <div class="resize-handle top-left"></div><div class="resize-handle top-right"></div>
    <div class="resize-handle bottom-left"></div><div class="resize-handle bottom-right"></div>`;

  overlay.appendChild(el);
  setupInteraction(inst, el, overlay);
}

function selectInstance(id) {
  activeInstanceId = id;
  document.querySelectorAll('.sig-instance').forEach(el => el.classList.remove('active'));
  const el = document.getElementById(id); if (el) el.classList.add('active');
}

function setupInteraction(inst, el, overlay) {
  const delBtn = el.querySelector('.delete-btn');
  delBtn.onclick = e => { e.stopPropagation(); placedInstances = placedInstances.filter(i=>i.id!==inst.id); el.remove(); };

  // Dragging
  let dragging=false, sx=0, sy=0, sl=0, st=0;
  function startDrag(e) {
    dragging=true; sx=e.clientX; sy=e.clientY; sl=parseFloat(el.style.left)||0; st=parseFloat(el.style.top)||0;
    document.addEventListener('mousemove', onDrag); document.addEventListener('mouseup', endDrag);
    document.addEventListener('touchmove', onTouchDrag, {passive:false}); document.addEventListener('touchend', endDrag);
  }
  function onDrag(e) {
    if(!dragging) return;
    let nl = sl + (e.clientX-sx), nt = st + (e.clientY-sy);
    nl = Math.max(0, Math.min(nl, overlay.clientWidth - el.offsetWidth));
    nt = Math.max(0, Math.min(nt, overlay.clientHeight - el.offsetHeight));
    el.style.left = nl+'px'; el.style.top = nt+'px';
    inst.rx = nl / overlay.clientWidth; inst.ry = nt / overlay.clientHeight;
  }
  function onTouchDrag(e) { if(dragging) { onDrag(e.touches[0]); e.preventDefault(); } }
  function endDrag() { dragging=false; document.removeEventListener('mousemove',onDrag); document.removeEventListener('mouseup',endDrag); document.removeEventListener('touchmove',onTouchDrag); document.removeEventListener('touchend',endDrag); }

  el.addEventListener('mousedown', e => { if(e.target.classList.contains('resize-handle')||e.target.classList.contains('rotate-handle')||e.target.classList.contains('delete-btn')) return; selectInstance(inst.id); startDrag(e); });
  el.addEventListener('touchstart', e => { if(e.target.classList.contains('resize-handle')||e.target.classList.contains('rotate-handle')||e.target.classList.contains('delete-btn')) return; selectInstance(inst.id); startDrag(e.touches[0]); }, {passive:true});

  // Rotation logic
  const rotateHandle = el.querySelector('.rotate-handle');
  let rotating = false;
  let startAngle = 0;
  let startRotation = 0;

  function startRotate(e) {
    rotating = true;
    startRotation = inst.rotation || 0;

    const overlayRect = overlay.getBoundingClientRect();
    const centerX = overlayRect.left + (inst.rx + inst.rw / 2) * overlay.clientWidth;
    const centerY = overlayRect.top + (inst.ry + inst.rh / 2) * overlay.clientHeight;

    const clientX = e.clientX || e.touches[0].clientX;
    const clientY = e.clientY || e.touches[0].clientY;

    startAngle = Math.atan2(clientY - centerY, clientX - centerX);

    document.addEventListener('mousemove', onRotate);
    document.addEventListener('mouseup', endRotate);
    document.addEventListener('touchmove', onTouchRotate, {passive:false});
    document.addEventListener('touchend', endRotate);
  }

  function onRotate(e) {
    if (!rotating) return;

    const overlayRect = overlay.getBoundingClientRect();
    const centerX = overlayRect.left + (inst.rx + inst.rw / 2) * overlay.clientWidth;
    const centerY = overlayRect.top + (inst.ry + inst.rh / 2) * overlay.clientHeight;

    const clientX = e.clientX || (e.touches && e.touches[0] ? e.touches[0].clientX : 0);
    const clientY = e.clientY || (e.touches && e.touches[0] ? e.touches[0].clientY : 0);

    const currentAngle = Math.atan2(clientY - centerY, clientX - centerX);
    const deltaAngle = currentAngle - startAngle;

    let newRotation = startRotation + deltaAngle * (180 / Math.PI);

    // Snapping logic
    const snapThreshold = 5;
    const snapPoints = [0, 90, 180, 270, 360, -90, -180, -270];
    for (const snap of snapPoints) {
      if (Math.abs(newRotation - snap) < snapThreshold) {
        newRotation = snap;
        break;
      }
    }

    newRotation = (newRotation % 360 + 360) % 360;

    inst.rotation = newRotation;
    el.style.transform = `rotate(${newRotation}deg)`;
  }

  function onTouchRotate(e) { if(rotating) { onRotate(e.touches[0]); e.preventDefault(); } }
  function endRotate() { rotating=false; document.removeEventListener('mousemove', onRotate); document.removeEventListener('mouseup', endRotate); document.removeEventListener('touchmove', onTouchRotate); document.removeEventListener('touchend', endRotate); }

  rotateHandle.addEventListener('mousedown', e => { e.stopPropagation(); startRotate(e); });
  rotateHandle.addEventListener('touchstart', e => { e.stopPropagation(); startRotate(e.touches[0]); }, {passive:true});

  // Resizing logic
  el.querySelectorAll('.resize-handle').forEach(handle => {
    let resizing=false, rtype='', rsx=0, rsy=0, rsw=0, rsh=0, rsl=0, rst=0;
    function startResize(e) {
      resizing=true; rsx=e.clientX; rsy=e.clientY; rsw=el.offsetWidth; rsh=el.offsetHeight; rsl=parseFloat(el.style.left)||0; rst=parseFloat(el.style.top)||0;
      if(handle.classList.contains('bottom-right')) rtype='br'; else if(handle.classList.contains('bottom-left')) rtype='bl';
      else if(handle.classList.contains('top-right')) rtype='tr'; else rtype='tl';
      document.addEventListener('mousemove', onResize); document.addEventListener('mouseup', endResize);
      document.addEventListener('touchmove', onTouchResize, {passive:false}); document.addEventListener('touchend', endResize);
    }
    function onResize(e) {
      if(!resizing) return;
      const dx=e.clientX-rsx, asp=inst.aspectRatio;
      let nw=rsw, nh=rsh, nl=rsl, nt=rst;
      if(rtype==='br') { nw=rsw+dx; nh=nw/asp; }
      else if(rtype==='bl') { nw=rsw-dx; nh=nw/asp; nl=rsl+(rsw-nw); }
      else if(rtype==='tr') { nw=rsw+dx; nh=nw/asp; nt=rst-(nh-rsh); }
      else { nw=rsw-dx; nh=nw/asp; nl=rsl+(rsw-nw); nt=rst-(nh-rsh); }
      
      if(nw<25) return;
      
      // Smoothly keep within overlay bounds
      if (nl < 0) {
        const diff = -nl;
        nl = 0;
        nw -= diff;
        nh = nw / asp;
      }
      if (nt < 0) {
        const diff = -nt;
        nt = 0;
        nh -= diff;
        nw = nh * asp;
      }
      if (nl + nw > overlay.clientWidth) {
        nw = overlay.clientWidth - nl;
        nh = nw / asp;
      }
      if (nt + nh > overlay.clientHeight) {
        nh = overlay.clientHeight - nt;
        nw = nh * asp;
      }
      
      el.style.width=nw+'px'; el.style.height=nh+'px'; el.style.left=nl+'px'; el.style.top=nt+'px';
      inst.rx=nl/overlay.clientWidth; inst.ry=nt/overlay.clientHeight; inst.rw=nw/overlay.clientWidth; inst.rh=nh/overlay.clientHeight;
    }
    function onTouchResize(e) { if(resizing){onResize(e.touches[0]); e.preventDefault();} }
    function endResize() { resizing=false; document.removeEventListener('mousemove',onResize); document.removeEventListener('mouseup',endResize); document.removeEventListener('touchmove',onTouchResize); document.removeEventListener('touchend',endResize); }
    handle.addEventListener('mousedown', e => { e.stopPropagation(); startResize(e); });
    handle.addEventListener('touchstart', e => { e.stopPropagation(); startResize(e.touches[0]); }, {passive:true});
  });
}

// ==================== Download / Save-Back / Share Signed PDF ====================
async function buildSignedPdfBytes() {
  saveAllDrawingCanvases();
  const pdfDoc = await PDFLib.PDFDocument.load(pdfBytes);
  const newPdfDoc = await PDFLib.PDFDocument.create();

  for (let idx = 0; idx < pagesStructure.length; idx++) {
    const p = pagesStructure[idx];
    const [copiedPage] = await newPdfDoc.copyPages(pdfDoc, [p.originalIndex]);
    const page = newPdfDoc.addPage(copiedPage);
    const origRotation = copiedPage.getRotation().angle;
    page.setRotation(PDFLib.degrees((origRotation + p.rotation) % 360));

    const cropBox = page.getCropBox() || page.getMediaBox();
    const pW = cropBox.width;
    const pH = cropBox.height;
    const cropX = cropBox.x || 0;
    const cropY = cropBox.y || 0;

    if (p.drawingDataUrl) {
      const imgBytes = await fetch(p.drawingDataUrl).then(r => r.arrayBuffer());
      const pngImage = await newPdfDoc.embedPng(imgBytes);
      page.drawImage(pngImage, { x: cropX, y: cropY, width: pW, height: pH });
    }

    const pageInstances = placedInstances.filter(inst => inst.pageId === p.id);
    for (const inst of pageInstances) {
      let imgDataUrl = inst.imgData;
      if (imgDataUrl.startsWith("data:image/webp")) {
        imgDataUrl = await convertWebpToPng(imgDataUrl);
      }
      const imgBytes = await fetch(imgDataUrl).then(r => r.arrayBuffer());
      const pngImage = await newPdfDoc.embedPng(imgBytes);

      const totalRot = (origRotation + p.rotation) % 360;
      let viewW = pW, viewH = pH;
      if (totalRot === 90 || totalRot === 270) { viewW = pH; viewH = pW; }

      const x_view = inst.rx * viewW;
      const y_view = inst.ry * viewH;
      const w_view = inst.rw * viewW;
      const h_view = inst.rh * viewH;

      let w_pdf = w_view, h_pdf = h_view, cx_pdf = 0, cy_pdf = 0, rot_pdf = -inst.rotation;
      if (totalRot === 0) {
        cx_pdf = x_view + w_view / 2 + cropX;
        cy_pdf = (pH - y_view - h_view / 2) + cropY;
        rot_pdf = -inst.rotation;
      } else if (totalRot === 90) {
        cx_pdf = (pW - y_view - h_view / 2) + cropX;
        cy_pdf = (pH - x_view - w_view / 2) + cropY;
        w_pdf = h_view; h_pdf = w_view;
        rot_pdf = -(inst.rotation + 90);
      } else if (totalRot === 180) {
        cx_pdf = (pW - x_view - w_view / 2) + cropX;
        cy_pdf = (y_view + h_view / 2) + cropY;
        rot_pdf = -(inst.rotation + 180);
      } else if (totalRot === 270) {
        cx_pdf = (y_view + h_view / 2) + cropX;
        cy_pdf = (x_view + w_view / 2) + cropY;
        w_pdf = h_view; h_pdf = w_view;
        rot_pdf = -(inst.rotation + 270);
      }

      const rad = rot_pdf * Math.PI / 180;
      const x_draw = cx_pdf - (w_pdf / 2) * Math.cos(rad) + (h_pdf / 2) * Math.sin(rad);
      const y_draw = cy_pdf - (w_pdf / 2) * Math.sin(rad) - (h_pdf / 2) * Math.cos(rad);
      page.drawImage(pngImage, {
        x: x_draw,
        y: y_draw,
        width: w_pdf,
        height: h_pdf,
        rotate: PDFLib.degrees(rot_pdf)
      });
    }
  }

  const modBytes = await newPdfDoc.save();
  let outName = pdfFileName;
  if (outName.toLowerCase().endsWith('.pdf')) outName = outName.slice(0, -4) + "_signed.pdf";
  else outName += "_signed.pdf";
  return { modBytes, outName };
}

document.getElementById('download-pdf').onclick = async () => {
  if (!pdfBytes) return;
  const btn = document.getElementById('download-pdf');
  const origText = btn.innerHTML; btn.disabled = true; btn.innerHTML = translations[currentLanguage].creatingFile;

  try {
    const { modBytes, outName } = await buildSignedPdfBytes();

    if (window.FlutterJustSign) {
      let binary = '';
      const len = modBytes.byteLength;
      for (let i = 0; i < len; i++) {
        binary += String.fromCharCode(modBytes[i]);
      }
      const base64 = window.btoa(binary);
      window.FlutterJustSign.postMessage(JSON.stringify({
        action: 'share',
        fileName: outName,
        data: base64
      }));
    } else {
      const blob = new Blob([modBytes], { type: "application/pdf" });
      const a = document.createElement("a"); a.href = URL.createObjectURL(blob);
      a.download = outName; a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 500);
    }
  } catch (err) {
    console.error("Error signing/saving PDF:", err);
    alert(translations[currentLanguage].signingError);
  } finally {
    btn.disabled = false; btn.innerHTML = origText;
  }
};

const saveAsPdfBtn = document.getElementById('save-as-pdf');
if (saveAsPdfBtn) {
  saveAsPdfBtn.onclick = async () => {
    if (!pdfBytes) return;
    const origText = saveAsPdfBtn.innerHTML;
    saveAsPdfBtn.disabled = true;
    try {
      const { modBytes, outName } = await buildSignedPdfBytes();
      const blob = new Blob([modBytes], { type: "application/pdf" });

      if (activeFileHandle) {
        try {
          const perm = await activeFileHandle.requestPermission({ mode: 'readwrite' });
          if (perm === 'granted') {
            const writable = await activeFileHandle.createWritable();
            await writable.write(blob);
            await writable.close();
            alert(currentLanguage === 'he' ? 'המסמך נשמר חזרה לקובץ המקורי בהצלחה!' : 'Document saved back to the original file!');
            return;
          }
        } catch (handleErr) {
          console.warn('Direct write-back declined, falling back to Save As:', handleErr);
        }
      }

      if (window.showSaveFilePicker) {
        const handle = await window.showSaveFilePicker({
          suggestedName: outName,
          types: [{ description: 'PDF Document', accept: { 'application/pdf': ['.pdf'] } }]
        });
        const writable = await handle.createWritable();
        await writable.write(blob);
        await writable.close();
        activeFileHandle = handle;
        alert(currentLanguage === 'he' ? 'המסמך נשמר בהצלחה!' : 'Document saved successfully!');
      }
    } catch (err) {
      if (err?.name !== 'AbortError') {
        console.error('Save As error:', err);
        alert(translations[currentLanguage].signingError);
      }
    } finally {
      saveAsPdfBtn.disabled = false;
      saveAsPdfBtn.innerHTML = origText;
    }
  };
}

const sharePdfBtn = document.getElementById('share-pdf');
if (sharePdfBtn) {
  sharePdfBtn.onclick = async () => {
    if (!pdfBytes || typeof navigator.share !== 'function') return;
    sharePdfBtn.disabled = true;
    try {
      const { modBytes, outName } = await buildSignedPdfBytes();
      const file = new File([modBytes], outName, { type: 'application/pdf' });
      if (navigator.canShare && navigator.canShare({ files: [file] })) {
        await navigator.share({ files: [file], title: outName });
      } else {
        alert(currentLanguage === 'he' ? 'שיתוף קובץ אינו נתמך בדפדפן זה — השתמש בכפתור ההורדה.' : 'File sharing is not supported in this browser — use Download.');
      }
    } catch (err) {
      if (err?.name !== 'AbortError') {
        console.error('Share error:', err);
      }
    } finally {
      sharePdfBtn.disabled = false;
    }
  };
}

// Prevent native browser pinch-to-zoom and gesture-zoom on mobile devices
document.addEventListener('touchstart', (e) => {
  if (e.touches.length > 1) {
    e.preventDefault();
  }
}, { passive: false });

document.addEventListener('gesturestart', (e) => {
  e.preventDefault();
});

// ============================================================
// Advanced Tools: Pencil Pro, Eraser Pro & Axis Lock
// ============================================================
function initFloatingToolbar() {
  const toolbar = document.getElementById('floating-toolbar');
  const popover = document.getElementById('tool-options-popover');
  const btnSelect = document.getElementById('tool-select');
  const btnPencil = document.getElementById('tool-pencil');
  const btnEraser = document.getElementById('tool-eraser');
  
  const pencilSettings = document.getElementById('popover-pencil-settings');
  const eraserShapeSettings = document.getElementById('popover-eraser-shape');
  
  if (!btnSelect || !btnPencil || !btnEraser) return;

  btnSelect.onclick = () => setTool('select');
  btnPencil.onclick = () => setTool('pencil');
  btnEraser.onclick = () => setTool('eraser');
  
  function setTool(tool) {
    currentTool = tool;
    [btnSelect, btnPencil, btnEraser].forEach(b => b.classList.remove('active'));
    
    if (tool === 'select') {
      btnSelect.classList.add('active');
      popover.style.display = 'none';
      setDrawingCanvasesPointerEvents('none');
      setSignatureInstancesPointerEvents('auto');
    } else {
      popover.style.display = 'flex';
      setDrawingCanvasesPointerEvents('auto');
      setSignatureInstancesPointerEvents('none');
      
      if (tool === 'pencil') {
        btnPencil.classList.add('active');
        pencilSettings.style.display = 'flex';
        eraserShapeSettings.style.display = 'none';
      } else {
        btnEraser.classList.add('active');
        pencilSettings.style.display = 'none';
        eraserShapeSettings.style.display = 'flex';
      }
    }
  }
  
  // Brush colors inside popover
  document.querySelectorAll('.brush-color-picker .brush-color-dot').forEach(dot => {
    if (dot.classList.contains('custom-picker-btn')) return;
    dot.onclick = () => {
      document.querySelectorAll('.brush-color-picker .brush-color-dot').forEach(d => d.classList.remove('active'));
      dot.classList.add('active');
      brushColor = dot.dataset.color;
    };
  });
  
  const customColorBtn = document.getElementById('brush-color-custom-btn');
  const customColorInput = document.getElementById('brush-color-custom');
  if (customColorBtn && customColorInput) {
    customColorBtn.onclick = () => customColorInput.click();
    customColorInput.oninput = (e) => {
      brushColor = e.target.value;
      document.querySelectorAll('.brush-color-picker .brush-color-dot').forEach(d => d.classList.remove('active'));
      customColorBtn.classList.add('active');
      customColorBtn.style.color = brushColor;
    };
  }
  
  // Brush size
  const sizeInput = document.getElementById('brush-size');
  const sizeVal = document.getElementById('brush-size-val');
  if (sizeInput && sizeVal) {
    sizeInput.oninput = (e) => {
      brushSize = parseInt(e.target.value);
      sizeVal.textContent = brushSize;
    };
  }
  
  // Eraser shape
  const shapeSquare = document.getElementById('shape-square');
  const shapeCircle = document.getElementById('shape-circle');
  if (shapeSquare && shapeCircle) {
    shapeSquare.onclick = () => {
      shapeSquare.classList.add('active');
      shapeCircle.classList.remove('active');
      eraserShape = 'square';
    };
    shapeCircle.onclick = () => {
      shapeCircle.classList.add('active');
      shapeSquare.classList.remove('active');
      eraserShape = 'circle';
    };
  }
  
  // Eyedropper API
  const eyedropperBtn = document.getElementById('eyedropper-btn');
  if (eyedropperBtn) {
    if (window.EyeDropper) {
      eyedropperBtn.style.display = 'flex';
      eyedropperBtn.onclick = async () => {
        const eyeDropper = new EyeDropper();
        try {
          const result = await eyeDropper.open();
          brushColor = result.sRGBHex;
          document.querySelectorAll('.brush-color-picker .brush-color-dot').forEach(d => d.classList.remove('active'));
          if (customColorBtn) {
            customColorBtn.classList.add('active');
            customColorBtn.style.color = brushColor;
          }
        } catch (err) {
          console.log("EyeDropper error or cancel:", err);
        }
      };
    } else {
      eyedropperBtn.style.display = 'none';
    }
  }
}

function setDrawingCanvasesPointerEvents(pe) {
  document.querySelectorAll('.drawing-canvas').forEach(c => {
    c.style.pointerEvents = pe;
  });
}

function setSignatureInstancesPointerEvents(pe) {
  document.querySelectorAll('.sig-instance').forEach(inst => {
    inst.style.pointerEvents = pe;
  });
}

function setupDrawingEvents(canvas, pageId) {
  const ctx = canvas.getContext('2d');
  
  function getCoords(e) {
    const rect = canvas.getBoundingClientRect();
    const scaleX = canvas.width / rect.width;
    const scaleY = canvas.height / rect.height;
    
    const clientX = e.clientX || e.touches[0].clientX;
    const clientY = e.clientY || e.touches[0].clientY;
    
    const p = pagesStructure.find(page => page.id === pageId);
    const rotation = p ? (p.rotation % 360 + 360) % 360 : 0;
    
    let x_rel = clientX - rect.left;
    let y_rel = clientY - rect.top;
    
    let normX = x_rel / rect.width;
    let normY = y_rel / rect.height;
    
    if (rotation === 90) {
      let temp = normX;
      normX = normY;
      normY = 1 - temp;
    } else if (rotation === 180) {
      normX = 1 - normX;
      normY = 1 - normY;
    } else if (rotation === 270) {
      let temp = normX;
      normX = 1 - normY;
      normY = temp;
    }
    
    return {
      x: normX * canvas.width,
      y: normY * canvas.height,
      screenX: clientX,
      screenY: clientY
    };
  }
  
  function startDraw(e) {
    if (currentTool === 'select') return;
    drawingIsDrawing = true;
    
    const coords = getCoords(e);
    drawingLastX = coords.x;
    drawingLastY = coords.y;
    
    isAxisLocked = false;
    lockStartPoint = {
      screenX: coords.screenX,
      screenY: coords.screenY,
      x: coords.x,
      y: coords.y
    };
    
    axisLockTimeout = setTimeout(() => {
      isAxisLocked = true;
      lockedY = lockStartPoint.y;
      showAxisLockIndicator(canvas, lockStartPoint.screenY, lockStartPoint.screenX);
    }, 500);
  }
  
  function doDraw(e) {
    if (!drawingIsDrawing) return;
    
    const coords = getCoords(e);
    
    if (lockStartPoint && !isAxisLocked) {
      const dist = Math.hypot(coords.screenX - lockStartPoint.screenX, coords.screenY - lockStartPoint.screenY);
      if (dist > 8) {
        clearTimeout(axisLockTimeout);
        axisLockTimeout = null;
      }
    }
    
    let x = coords.x;
    let y = coords.y;
    
    if (isAxisLocked) {
      y = lockedY;
      updateAxisLockIndicator(coords.screenX);
    }
    
    ctx.beginPath();
    ctx.moveTo(drawingLastX, drawingLastY);
    ctx.lineTo(x, y);
    
    if (currentTool === 'pencil') {
      ctx.strokeStyle = brushColor;
      ctx.lineWidth = brushSize * 1.8;
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.globalCompositeOperation = 'source-over';
      ctx.stroke();
    } else if (currentTool === 'eraser') {
      ctx.strokeStyle = '#FFFFFF';
      ctx.fillStyle = '#FFFFFF';
      ctx.lineWidth = brushSize * 1.8;
      ctx.lineCap = eraserShape === 'circle' ? 'round' : 'square';
      ctx.lineJoin = eraserShape === 'circle' ? 'round' : 'miter';
      ctx.globalCompositeOperation = 'source-over';
      
      if (eraserShape === 'square') {
        const steps = 10;
        const sSize = brushSize * 1.8;
        for (let i = 0; i <= steps; i++) {
          const t = i / steps;
          const curX = drawingLastX + (x - drawingLastX) * t;
          const curY = drawingLastY + (y - drawingLastY) * t;
          ctx.fillRect(curX - sSize/2, curY - sSize/2, sSize, sSize);
        }
      } else {
        ctx.stroke();
      }
    }
    
    drawingLastX = x;
    drawingLastY = y;
  }
  
  function stopDraw() {
    if (!drawingIsDrawing) return;
    drawingIsDrawing = false;
    clearTimeout(axisLockTimeout);
    axisLockTimeout = null;
    hideAxisLockIndicator();
    lockStartPoint = null;
  }
  
  canvas.addEventListener('mousedown', startDraw);
  canvas.addEventListener('mousemove', doDraw);
  canvas.addEventListener('mouseup', stopDraw);
  canvas.addEventListener('mouseout', stopDraw);
  
  canvas.addEventListener('touchstart', e => {
    if (currentTool === 'select') return;
    startDraw(e.touches[0]);
    e.preventDefault();
  }, {passive:false});
  
  canvas.addEventListener('touchmove', e => {
    if (currentTool === 'select') return;
    doDraw(e.touches[0]);
    e.preventDefault();
  }, {passive:false});
  
  canvas.addEventListener('touchend', e => {
    stopDraw();
    e.preventDefault();
  }, {passive:false});
}

function showAxisLockIndicator(canvas, screenY, screenX) {
  const line = document.getElementById('axis-lock-line');
  const badge = document.getElementById('axis-lock-badge');
  if (line && badge) {
    line.style.top = screenY + 'px';
    line.style.display = 'block';
    
    badge.style.top = (screenY - 13) + 'px';
    badge.style.left = (screenX - 13) + 'px';
    badge.style.display = 'flex';
  }
}

function updateAxisLockIndicator(screenX) {
  const badge = document.getElementById('axis-lock-badge');
  if (badge) {
    badge.style.left = (screenX - 13) + 'px';
  }
}

function hideAxisLockIndicator() {
  const line = document.getElementById('axis-lock-line');
  const badge = document.getElementById('axis-lock-badge');
  if (line && badge) {
    line.style.display = 'none';
    badge.style.display = 'none';
  }
}

function saveAllDrawingCanvases() {
  pagesStructure.forEach(p => {
    const canvas = document.getElementById(`drawing-canvas-${p.id}`);
    if (canvas) {
      if (checkCanvasHasDrawing(canvas)) {
        p.drawingDataUrl = canvas.toDataURL();
      } else {
        p.drawingDataUrl = null;
      }
    }
  });
}

function checkCanvasHasDrawing(canvas) {
  const ctx = canvas.getContext('2d');
  const buffer = ctx.getImageData(0, 0, canvas.width, canvas.height);
  return Array.prototype.some.call(buffer.data, (v, i) => i % 4 === 3 && v > 0);
}

// ============================================================
// Page Manager: Thumbnails, Reordering, Rotation & Deletion
// ============================================================
function renderPageManagerThumbnails() {
  saveAllDrawingCanvases();
  const listContainer = document.getElementById('pm-thumbnails-list');
  if (!listContainer) return;
  listContainer.innerHTML = '';
  
  pagesStructure.forEach((p, idx) => {
    const card = document.createElement('div');
    card.className = 'pm-thumbnail-card';
    card.dataset.pageId = p.id;
    card.dataset.index = idx;
    card.draggable = true;
    
    card.addEventListener('dragstart', handleDragStart);
    card.addEventListener('dragover', handleDragOver);
    card.addEventListener('drop', handleDrop);
    card.addEventListener('dragend', handleDragEnd);
    
    const wrapper = document.createElement('div');
    wrapper.className = 'pm-thumbnail-wrapper';
    
    const img = document.createElement('img');
    const viewImg = document.getElementById(`page-image-${p.id}`);
    if (viewImg) {
      img.src = viewImg.src;
    }
    img.style.transform = `rotate(${p.rotation}deg)`;
    wrapper.appendChild(img);
    card.appendChild(wrapper);
    
    const label = document.createElement('span');
    label.className = 'pm-label';
    label.textContent = currentLanguage === 'he' ? `עמוד ${idx + 1}` : `Page ${idx + 1}`;
    card.appendChild(label);
    
    const controls = document.createElement('div');
    controls.className = 'pm-controls';
    
    // Move Up
    const btnUp = document.createElement('button');
    btnUp.className = 'pm-btn';
    btnUp.innerHTML = '▲';
    btnUp.title = currentLanguage === 'he' ? 'העבר למעלה' : 'Move Up';
    btnUp.onclick = (e) => { e.stopPropagation(); movePage(idx, idx - 1); };
    if (idx === 0) btnUp.disabled = true;
    
    // Move Down
    const btnDown = document.createElement('button');
    btnDown.className = 'pm-btn';
    btnDown.innerHTML = '▼';
    btnDown.title = currentLanguage === 'he' ? 'העבר למטה' : 'Move Down';
    btnDown.onclick = (e) => { e.stopPropagation(); movePage(idx, idx + 1); };
    if (idx === pagesStructure.length - 1) btnDown.disabled = true;
    
    // Rotate Left
    const btnRotL = document.createElement('button');
    btnRotL.className = 'pm-btn';
    btnRotL.innerHTML = '↺';
    btnRotL.title = currentLanguage === 'he' ? 'סובב שמאלה' : 'Rotate Left';
    btnRotL.onclick = (e) => { e.stopPropagation(); rotatePage(p.id, -90); };
    
    // Rotate Right
    const btnRotR = document.createElement('button');
    btnRotR.className = 'pm-btn';
    btnRotR.innerHTML = '↻';
    btnRotR.title = currentLanguage === 'he' ? 'סובב ימינה' : 'Rotate Right';
    btnRotR.onclick = (e) => { e.stopPropagation(); rotatePage(p.id, 90); };
    
    // Delete
    const btnDel = document.createElement('button');
    btnDel.className = 'pm-btn delete';
    btnDel.innerHTML = '🗑️';
    btnDel.title = currentLanguage === 'he' ? 'מחק עמוד' : 'Delete Page';
    btnDel.onclick = (e) => { e.stopPropagation(); deletePage(p.id); };
    
    controls.appendChild(btnUp);
    controls.appendChild(btnDown);
    controls.appendChild(btnRotL);
    controls.appendChild(btnRotR);
    controls.appendChild(btnDel);
    
    card.appendChild(controls);
    listContainer.appendChild(card);
  });
}

// Drag & Drop event handlers
let dragSrcEl = null;

function handleDragStart(e) {
  this.classList.add('dragging');
  dragSrcEl = this;
  e.dataTransfer.effectAllowed = 'move';
  e.dataTransfer.setData('text/plain', this.dataset.index);
}

function handleDragOver(e) {
  if (e.preventDefault) {
    e.preventDefault();
  }
  e.dataTransfer.dropEffect = 'move';
  return false;
}

function handleDrop(e) {
  e.stopPropagation();
  e.preventDefault();
  if (dragSrcEl !== this) {
    const srcIdx = parseInt(dragSrcEl.dataset.index);
    const targetIdx = parseInt(this.dataset.index);
    movePage(srcIdx, targetIdx);
  }
  return false;
}

function handleDragEnd(e) {
  this.classList.remove('dragging');
  document.querySelectorAll('.pm-thumbnail-card').forEach(c => c.classList.remove('dragging'));
}

function movePage(fromIdx, toIdx) {
  if (toIdx < 0 || toIdx >= pagesStructure.length) return;
  saveAllDrawingCanvases();
  
  const [removed] = pagesStructure.splice(fromIdx, 1);
  pagesStructure.splice(toIdx, 0, removed);
  
  renderAllPages();
}

function rotatePage(pageId, degrees) {
  saveAllDrawingCanvases();
  const p = pagesStructure.find(page => page.id === pageId);
  if (p) {
    p.rotation = (p.rotation + degrees) % 360;
    renderAllPages();
  }
}

function deletePage(pageId) {
  if (pagesStructure.length <= 1) {
    alert(currentLanguage === 'he' ? "לא ניתן למחוק את העמוד האחרון במסמך!" : "Cannot delete the last page of the document!");
    return;
  }
  
  const confirmMsg = currentLanguage === 'he' ? "האם למחוק עמוד זה לצמיתות?" : "Are you sure you want to delete this page permanently?";
  if (confirm(confirmMsg)) {
    saveAllDrawingCanvases();
    pagesStructure = pagesStructure.filter(p => p.id !== pageId);
    placedInstances = placedInstances.filter(inst => inst.pageId !== pageId);
    
    renderAllPages();
  }
}

