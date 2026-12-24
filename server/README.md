# Hebrew Office to PDF Converter (Gotenberg 8 + Hebrew Fonts)

שרת המרה מתקדם מבוסס **Gotenberg 8** (Headless LibreOffice) הכולל תמיכה מלאה בכיווניות עברית (RTL), סדר עמודות, סימני פיסוק וספריית פונטים עשירה:
- **פונטי Google Docs:** Heebo, Assistant, Rubik, Frank Ruhl Libre, David Libre, Alef, Varela Round, Secular One ועוד.
- **פונטי Microsoft Office:** Calibri, Arial, Times New Roman, Segoe UI, Tahoma, Verdana, David, FrankRuehl.
- **פונטי דפוס ישראליים (Culmus):** דוד, פרנק-ריהל, מרים, נרקיסים, אהרוני ועוד.

---

## 1. הרצה מקומית באמצעות Docker Compose

```bash
cd server
docker compose up -d --build
```
השרת יעלה ויהיה זמין בכתובת: `http://localhost:3000`

---

## 2. פריסה מהירה ל-Google Cloud Run

ניתן לפרוס את הקונטיינר ל-Cloud Run בפקודה אחת פשוטה:

```bash
gcloud run deploy office-pdf-converter \
    --source . \
    --region europe-west1 \
    --allow-unauthenticated \
    --memory 2Gi \
    --cpu 2
```

---

## 3. מבנה בקשת ה-API (REST API)

* **Endpoint:** `POST /forms/libreoffice/convert`
* **Content-Type:** `multipart/form-data`
* **Form Field:** `files` (קובץ ה-Word או ה-Excel המיועד להמרה)
* **Response:** קובץ `application/pdf` המוכן לחתימה.
