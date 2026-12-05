# Xbox360-UnzipISO2GOD
Unzips .zip, .rar, and .7z files to ISO in a temporary folder. Uses ISO2GOD-rs or extract-xiso to convert ISO to GoD format and uploads via FTP to your 360 and then deletes everything aside from your original archive.

A GUI tool that automates extracting Xbox 360 game archives, converting ISOs to Games on Demand (GOD) or extracting Install Discs, and uploading them directly to a modded Xbox 360 over FTP.

## Features
- Batch Queue & Auto-Resume: Queue multiple games, reorder them, and track completed uploads in `Xbox360UnzipISO2GOD-Completed.txt` so interrupted batches pick up where they left off. Includes a Reset History button to clear completed items.
- Archive Support: Extracts `.zip`, `.7z`, `.rar`, and multi-part archives (`.part1.rar`, `.7z.001`, `.zip.001`) automatically without queuing secondary parts.
- Play Disc & Install Disc Modes:
  - Play (GOD): Converts `.iso` files using `iso2god-rs` with `--trim` and multi-threading. Standard multi-disc games merge cleanly into the same Title ID folder.
  - Install Disc: Extracts mandatory install discs (e.g., GTA V, Halo 4, Forza Motorsport 4) using `extract-xiso` and uploads the `Content\0000000000000000\<TitleID>` folder directly. Filenames containing `install` auto-select this mode, or use Toggle Mode to switch manually.
- Disk-Space Friendly: Deletes extracted `.iso` files immediately after conversion/extraction, and optionally deletes local GOD/output files after a successful FTP transfer—while keeping your original archives untouched. Failed FTP uploads are preserved in a `failed_uploads` folder for manual retry.
- Live Dual Progress Bars: Tracks overall batch progress alongside live 7-Zip extraction percentages and game-wide FTP upload progress (MB transferred, speed in MB/s, and ETA).
- Persistent Config & FTP Testing: Saves all paths and FTP credentials to `Xbox360UnzipISO2GOD-Config.json` and includes a one-click Test FTP button.
## Requirements
Download and place the following CLI tools on your PC (links are also available inside the app's Info button):

1. [7-Zip](https://github.com/ip7z/7zip/releases) (`7z.exe`) — Archive extraction ([official site](https://www.7-zip.org/))
2. [iso2god-rs](https://github.com/iliazeus/iso2god-rs/releases) (`iso2god-rs.exe`, CLI version) — Converting Play Disc ISOs to GOD format
3. [extract-xiso](https://github.com/XboxDev/extract-xiso/releases) (`extract-xiso.exe`) — Required only if queuing games in Install Disc mode

## Running the Executable
1. Download the powershell script and run it or just run the provided Xbox360 UnzipISO2GOD.exe.
2. Launch the app and configure your Archive Folder, Temp Folder, and tool paths under Folders & Tools.
3. Enter your Xbox 360's IP address, FTP credentials, and Remote Path (default: `/Hdd1/Content/0000000000000000`), then click Test FTP to verify the connection.
4. Check the games you want to process, verify each row's Mode (`Play (GOD)` vs. `Install Disc`), and click Start Queue.


## NOTE: This code was AI assisted in it's creation, but all processing uses existing tools such as 7zip, iso2god-rs, and extract-xiso. This is really just a convenient GUI to help save time and drive space if all your Xbox 360 backups are already compressed.
