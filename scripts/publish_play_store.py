#!/usr/bin/env python3
"""
Upload and release an Android App Bundle (.aab) to Google Play Console
via the official Google Play Android Developer API (androidpublisher v3).

Tracks in Google Play API:
  - production : הייצור (Production)
  - beta       : בדיקה פתוחה (Open Testing - anyone can join via web link!)
  - alpha      : בדיקה סגורה (Closed Testing)
  - internal   : בדיקה פנימית (Internal Testing)

Usage example:
  python scripts/publish_play_store.py ^
    --aab FreeSign_PDF_v1.8.0_Release.aab ^
    --key play-service-account.json ^
    --tracks production beta ^
    --status completed
"""

import argparse
import os
import sys
from typing import List

PACKAGE_NAME = "com.freesignpdf.app"
SCOPES = ["https://www.googleapis.com/auth/androidpublisher"]

DEFAULT_NOTES_HE = (
    "• שדרוג ספריית החיובים ל-Google Play Billing 9.\n"
    "• תמיכה ב-Deep Link (freesign://) לחתימה מהירה ומקומית מתוך עוזרות AI כמו Meta Muse."
)
DEFAULT_NOTES_EN = (
    "• Upgraded Google Play Billing Library to version 9.\n"
    "• Added freesign:// Deep Link support for local 1-tap document signing from AI assistants like Meta Muse."
)


def main() -> int:
    parser = argparse.ArgumentParser(description="Publish FreeSign PDF AAB to Google Play Console.")
    parser.add_argument("--aab", required=True, help="Path to the signed .aab file")
    parser.add_argument(
        "--key",
        default="play-service-account.json",
        help="Path to the Google Cloud Service Account JSON key (default: play-service-account.json)",
    )
    parser.add_argument(
        "--package",
        default=PACKAGE_NAME,
        help=f"Android package name (default: {PACKAGE_NAME})",
    )
    parser.add_argument(
        "--tracks",
        nargs="+",
        default=["production", "beta"],
        help="Target tracks (e.g. production beta internal alpha or custom closed track ID like 1). Note: 'beta' = Open Testing.",
    )
    parser.add_argument(
        "--status",
        default="completed",
        choices=["completed", "draft", "inProgress", "halted"],
        help="Release status (default: completed). Use 'draft' to save without submitting.",
    )
    parser.add_argument("--notes-he", default=DEFAULT_NOTES_HE, help="Hebrew release notes (iw-IL)")
    parser.add_argument("--notes-en", default=DEFAULT_NOTES_EN, help="English release notes (en-US)")
    parser.add_argument("--release-name", default=None, help="Optional release name (e.g. '1.8.0')")
    parser.add_argument(
        "--check-only",
        action="store_true",
        help="Verify credentials and Play Console access without uploading anything.",
    )
    args = parser.parse_args()

    try:
        from google.oauth2 import service_account
        from googleapiclient.discovery import build
        from googleapiclient.errors import HttpError
        from googleapiclient.http import MediaFileUpload
    except ImportError:
        print(
            "חסרות ספריות Python נדרשות. התקן באמצעות:\n"
            "  pip install google-api-python-client google-auth",
            file=sys.stderr,
        )
        return 1

    if not os.path.isfile(args.key):
        print(f"שגיאה: קובץ המפתח לא נמצא בנתיב: {args.key}", file=sys.stderr)
        return 1

    if not args.check_only and not os.path.isfile(args.aab):
        print(f"שגיאה: קובץ ה-AAB לא נמצא בנתיב: {args.aab}", file=sys.stderr)
        return 1

    creds = service_account.Credentials.from_service_account_file(args.key, scopes=SCOPES)
    service = build("androidpublisher", "v3", credentials=creds, cache_discovery=False)

    try:
        edit = service.edits().insert(body={}, packageName=args.package).execute()
        edit_id = edit["id"]
        print(f"✓ נוצר חיבור מאומת ל-Google Play Console (Edit ID: {edit_id})")

        if args.check_only:
            tracks_resp = service.edits().tracks().list(
                packageName=args.package, editId=edit_id
            ).execute()
            print("✓ הגישה תקינה! מסלולים קיימים באפליקציה:")
            for t in tracks_resp.get("tracks", []):
                releases = t.get("releases", [])
                summary = ", ".join(
                    f"{r.get('name', '?')} ({r.get('status', '?')}, vc={r.get('versionCodes', [])})"
                    for r in releases
                )
                print(f"  - {t.get('track')}: {summary or 'ללא גרסאות'}")
            service.edits().delete(packageName=args.package, editId=edit_id).execute()
            return 0

        print(f"מעלה את {args.aab} ...")
        media = MediaFileUpload(
            args.aab,
            mimetype="application/octet-stream",
            resumable=True,
            chunksize=8 * 1024 * 1024,
        )
        bundle = (
            service.edits()
            .bundles()
            .upload(packageName=args.package, editId=edit_id, media_body=media)
            .execute()
        )
        version_code = bundle["versionCode"]
        print(f"✓ הקובץ הועלה בהצלחה! versionCode = {version_code}")

        release_notes = [
            {"language": "iw-IL", "text": args.notes_he[:500]},
            {"language": "en-US", "text": args.notes_en[:500]},
        ]

        tracks: List[str] = args.tracks
        for track in tracks:
            release_body = {
                "versionCodes": [str(version_code)],
                "status": args.status,
                "releaseNotes": release_notes,
            }
            if args.release_name:
                release_body["name"] = args.release_name

            service.edits().tracks().update(
                packageName=args.package,
                editId=edit_id,
                track=track,
                body={"track": track, "releases": [release_body]},
            ).execute()
            print(f"✓ עודכן מסלול '{track}' עם versionCode={version_code} (סטטוס: {args.status})")

        commit_resp = service.edits().commit(
            packageName=args.package,
            editId=edit_id,
            changesNotSentForReview=False,
        ).execute()
        print(f"\n🎉 השחרור הושלם ונשלח בהצלחה! (Commit ID: {commit_resp.get('id')})")
        if "beta" in tracks:
            print(f"🔗 קישור הצטרפות אוטומטי לבדיקה פתוחה (לאחר אישור גוגל):")
            print(f"   https://play.google.com/apps/testing/{args.package}")
        return 0

    except HttpError as err:
        print(f"\nשגיאת Google Play API ({err.resp.status}): {err}", file=sys.stderr)
        if err.resp.status in (401, 403):
            print(
                "\nטיפ: ודא ש-Google Play Android Developer API מופעל ב-Google Cloud,\n"
                "ושכתובת המייל של ה-Service Account הוזמנה ב-Google Play Console תחת 'משתמשים והרשאות'\n"
                "עם הרשאות 'הפצת אפליקציות' (Releases) עבור FreeSign PDF.",
                file=sys.stderr,
            )
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
