/**
 * Office (Word, Excel, PowerPoint) to PDF Converter module
 * Communicates with Gotenberg 8 Hebrew-enabled service or configurable endpoint.
 */
const OfficeConverter = {
  defaultEndpoint: 'http://localhost:3000',

  supportedExtensions: ['doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'rtf', 'odt', 'ods'],

  isOfficeFile(fileName) {
    if (!fileName) return false;
    const clean = fileName.toLowerCase().split('?')[0].split('#')[0];
    const dotIdx = clean.lastIndexOf('.');
    if (dotIdx === -1) return false;
    const ext = clean.substring(dotIdx + 1);
    return this.supportedExtensions.includes(ext);
  },

  /**
   * Converts a Word or Excel file into a PDF ArrayBuffer
   * @param {File|Blob} file - The file object
   * @param {string} fileName - The original file name
   * @param {string} [customEndpoint] - Optional override server URL
   * @returns {Promise<ArrayBuffer>}
   */
  async convertToPdf(file, fileName, customEndpoint) {
    const endpoint = customEndpoint || this.defaultEndpoint;
    const cleanEndpoint = endpoint.replace(/\/+$/, '');
    const url = `${cleanEndpoint}/forms/libreoffice/convert`;

    const formData = new FormData();
    formData.append('files', file, fileName);

    const response = await fetch(url, {
      method: 'POST',
      body: formData,
    });

    if (!response.ok) {
      let errText = '';
      try {
        errText = await response.text();
      } catch (e) {}
      throw new Error(`שגיאת שרת המרה (${response.status}): ${errText || response.statusText}`);
    }

    return await response.arrayBuffer();
  }
};

if (typeof window !== 'undefined') {
  window.OfficeConverter = OfficeConverter;
}
