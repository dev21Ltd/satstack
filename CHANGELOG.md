# Changelog

## 1.0.9 (2026-12-08)

Android version code **18**.

- A Coinbase, Binance, or Kraken trade file adds the Bitcoin trades to the book already saved. A SatStack CSV or JSON file still replaces the book.
- JSON export asks for a JSON password when none is saved. That password locks the backup. The app PIN only opens SatStack. Import asks for the same password.
- The book and JSON backups are encrypted with AES-256.
- Clearer stack value on the chart
- Warmer panels on the chart, donations, and import
- Purchase and sale days are easier to see
- Orange donation heart
- Prices stay on the same calendar day worldwide
- Full-screen chart follows the live price

## 1.0.8 (2026-10-19)

Android version code **16**.

- Chart update
- More accurate stack value for every range, from 1 month to Max

## 1.0.7 (2026-10-07)

Android version code **15**. Version code 14 is already on Play.

- Chart shows the highest, lowest, and current stack value for the selected range.
- Bottom of the chart shows one date per month or year, without a repeated year.
- Live Bitcoin price tries CoinGecko once, then Coinbase, then Blockchain.com. The same seven currencies come back from whichever source answers.
- Full-screen chart remains. Pinch-zoom is removed.

## 1.0.6 (2026-09-21)

Android version code **12**.

- Time-range ROI uses all purchases and sales from that start date through today (edits included). No buys in the window → 0%. Window covering full history matches all-time ROI.

## 1.0.5 (2026-09-21)

Android version code **11**.

- Faster PIN unlock (still AES-GCM; older slow wraps upgrade on next unlock).
- Full-screen chart with pinch-zoom; landscape no longer overflows.
- All-time ROI plus per-range ROI (1M–Max). 4Y matches all-time when history is shorter.
- Dollar labels on the right; trade dots kept on 5Y/10Y/Max.

## 1.0.4 (2026-09-15)

Android version code **10**.

- PIN, recovery, and JSON wrapping use PBKDF2 (600,000 iterations) and AES-256-GCM.
- Older PIN hashes and JSON v4 files still open, then upgrade on the next successful unlock.
- Recovery unlock no longer migrates before the Hive key is unwrapped.

## 1.0.3 (2026-09-15)

Android version code **9**.

- Portfolio chart: original purchase/sale marks, extra time ranges (2Y–10Y), dollar labels kept at the line, dates kept off the $ column.
- JSON backups are encrypted with a password saved in **Security Settings** (not the app PIN). Export/import use that password with the file picker only.
- After reinstall, enter the same JSON password in Security, then import the JSON file. CSV/PDF are plaintext reports, not the encrypted restore.
- Security Settings splits **App PIN** and **JSON password**.
- Overflow menu matches the app theme.

## 1.0.2 (2026-09-14)

Android version code **8**.

### Security
- Purchases, sales, and preferences are stored in Hive with AES. The key is kept in the device keystore.
- A PIN (and recovery answer) wraps that key. Encrypted boxes are not opened until unlock.
- PIN values are hashed, with lockout after failed attempts. They are not stored as plain digits.
- Locking the app closes the boxes and drops session data.
- Android backup of app data is disabled. Screenshots of the app are blocked.
- A PIN is not a substitute for encrypting the whole phone. Use a device lock as well.

### Exports
- JSON, CSV, and PDF exports are **plaintext**. Anyone with the file can read your trades.
- The Export and Guide screens, plus PIN setup, state this in the app.
- JSON import/export is a plain file again (no backup password). You can save a JSON backup or pick a JSON file to restore.

### Portfolio
- Chart uses calendar dates, clearer Y-axis values, trade clusters, and an activity strip.
- 3-year range is included.
- Trade-date currency conversion uses historical Bitcoin prices when they are available, with live prices as fallback.

### Other
- Layout fixes for narrow phones (including Pixel 9 Pro).
- CoinGecko price requests use HTTPS certificate checks.
- Web build no longer depends on `dart:io` directly.

## 1.0.1

Previous Play Store / GitHub release (version code 4 and later local builds).
