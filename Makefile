# Unfo. The desktop app stays at the repo root. The site lives in site/.
#
#   make app                 run Unfo on macOS
#   make app DEVICE=windows  run Unfo on Windows
#   make app DEVICE=linux    run Unfo on Linux
#   make site                open the site locally
#   make site-build          build the static site

.PHONY: app site site-build

DEVICE ?= macos

app:
	flutter pub get
	flutter run -d $(DEVICE)

site:
	npm --prefix site install
	npm --prefix site run dev

site-build:
	npm --prefix site install
	npm --prefix site run build
