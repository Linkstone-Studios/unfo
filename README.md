# Unfo

Unfo is an open-source desktop app for seeing what is using space on your computer. It draws a treemap of a folder you choose: big things are big, names sit on the blocks, and the block under the pointer tells you its name, size, and share of the folder. Click a folder to open it. Show in Finder, Explorer, or Files reveals an item where it lives. Search stays on your machine. Moving an item to the Trash or Recycle Bin is optional, and you can restore it yourself.

It runs on macOS, Windows, and Linux. The macOS app is unsandboxed. The first time you scan Desktop, Documents, or Downloads, macOS asks for access. Protected locations such as Mail still need Full Disk Access.

## Download

Free builds are on the [latest release](https://github.com/Linkstone-Studios/unfo/releases/latest). The site is [unfo.io](https://unfo.io).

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

## Publishing

The site and the desktop builds ship on their own. Preview the page with `make site` at http://localhost:4321. Run the app with `make app`.

### Website

Edit files under `site/`, commit, and push to `main`. [`.github/workflows/site.yml`](.github/workflows/site.yml) builds the page and publishes it to https://unfo.io. That workflow runs when the push changes `site/` or the workflow file, and it can also be started by hand from the Actions tab. A push that only changes the Flutter app leaves the live page as it is.

`unfo.io` is already the GitHub Pages domain for this repo. The site is served from `/`.

### A new app version

The buttons on the site always download these files from the latest release:

- `Unfo-macOS.dmg`
- `Unfo-Windows.zip`
- `Unfo-Linux.tar.gz`

Leave those filenames as they are. The page does not need a new deploy when a release goes out.

Set `version` in [pubspec.yaml](pubspec.yaml) to the same number, commit it, then tag that commit and push the tag. The tag is `v` plus the version. `v1.0.1` is Unfo 1.0.1. The release build uses the tag as its version.

```shell
git tag v1.0.1
git push origin main
git push origin v1.0.1
```

Pushing a `v*` tag runs [`.github/workflows/release.yml`](.github/workflows/release.yml). It builds macOS, Windows, and Linux, and attaches the three files to a GitHub Release. The release shows up at https://github.com/Linkstone-Studios/unfo/releases once the builds finish, usually about ten minutes. The workflow writes the release notes, including the first-launch notes: the macOS app is not notarized, Windows may show a SmartScreen warning, and Linux is an archive you extract and run with `./unfo`.

Ship the next version as a new tag, such as `v1.0.2`.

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
