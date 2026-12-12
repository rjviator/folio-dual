# The list of file types carried on macOS

`freedesktop.org.xml` is the freedesktop.org shared MIME-info database,
unchanged, from shared-mime-info 2.5.1
(https://gitlab.freedesktop.org/xdg/shared-mime-info). It is not Folio's own
work and is not under Folio's MIT licence: it is licensed under the GNU
General Public License, version 2 or (at your option) any later version. The
text of that licence is in `COPYING` beside this file.

Linux has this database installed; macOS doesn't, and Qt's own list there
names file types differently. The macOS build carries this file as a resource
so that Folio tells file types there as it does on Linux.
