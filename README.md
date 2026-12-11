# Folio Dual

Folio Dual is a fork of [Files (`folio`)](https://github.com/omacom/folio), Omarchy's file manager, for people who miss a dual-pane browser with tabs. Everything Folio does is still here; the fork adds:

- **Tabs on each pane.** Ctrl+T opens one, Ctrl+W closes it, Ctrl+Tab and Alt+1…9 move between them. Drag a tab to reorder it, onto the other pane to move it there, or onto the far half of the window to split. Files dropped on a tab land in its folder. Right-click a folder for **Open in New Tab**.
- **Two panes, side by side or stacked.** The split button at the end of the tab strip goes round: one pane, left and right, top and bottom. Stacked panes share the one path bar, which follows the pane in use.
- **A preview pane** under both panes (Ctrl+Shift+P) that shows the file selected in whichever pane was used last. Drag its top edge to size it; double-click the grip for short or tall.
- **Word, Excel and PowerPoint previews**, in the pane and in the Space preview. Workbooks show each sheet as a tab along the bottom. This needs LibreOffice installed (`soffice` on the path); the first look at a file takes a few seconds while it is converted, and later looks come from `~/.cache/folio-dual`.
- **Tab sets**: name the tabs of the pane you're using and bring them back later, in whichever pane is in use, from the stacked-pages button on the path bar.
- **The last session's tabs** come back on a launch that names no folder.
- **A look of its own**, in the theme's colours: tinted bars, the tab shown as a card under an accent edge (grey on the pane without the keyboard), icons in colour by kind, and list headings that sort on a click.
- **Settings** at the foot of the sidebar (the sliders button): icons in colour, text size, row spacing and sidebar spacing, for this app alone and applied at once. They are kept in `~/.config/folio-dual/folio-dual.conf`.

It installs beside Folio rather than over it: the app id is `folio-dual`, and its settings are its own. Pins, plugins and thumbnails are shared with Folio.

## Building

```sh
bin/build                      # compiles build/folio
install -m755 build/folio ~/.local/bin/folio-dual
```

Then add a launcher, `~/.local/share/applications/folio-dual.desktop`:

```ini
[Desktop Entry]
Type=Application
Name=Folio Dual
Exec=folio-dual %U
Icon=folio
StartupWMClass=folio-dual
MimeType=inode/directory;
```

It needs what Folio needs (Qt 6 with Quick and Pdf, CMake), plus LibreOffice for the Office previews.

## Status

This is a personal fork, kept working on one Omarchy desktop and shared in case it is useful. The Office previews and the tabs are offered upstream as [omacom/folio#502](https://github.com/omacom/folio/pull/502) and [#503](https://github.com/omacom/folio/pull/503). Known gaps:

- New text is English only; Folio's other languages fall back to English for it.
- Tab sets can be saved, opened and removed, but not renamed.
- Folio's tests pass, with tests added for the tabs, the split, the preview pane and the Office conversion.
- The preview pane renders in the file manager's own process, so a file that crashes a decoder takes the window with it. The Space preview is still a separate process.

Folio Dual is not affiliated with Omarchy or its authors. What follows is Folio's own README.

---

# Files

![Files showing a folder of photos in the grid](docs/grid.png)

Files (`folio`) is Omarchy's file manager. It's one quiet window that follows your Omarchy theme and language, works from the keyboard, and never crawls your home folder in the background: folders are read when you open them, and thumbnails are made when a tile needs one, shared with every other app through `~/.cache/thumbnails`.

- **Three views**: Finder-style columns, a list that opens folders in place as a tree, and a grid with real previews. Ctrl+1/2/3 switches.
- **Space previews** pictures, video, audio, PDFs, text and Markdown at full size, and the names inside archives, in their own window.
- **The sidebar** holds everything in your home folder, Folio-pinned folders, Recents, Trash with restore, your drives, and the machines on your tailnet, which open over SFTP.
- **Right-click** (or Alt+Enter) to open with another app, rename, duplicate, compress, share by Dropbox link, Taildrop or LocalSend, and delete. Copy and paste work with other apps, and nothing is ever overwritten.
- **Split** the window in two with Ctrl+Alt+N to move things between folders.
- **Plugins** add sidebar sections, Share entries and views; Tailscale, Dropbox and LocalSend are plugins too. [docs/plugins.md](docs/plugins.md) shows how to write one.

| Columns | Preview |
| --- | --- |
| ![The column view, four folders deep](docs/columns.png) | ![A photo in the preview window](docs/preview.png) |

## Keys

| Key | Does |
| --- | --- |
| Arrows, ⏎ | Move, open |
| Space | Preview |
| Backspace, Alt+← / Alt+→ | Up, back, forward |
| Ctrl+L | Type a path |
| Type a name | Show only what matches here |
| / | Search here and below |
| Ctrl+C / X / V | Copy, cut, paste |
| F2, Delete | Rename, move to the trash |
| Ctrl+Shift+N | New folder |
| Ctrl+P | Pin the folder |
| Ctrl+N, Ctrl+Alt+N | New window, split |
| Tab, Shift+Tab | Sidebar, panes and details |
| ? | Every other shortcut |

## Open and save dialogs

Files can also be the Open and Save dialog in other apps. `folio chooser` is a file chooser for xdg-desktop-portal, which apps like Firefox, Chromium and every Flatpak ask for their dialogs. To use it, put this in `~/.config/xdg-desktop-portal/hyprland-portals.conf`:

```ini
[preferred]
default=hyprland;gtk
org.freedesktop.impl.portal.FileChooser=folio
```

Then `systemctl --user restart xdg-desktop-portal`. A dialog is then a Files window, with a bar along the bottom for the name to save under, Cancel and the button that answers. When the app offers a choice of filters (Images, All files), they're under the funnel beside the view buttons, or Ctrl+F. ⏎ on a file or a double click picks it, Ctrl+⏎ answers from anywhere, and Escape or closing the window cancels.

Its windows have their own app id, `folio-chooser`, and open at 875×600, the size Omarchy gives its floating windows. To float and center them the way Omarchy does GTK's dialogs, add this to `~/.config/hypr/hyprland.lua`:

```lua
o.window("folio-chooser", { tag = "+floating-window" })
```

| Open | Save |
| --- | --- |
| ![Open, in Pictures with the app's Images filter](docs/chooser-open.png) | ![Save, with the name selected up to its extension](docs/chooser-save.png) |

Two things it leaves out. Some apps add their own choices to a dialog (an encoding, say); those aren't shown, and the app keeps its defaults. And the dialog isn't attached to the app's window: it opens as a window of its own, not over the app.


Files is C++ and Qt Quick. `bin/build` compiles it into `build/folio`, and `bin/test` runs the tests. Omarchy installs it from [omarchy-pkgs](https://github.com/omacom/omarchy-pkgs).

## License

Files is released under the [MIT License](LICENSE).
