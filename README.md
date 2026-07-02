# Glimpse

A minimal, dependency-free native macOS app for viewing `.md` files.
Built entirely on Apple's own frameworks (AppKit + WebKit) — everything
lives in a single `main.swift`, no packages, no downloads, no network access.

## Why

Every markdown viewer I found was either an Electron app bundling an
entire browser, a full-blown editor when all I wanted was to read, or
something that required a package manager and a dozen dependencies just
to render a heading. I needed something that opens fast, stays out of
the way, and does one thing well. Nothing fit, so I built this.

## Features

- Renders headings, bold, italic, inline code, fenced code blocks, links,
  images, blockquotes, ordered/unordered lists, and horizontal rules
- Live-reloads automatically when the file changes on disk
- Light, dark, and system-following themes (View → Theme)
- Zoom in/out to adjust text size (View → Zoom In/Out)

## Keyboard Shortcuts

| Shortcut | Action |
|----------|--------|
| `⌘O` | Open file |
| `⌘R` | Reload |
| `⌘+` | Zoom in |
| `⌘-` | Zoom out |
| `⌘0` | Reset zoom |
| `⌘W` | Close window |
| `⌘Q` | Quit |

Theme and zoom preferences persist across launches.

## Requirements

Xcode Command Line Tools (not the full Xcode app):

```
xcode-select --install
```

## Build

```
chmod +x build.sh
./build.sh
```

## Install

```
mv Glimpse.app /Applications/
```

## Set as Default Viewer

Right-click any `.md` file in Finder → **Get Info** → **Open with** →
**Glimpse** → **Change All…**

## Usage

```
open -a Glimpse file.md
```

Or double-click any `.md` file in Finder once set as the default viewer.

## Limitations

This is a hand-written parser, not a full CommonMark implementation.
It does not support tables, nested lists, footnotes, or forced line breaks.
