/**
 * Local Office Engine (100% On-Device / Offline)
 * Converts Word (.docx) and Excel (.xlsx) documents to high-quality PDF
 * with full Hebrew (RTL) and Google Docs + Microsoft Office font support.
 */

const LocalOfficeEngine = {
  supportedExtensions: ['docx', 'doc', 'xlsx', 'xls', 'rtf', 'odt', 'ods'],

  isOfficeFile(fileName) {
    if (!fileName) return false;
    const clean = fileName.toLowerCase().split('?')[0].split('#')[0];
    const dotIdx = clean.lastIndexOf('.');
    if (dotIdx === -1) return false;
    const ext = clean.substring(dotIdx + 1);
    return this.supportedExtensions.includes(ext);
  },

  /**
   * Main entry point to convert a Word or Excel file to PDF bytes
   * @param {File|Blob|ArrayBuffer|Uint8Array} fileOrData 
   * @param {string} fileName 
   * @param {Function} [onProgress] 
   * @returns {Promise<Uint8Array>}
   */
  async convertToPdf(fileOrData, fileName, onProgress) {
    const ext = (fileName || '').toLowerCase().split('.').pop() || '';
    
    let arrayBuffer;
    if (fileOrData instanceof ArrayBuffer) {
      arrayBuffer = fileOrData;
    } else if (fileOrData instanceof Uint8Array || (typeof ArrayBuffer !== 'undefined' && ArrayBuffer.isView && ArrayBuffer.isView(fileOrData))) {
      arrayBuffer = fileOrData.buffer.slice(fileOrData.byteOffset, fileOrData.byteOffset + fileOrData.byteLength);
    } else if (fileOrData instanceof Blob || (typeof File !== 'undefined' && fileOrData instanceof File)) {
      arrayBuffer = await fileOrData.arrayBuffer();
    } else {
      throw new Error('פורמט קובץ לא נתמך');
    }

    if (ext === 'docx') {
      return await this.convertDocxToPdf(arrayBuffer, fileName, onProgress);
    } else if (ext === 'xlsx') {
      return await this.convertXlsxToPdf(arrayBuffer, fileName, onProgress);
    } else if (ext === 'doc' || ext === 'xls') {
      // Legacy binary format warning/notice
      throw new Error(`קובצי ${ext.toUpperCase()} ישנים אינם נתמכים בהמרה מקומית. מומלץ לשמור את הקובץ מחדש כ-${ext === 'doc' ? 'DOCX' : 'XLSX'} בוורד/אקסל.`);
    } else {
      throw new Error(`פורמט .${ext} אינו נתמך להמרה מקומית.`);
    }
  },

  /**
   * Converts DOCX OpenXML to PDF using docx-preview + html2canvas + pdf-lib
   */
  async convertDocxToPdf(arrayBuffer, fileName, onProgress) {
    if (typeof docx === 'undefined' || typeof docx.renderAsync !== 'function') {
      throw new Error('ספריית docx-preview אינה טעונה.');
    }
    if (typeof PDFLib === 'undefined') {
      throw new Error('ספריית PDFLib אינה טעונה.');
    }

    if (onProgress) onProgress('מעבד את מבנה מסמך ה-Word...');

    // Create sandbox container
    const targetParent = document.getElementById('conversion-container') || document.body;
    const oldSandbox = document.getElementById('docx-render-sandbox');
    if (oldSandbox && oldSandbox.parentNode) oldSandbox.parentNode.removeChild(oldSandbox);

    const sandbox = document.createElement('div');
    sandbox.id = 'docx-render-sandbox';
    sandbox.style.position = 'relative';
    sandbox.style.width = '100%';
    sandbox.style.maxWidth = '850px';
    sandbox.style.margin = '0 auto';
    sandbox.style.backgroundColor = '#ffffff';
    sandbox.style.direction = 'rtl';
    sandbox.style.fontFamily = "'Assistant', 'Heebo', 'David Libre', 'Arial', sans-serif";

    targetParent.appendChild(sandbox);

    try {
      // Render DOCX into sandbox
      await docx.renderAsync(arrayBuffer, sandbox, null, {
        className: 'docx-preview-root',
        inWrapper: true,
        ignoreWidth: false,
        ignoreHeight: false,
        ignoreFonts: false,
        breakPages: true,
        useBase64URL: true,
        renderHeaders: true,
        renderFooters: true,
        renderFootnotes: true,
        renderEndnotes: true,
        renderDrawings: true,
        renderShapes: true,
      });

      // Apply Hebrew RTL and image positioning normalization
      this.enhanceHebrewTypography(sandbox);

      // Ensure all embedded images are fully loaded and dimensioned
      await this.waitForImages(sandbox);

      // Wait a moment for layout stabilization
      await new Promise(resolve => setTimeout(resolve, 300));

      // Find all page wrappers rendered by docx-preview
      let pageElements = sandbox.querySelectorAll('.docx-wrapper > section.docx-page, .docx-wrapper > article, .docx-preview-root section');
      if (!pageElements || pageElements.length === 0) {
        pageElements = sandbox.querySelectorAll('.docx-wrapper, .docx-preview-root');
      }

      if (pageElements.length === 0) {
        throw new Error('לא נמצאו עמודים במסמך ה-Word.');
      }

      if (onProgress) onProgress(`מרנדר ${pageElements.length} עמודים ל-PDF באיכות גבוהה...`);

      const pdfDoc = await PDFLib.PDFDocument.create();

      for (let i = 0; i < pageElements.length; i++) {
        const pageEl = pageElements[i];
        if (onProgress) onProgress(`מעבד עמוד ${i + 1} מתוך ${pageElements.length}...`);

        // Ensure page background is solid white
        pageEl.style.backgroundColor = '#ffffff';

        // Render page DOM element to high-DPI canvas (scale: 2.2 for crisp text)
        const canvas = await html2canvas(pageEl, {
          scale: 2.2,
          useCORS: true,
          logging: false,
          allowTaint: true,
          backgroundColor: '#ffffff',
          windowWidth: pageEl.scrollWidth || 800,
        });

        const imgDataUrl = canvas.toDataURL('image/png');
        const embeddedImg = await pdfDoc.embedPng(imgDataUrl);

        // Standard A4 dimensions in points (595.28 x 841.89 pt) or match element aspect ratio
        const ptWidth = 595.28;
        const ptHeight = 841.89;
        const pdfPage = pdfDoc.addPage([ptWidth, ptHeight]);

        pdfPage.drawImage(embeddedImg, {
          x: 0,
          y: 0,
          width: ptWidth,
          height: ptHeight,
        });
      }

      const pdfBytes = await pdfDoc.save();
      return pdfBytes;
    } finally {
      if (sandbox && sandbox.parentNode) {
        sandbox.parentNode.removeChild(sandbox);
      }
    }
  },

  /**
   * Converts XLSX Excel spreadsheet to paginated PDF with RTL support
   */
  async convertXlsxToPdf(arrayBuffer, fileName, onProgress) {
    if (typeof XLSX === 'undefined') {
      throw new Error('ספריית XLSX אינה טעונה.');
    }
    if (typeof PDFLib === 'undefined') {
      throw new Error('ספריית PDFLib אינה טעונה.');
    }

    if (onProgress) onProgress('מעבד את גיליונות האקסל...');

    const workbook = XLSX.read(arrayBuffer, { type: 'array', cellDates: true, cellStyles: true });
    if (!workbook.SheetNames || workbook.SheetNames.length === 0) {
      throw new Error('קובץ האקסל ריק.');
    }

    const targetParent = document.getElementById('conversion-container') || document.body;
    const oldSandbox = document.getElementById('xlsx-render-sandbox');
    if (oldSandbox && oldSandbox.parentNode) oldSandbox.parentNode.removeChild(oldSandbox);

    const sandbox = document.createElement('div');
    sandbox.id = 'xlsx-render-sandbox';
    sandbox.style.position = 'relative';
    sandbox.style.width = '100%';
    sandbox.style.maxWidth = '1123px';
    sandbox.style.margin = '0 auto';
    sandbox.style.backgroundColor = '#ffffff';
    sandbox.style.direction = 'rtl';
    sandbox.style.fontFamily = "'Assistant', 'Heebo', 'Segoe UI', Arial, sans-serif";

    targetParent.appendChild(sandbox);

    try {
      const pdfDoc = await PDFLib.PDFDocument.create();
      let totalPagesAdded = 0;

      for (let sIdx = 0; sIdx < workbook.SheetNames.length; sIdx++) {
        const sheetName = workbook.SheetNames[sIdx];
        const sheet = workbook.Sheets[sheetName];
        if (!sheet) continue;

        const data = XLSX.utils.sheet_to_json(sheet, { header: 1, defval: '' });
        if (!data || data.length === 0) continue;

        if (onProgress) onProgress(`מכין גיליון: ${sheetName}...`);

        // Pagination: ~28 rows per page in landscape
        const rowsPerPage = 28;
        const totalRows = data.length;
        const totalSheetPages = Math.ceil(totalRows / rowsPerPage) || 1;

        const headerRow = data[0] || [];

        for (let p = 0; p < totalSheetPages; p++) {
          const startRow = p * rowsPerPage;
          const endRow = Math.min(startRow + rowsPerPage, totalRows);
          const pageRows = (p === 0) ? data.slice(startRow, endRow) : [headerRow, ...data.slice(startRow, endRow)];

          sandbox.innerHTML = '';
          const pageContainer = document.createElement('div');
          pageContainer.style.width = '1123px';
          pageContainer.style.minHeight = '794px';
          pageContainer.style.padding = '35px 40px';
          pageContainer.style.boxSizing = 'border-box';
          pageContainer.style.backgroundColor = '#ffffff';
          pageContainer.style.direction = 'rtl';

          // Sheet Title Header
          const titleEl = document.createElement('div');
          titleEl.style.display = 'flex';
          titleEl.style.justifyContent = 'space-between';
          titleEl.style.alignItems = 'center';
          titleEl.style.marginBottom = '15px';
          titleEl.style.borderBottom = '2px solid #3b82f6';
          titleEl.style.paddingBottom = '8px';
          titleEl.innerHTML = `
            <div style="font-size: 18px; font-weight: bold; color: #1e3a8a; font-family: 'Assistant', sans-serif;">📊 ${sheetName}</div>
            <div style="font-size: 12px; color: #64748b; font-family: 'Assistant', sans-serif;">עמוד ${p + 1} מתוך ${totalSheetPages}</div>
          `;
          pageContainer.appendChild(titleEl);

          // Table Element
          const table = document.createElement('table');
          table.style.width = '100%';
          table.style.borderCollapse = 'collapse';
          table.style.fontSize = '12px';
          table.style.direction = 'rtl';
          table.style.textAlign = 'right';
          table.style.fontFamily = "'Assistant', 'Heebo', sans-serif";

          pageRows.forEach((row, rIdx) => {
            const tr = document.createElement('tr');
            const isHeader = (p === 0 && rIdx === 0) || (p > 0 && rIdx === 0);

            if (isHeader) {
              tr.style.backgroundColor = '#f1f5f9';
              tr.style.fontWeight = 'bold';
              tr.style.color = '#0f172a';
            } else {
              tr.style.backgroundColor = (rIdx % 2 === 0) ? '#ffffff' : '#f8fafc';
            }

            row.forEach(cellVal => {
              const cell = document.createElement(isHeader ? 'th' : 'td');
              cell.style.border = '1px solid #cbd5e1';
              cell.style.padding = '6px 10px';
              cell.style.whiteSpace = 'nowrap';
              cell.style.overflow = 'hidden';
              cell.style.textOverflow = 'ellipsis';
              cell.style.maxWidth = '250px';
              cell.textContent = cellVal !== undefined && cellVal !== null ? String(cellVal) : '';
              tr.appendChild(cell);
            });
            table.appendChild(tr);
          });

          pageContainer.appendChild(table);
          sandbox.appendChild(pageContainer);

          await new Promise(r => setTimeout(r, 100));

          const canvas = await html2canvas(pageContainer, {
            scale: 2.0,
            useCORS: true,
            logging: false,
            backgroundColor: '#ffffff',
            windowWidth: 1123,
          });

          const imgDataUrl = canvas.toDataURL('image/png');
          const embeddedImg = await pdfDoc.embedPng(imgDataUrl);

          // A4 Landscape points: 841.89 x 595.28 pt
          const ptWidth = 841.89;
          const ptHeight = 595.28;
          const pdfPage = pdfDoc.addPage([ptWidth, ptHeight]);

          pdfPage.drawImage(embeddedImg, {
            x: 0,
            y: 0,
            width: ptWidth,
            height: ptHeight,
          });

          totalPagesAdded++;
        }
      }

      if (totalPagesAdded === 0) {
        throw new Error('לא נוצרו עמודים מקובץ האקסל.');
      }

      const pdfBytes = await pdfDoc.save();
      return pdfBytes;
    } finally {
      if (sandbox && sandbox.parentNode) {
        sandbox.parentNode.removeChild(sandbox);
      }
    }
  },

  /**
   * Waits for all images inside container to be fully loaded and dimensioned
   */
  async waitForImages(container) {
    const images = Array.from(container.querySelectorAll('img'));
    if (!images || images.length === 0) return;

    await Promise.all(images.map(img => {
      if (img.complete && img.naturalWidth > 0) return Promise.resolve();
      return new Promise(resolve => {
        img.onload = resolve;
        img.onerror = resolve;
        setTimeout(resolve, 1000); // Safety fallback
      });
    }));
  },

  /**
   * Enhances Hebrew typography, RTL rules, and stabilizes image layouts on rendered DOCX elements
   */
  enhanceHebrewTypography(container) {
    const style = document.createElement('style');
    style.textContent = `
      .docx-wrapper {
        background: #ffffff !important;
        padding: 0 !important;
      }
      .docx-wrapper > section.docx-page {
        box-shadow: none !important;
        margin: 0 auto !important;
        background: #ffffff !important;
        position: relative !important;
        /* Keep page LTR coordinate plane for DrawingML absolute positioning */
        direction: ltr !important; 
        font-family: 'Assistant', 'Heebo', 'David Libre', 'Frank Ruhl Libre', 'Rubik', Arial, sans-serif !important;
        overflow: visible !important;
      }
      /* Text containers inherit RTL based on content */
      .docx-wrapper p, .docx-wrapper h1, .docx-wrapper h2, .docx-wrapper h3, .docx-wrapper h4, .docx-wrapper h5, .docx-wrapper h6 {
        font-family: 'Assistant', 'Heebo', 'David Libre', 'Frank Ruhl Libre', 'Rubik', Arial, sans-serif !important;
        line-height: 1.4 !important;
        position: relative !important;
        word-wrap: break-word !important;
      }
      /* Prevent images from overflowing or covering text */
      .docx-wrapper img, .docx-wrapper svg {
        max-width: 100% !important;
        height: auto !important;
        object-fit: contain !important;
        vertical-align: middle !important;
        display: inline-block !important;
      }
      .docx-wrapper figure, .docx-wrapper .docx-drawing {
        max-width: 100% !important;
        position: relative !important;
        display: inline-block !important;
        margin: 6px auto !important;
      }
      .docx-wrapper table {
        border-collapse: collapse !important;
        max-width: 100% !important;
        margin: 8px 0 !important;
      }
      .docx-wrapper td, .docx-wrapper th {
        font-family: 'Assistant', 'Heebo', 'David Libre', 'Frank Ruhl Libre', 'Rubik', Arial, sans-serif !important;
      }
    `;
    container.appendChild(style);

    const hebrewRegex = /[\u0590-\u05FF]/;

    // Process all text elements: apply RTL direction when Hebrew text is present
    const textNodes = container.querySelectorAll('p, h1, h2, h3, h4, h5, h6, li, td, th');
    textNodes.forEach(el => {
      if (hebrewRegex.test(el.textContent)) {
        el.style.direction = 'rtl';
        el.style.textAlign = 'right';
        el.style.unicodeBidi = 'isolate';
      }
    });

    // Process tables
    const tables = container.querySelectorAll('table');
    tables.forEach(tbl => {
      if (hebrewRegex.test(tbl.textContent)) {
        tbl.style.direction = 'rtl';
      }
    });

    // Stabilize floating drawings and images
    const drawings = container.querySelectorAll('figure, .docx-drawing, div.drawing, span.drawing');
    drawings.forEach(dw => {
      if (dw.style.position === 'absolute') {
        // If it was absolute, make it relative with clean flow so it doesn't overlap text lines
        dw.style.position = 'relative';
        dw.style.top = 'auto';
        dw.style.left = 'auto';
        dw.style.right = 'auto';
        dw.style.display = 'block';
        dw.style.margin = '10px auto';
      }
    });
  }
};

if (typeof window !== 'undefined') {
  window.LocalOfficeEngine = LocalOfficeEngine;
}
