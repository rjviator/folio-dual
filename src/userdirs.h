#pragma once
// Where what's the user's own is kept: their data, their settings, what can
// be made again. On Linux that's what Qt says. On macOS Qt never reads the
// XDG_* variables, so they're read here: the tests keep everything they
// write in folders of their own through them, and a person can too.
#include <QStandardPaths>
#include <QString>

namespace UserDirs {
inline QString of(QStandardPaths::StandardLocation location, const char *variable) {
#ifdef __APPLE__
    if (const QString set = qEnvironmentVariable(variable); set.startsWith('/'))
        return set;
#else
    Q_UNUSED(variable);
#endif
    return QStandardPaths::writableLocation(location);
}
inline QString data() { return of(QStandardPaths::GenericDataLocation, "XDG_DATA_HOME"); }
inline QString config() { return of(QStandardPaths::GenericConfigLocation, "XDG_CONFIG_HOME"); }
inline QString cache() { return of(QStandardPaths::GenericCacheLocation, "XDG_CACHE_HOME"); }
}
