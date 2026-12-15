# Unfo

Unfo is an open-source desktop app for seeing what is using space on your computer. It draws a treemap of a folder you choose: big things are big, names sit on the blocks, and the block under the pointer tells you its name, size, and share of the folder. Click a folder to open it. Show in Finder, Explorer, or Files reveals an item where it lives. Search stays on your machine. Moving an item to the Trash or Recycle Bin is optional, and you can restore it yourself.

It runs on macOS, Windows, and Linux. The macOS app is unsandboxed. The first time you scan Desktop, Documents, or Downloads, macOS asks for access. Protected locations such as Mail still need Full Disk Access.

## Download

Free builds are on the [latest release](https://github.com/Linkstone-Studios/unfo/releases/latest). The site is published from `site/` in this repo.

The macOS app is not notarized. The first time you open it, right-click Unfo and choose Open.

## Run it

Install the Flutter SDK, then from this directory:

```shell
flutter pub get
flutter run -d macos
flutter run -d windows
flutter run -d linux
```

Release builds:

```shell
flutter build macos
flutter build windows
flutter build linux
```

The macOS app is unsandboxed so it can read and trash the folders you pick. Protected locations such as Mail still need Full Disk Access:

1. Open Unfo once.
2. System Settings → Privacy & Security → Full Disk Access.
3. Enable Unfo, then quit and reopen it.

A `flutter run` build lives in a changing path, so macOS may ask you to enable Full Disk Access again. A `flutter build macos` app keeps a stable path.

## Search

Search applies to the folder you are looking at.

- Words match names. `report 2024` matches names containing both.
- Kind words match that kind or a name containing the word: `video`, `photos`, `music`, `archive`, `docs`, `code`, `app`, `cache`.
- `ext:pdf`, `*.pdf`, or `.pdf` matches an extension.
- `>500mb`, `over 1 gb`, `under 10mb`, and `100mb..2gb` match size. A bare `500mb` means at least that large.
- `empty` matches zero-byte items. `hidden` matches names that start with a dot.
- Quote a phrase to search for it exactly as a name: `"My Photos"`.

File totals add matching files so a folder is not counted a second time. If nothing but folders match, the total is those folders.

## What it will not do

Unfo does not follow symbolic links, so a target is not counted twice. A hard link is counted the first time the scan sees that file. It will not move an entire disk root to the Trash. If moving to the Trash fails, the file stays where it is.

Sizes are allocated disk space. A short file can take a whole block, and an evicted cloud file can take none. Copy-on-write clones can still be counted separately. Apps, photo libraries, and similar packages are one block. A folder with hundreds of entries keeps the largest and groups the rest. Local snapshots and purgeable space are not files, so a full disk can look smaller here than in Storage settings.

## License

MIT. See [LICENSE](LICENSE).
