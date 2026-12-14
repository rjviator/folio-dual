#pragma once
// What Folio asks of Linux that macOS spells another way, or does without.
// Included by the files that use it; on Linux it adds nothing.
#ifdef __APPLE__

#include <cerrno>
#include <cstdio>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

// stat's times are st_mtimespec there.
#define st_mtim st_mtimespec
#define st_atim st_atimespec
#define st_ctim st_ctimespec

// statx, as far as Folio reads it: the mode and when the file was made.
#define STATX_TYPE 0x1u
#define STATX_MODE 0x2u
#define STATX_BTIME 0x800u
struct statx {
    unsigned stx_mask;
    mode_t stx_mode;
    struct timespec stx_btime;
};
inline int statx(int, const char *path, int flags, unsigned, struct statx *out) {
    struct stat st {};
    const int result = (flags & AT_SYMLINK_NOFOLLOW) ? ::lstat(path, &st) : ::stat(path, &st);
    if (result != 0)
        return result;
    out->stx_mask = STATX_TYPE | STATX_MODE | STATX_BTIME;
    out->stx_mode = st.st_mode;
    out->stx_btime = st.st_birthtimespec;
    return 0;
}

// No kernel copy between two handles: the caller reads and writes instead.
inline ssize_t copy_file_range(int, void *, int, void *, size_t, unsigned) {
    errno = ENOSYS;
    return -1;
}

// rename that never replaces.
#define RENAME_NOREPLACE 1u
inline int renameat2(int, const char *from, int, const char *to, unsigned flags) {
    return (flags & RENAME_NOREPLACE) ? ::renamex_np(from, to, RENAME_EXCL) : ::rename(from, to);
}

// Advice about the page cache, and writing past it: done without.
#define POSIX_FADV_SEQUENTIAL 0
#define POSIX_FADV_DONTNEED 0
inline int posix_fadvise(int, off_t, off_t, int) { return 0; }
#ifndef O_DIRECT
#define O_DIRECT 0
#endif

// A handle to look at a file by: one opened for reading does (fchmod takes it).
#ifndef O_PATH
#define O_PATH O_RDONLY
#endif

#endif // __APPLE__
