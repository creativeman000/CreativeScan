# Creative Scan 3.0.0 — Release Notes

**Release Date:** 2026-12-20  
**Version:** `3.0.0+5`

## Highlights
- **New `Tools` Tab:** Navigation upgraded to **Home · Documents · Scan · Tools · Settings** with direct access to PDF tools, ID Card builder, Visual Signature Pad, Duplicate Finder, and Encrypted Cloud Backup.
- **Database Schema v2 Migration:** Non-destructive upgrade adding `isPinned`, `documentType`, `tagsCsv`, `notes`, and SHA-256 `contentHash` while preserving 100% of existing documents & folders.
- **Full Offline Local Search:** Search documents across **title, tags, notes, and extracted OCR text**.
- **Duplicate Document Finder:** Identifies true byte-identical duplicates using SHA-256 content hashes (never filename alone).
- **PDF Toolkit:** Compress PDF (real before/after byte sizes), Create Template PDF (`A4`, `Letter`, `Lined Notes`, `ID Card Sheet`, `Receipt Layout`), ID Card Front & Back A4 PDF composer, and Watermarked PDF generator.
- **Receipt & Business Card Parsers:** Heuristic offline parsers directly inside the OCR screen with uncertainty warnings and **CSV export** for receipts.
- **Visual Signature Pad:** Draw and save signature PNGs privately on device (clearly labeled separate from legally certified digital signatures).
- **Salted SHA-256 PIN Lock:** Securely stored in Android Keystore / iOS Keychain (separate from AES-256-GCM file encryption).
- **Smart Scanner Engine (carried forward from v2.1):** Dual-strategy Otsu + dark-on-light paper detection, EMA corner tracking, Blue/Orange/Green live overlay, 8-state auto-capture FSM with duplicate guard, and true 4-point inverse homography perspective flattening.
