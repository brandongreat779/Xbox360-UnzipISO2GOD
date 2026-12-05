# Xbox360UnzipISO2GOD

A Windows GUI utility for automating the extraction, conversion, and FTP transfer of Xbox 360 games. Queue up compressed archives or `.iso` files, and the app handles unpacking, Games on Demand (GOD) conversion, Install Disc extraction, and uploading directly to your Xbox 360.

## Features

- **Multi-Format Archive & Direct ISO Support:** Queues `.zip`, `.7z`, `.rar`, multi-part archives (`.part1.rar`, `.zip.001`, `.7z.001`), and standalone `.iso` files. Direct `.iso` files skip 7-Zip extraction and remain untouched on disk.
- **Play (GOD) & Install Disc Modes:** Automatically detects Install Discs by filename (or toggle any row manually). Play Discs convert via `iso2god-rs`; Install Discs extract their `Content\0000000000000000` payload via `extract-xiso`.
- **Configurable Lookahead Pipeline (0–5):** Extracts and converts upcoming games in the background while the current game uploads over FTP, eliminating idle time between transfers.
- **Low-Impact Prep & Thread Controls:** Runs background prep tools at `Idle` priority and automatically throttles 7-Zip and `iso2god-rs` to 1 thread while an FTP upload is active. Includes configurable `7z Threads` (default `2`) and a boosted 256 KB FTP transfer buffer.
- **Pause, Resume & Auto-Retry FTP:** Pause and resume an active queue at any time with pre-resume FTP reachability checks. Mid-transfer socket drops automatically retry up to 3 times, and missing parent directories along the `Remote Path` are created automatically.
- **Persistent Temp & Smart Resume:** Closing the app with active or un-uploaded temp files prompts you to keep or delete them. On next launch, finished ISOs and GOD/Install Disc folders in `TempWorkDir` (including manually placed files) are automatically detected as `GOD Ready (Skip Prep)`, `XISO Ready (Skip Prep)`, or `ISO Ready (Skip Unzip)` so completed steps are skipped.
- **Live Queue Scrolling & Reordering:** Scroll through the queue and reorder upcoming `Queued` games with `Up`/`Down` while a batch is actively running.
- **Three Progress Bars with Live Timers:** Track Overall Batch progress, Prep progress, and FTP Upload progress (MB transferred, MB/s, ETA) simultaneously—each with its own live elapsed timer.
- **History & Failure Recovery:** Tracks completed uploads in `Xbox360UnzipISO2GOD-Completed.txt` so finished games stay unchecked on reload. Failed FTP uploads are moved to `TempWorkDir\failed_uploads` for manual retry.

## Requirements
- [7-Zip](https://www.7-zip.org/) (`7z.exe`) — Required for `.zip`, `.7z`, and `.rar` archives
- [iso2god-rs](https://github.com/iliazeus/iso2god-rs/releases) (`iso2god-rs.exe`, CLI version) — Required for Play (GOD) mode
- [extract-xiso](https://github.com/XboxDev/extract-xiso/releases) (`extract-xiso.exe`) — Required only for Install Disc mode

## Quick Start

1. Download `Xbox360UnzipISO2GOD.exe` from the [Releases](../../releases) page (or run `Xbox360UnzipISO2GOD.ps1` in PowerShell).
2. Set your **Archive Folder**, **Temp Folder**, and paths to `iso2god-rs.exe`, `extract-xiso.exe`, and `7z.exe`.
3. Enter your Xbox 360 **IP**, **FTP User**, **FTP Pass**, and **Remote Path** (default `/Hdd1/Content/0000000000000000`), then click **Test FTP**.
4. Check the games you want to transfer, verify each row's **Mode** (`Play (GOD)` vs `Install Disc`), and click **Start Queue**.

## Temp Folder & Manual Resume

Temp files are stored per game under your configured **Temp Folder**:
- Extracted ISOs: `<TempWorkDir>\iso\<GameBaseName>\` (or `<TempWorkDir>\iso\<GameBaseName>.iso`)
- Converted Output: `<TempWorkDir>\output\<GameBaseName>\`
- Failed Uploads: `<TempWorkDir>\failed_uploads\<GameBaseName>\`

In-progress folders are marked with `_working.tmp` so interrupted extractions or conversions from a crash are never mistakenly uploaded. Completed folders are marked with `_iso.ok` / `_out.ok`, and manually placed `.iso` or Title ID folders are also recognized automatically.

## Generated Files

- `Xbox360UnzipISO2GOD-Config.json` — Saves your folder paths, FTP credentials, thread counts, and options next to the executable.
- `Xbox360UnzipISO2GOD-Completed.txt` — Lists uploaded game filenames so they are marked `Already Uploaded` on future runs (use **Reset History** to clear).

## NOTE: This code was AI assisted in it's creation, but all processing uses existing tools such as 7zip, iso2god-rs, and extract-xiso. This is really just a convenient GUI to help save time and drive space if all your Xbox 360 backups are already compressed.

## Credits
- Icon: Xbox 360 folder file icon by [tRiBaLmArKiNgS](https://icon-icons.com/authors/33-tribalmarkings)
