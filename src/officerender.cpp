#include "userdirs.h"
#include "officerender.h"
#include "officewarm.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QSet>
#include <QStandardPaths>
#include <QTemporaryDir>
#ifdef __APPLE__
#include <QImage>
#include <QPageSize>
#include <QPainter>
#include <QPdfWriter>
#include <QThreadPool>
// finder_mac.mm
QImage folioMacThumbnail(const QString &path, int pixels);
#endif
#include <QTimer>
#include <QUrl>
#include <algorithm>
#include <memory>
#include <signal.h>
#ifdef __linux__
#include <sys/prctl.h>
#endif
#include <unistd.h>

namespace {
const QSet<QString> &sheetExtensions() {
    static const QSet<QString> set{"xls", "xlsx", "xlsm", "xlsb", "xlt", "xltx", "ods", "ots", "fods"};
    return set;
}
const QSet<QString> &otherExtensions() {
    static const QSet<QString> set{"doc", "docx", "docm", "dot", "dotx", "rtf", "odt", "ott", "fodt",
                                   "ppt", "pptx", "pptm", "pps", "ppsx", "pot", "potx", "odp", "otp", "fodp"};
    return set;
}
}

int OfficeRender::s_patience = 1500;

OfficeRender::OfficeRender(QObject *parent) : QObject(parent) {
    m_patience.setSingleShot(true);
    connect(&m_patience, &QTimer::timeout, this, [this] {
        // The office is still on another document: this one doesn't wait for it.
        if (m_queued)
            slowly();
    });
    OfficeWarm *office = OfficeWarm::instance();
    connect(office, &OfficeWarm::finished, this, &OfficeRender::handedBack);
    connect(office, &OfficeWarm::idle, this, [this, office] {
        if (!m_queued)
            return;
        if (office->begin(m_path, isSheet(m_mime, m_extension))) {
            m_queued = false;
            m_patience.stop();
        } else if (!office->ready()) {
            slowly();
        }
    });
}

OfficeRender::~OfficeRender() { cancel(); }

bool OfficeRender::isSheet(const QString &mime, const QString &extension) {
    return mime.contains("spreadsheet") || mime == "application/vnd.ms-excel"
        || mime.startsWith("application/vnd.ms-excel.") || sheetExtensions().contains(extension.toLower());
}

bool OfficeRender::handles(const QString &mime, const QString &extension) {
    if (isSheet(mime, extension))
        return true;
    return mime == "application/msword" || mime == "application/rtf" || mime == "text/rtf"
        || mime == "application/vnd.ms-powerpoint" || mime.startsWith("application/vnd.ms-word")
        || mime.startsWith("application/vnd.ms-powerpoint")
        || mime.startsWith("application/vnd.openxmlformats-officedocument.")
        || mime.startsWith("application/vnd.oasis.opendocument.text")
        || mime.startsWith("application/vnd.oasis.opendocument.presentation")
        || otherExtensions().contains(extension.toLower());
}

QString OfficeRender::cacheDir() {
    return UserDirs::cache() + "/folio-dual/office";
}

QString OfficeRender::cachePath(const QString &path) {
    const QFileInfo info(path);
    const QByteArray key = info.absoluteFilePath().toUtf8() + '\n' + QByteArray::number(info.size()) + '\n'
                         + QByteArray::number(info.lastModified().toMSecsSinceEpoch());
    return cacheDir() + '/' + QString::fromLatin1(QCryptographicHash::hash(key, QCryptographicHash::Sha1).toHex())
         + ".pdf";
}

QString OfficeRender::cached(const QString &path) {
    const QString pdf = cachePath(path);
    return QFileInfo(pdf).size() > 0 ? pdf : QString();
}

void OfficeRender::trim(qint64 limit, const QString &keep) {
    QFileInfoList files = QDir(cacheDir()).entryInfoList({"*.pdf"}, QDir::Files, QDir::Time); // newest first
    qint64 total = 0;
    for (const QFileInfo &file : files) {
        total += file.size();
        // The one just made is about to be shown, however big it is.
        if (total > limit && file.absoluteFilePath() != keep)
            QFile::remove(file.absoluteFilePath());
    }
}

// LibreOffice itself rather than the script that starts it, where it's found
// beside it: the script leaves soffice.bin running as a grandchild.
static QString converter() {
    QString soffice = QStandardPaths::findExecutable("soffice");
#ifdef __APPLE__
    // On a Mac it's inside its app, which is on no PATH.
    if (soffice.isEmpty())
        soffice = QStandardPaths::findExecutable("soffice", {"/Applications/LibreOffice.app/Contents/MacOS"});
#endif
    if (soffice.isEmpty())
        return {};
    const QString binary = QFileInfo(QFileInfo(soffice).canonicalFilePath()).absolutePath() + "/soffice.bin";
    return QFileInfo(binary).isExecutable() ? binary : soffice;
}

// The conversion and whatever it started: it runs as a process group of its own.
static void stop(QProcess *process) {
    const qint64 pid = process->processId();
    if (pid > 0)
        ::kill(-pid_t(pid), SIGKILL);
    process->kill();
}

void OfficeRender::cancel() {
    if (m_process) {
        m_process->disconnect(this);
        QProcess *process = m_process;
        connect(process, &QProcess::finished, process, &QObject::deleteLater);
        stop(process);
        m_process = nullptr;
    }
    // One handed to the office kept running is left to finish there: it
    // can't be told to stop, and its PDF is kept for coming back to.
    m_handed = false;
    m_queued = false;
    m_patience.stop();
    m_path.clear();
}

// The cache and its folder are their owner's alone: a document's pages are as private as the document.
bool OfficeRender::prepare() {
    const QString folio = QFileInfo(cacheDir()).absolutePath();
    if (!QDir().mkpath(cacheDir()))
        return false;
    QFile::setPermissions(folio, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    QFile::setPermissions(cacheDir(), QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return true;
}

// The PDF made in `folder` becomes the one kept at `target`.
QString OfficeRender::keep(const QString &folder, const QString &target) {
    const QFileInfoList made = QDir(folder).entryInfoList({"*.pdf"}, QDir::Files);
    if (made.isEmpty() || made.first().size() <= 0)
        return {};
    QFile::remove(target);
    if (!QFile::rename(made.first().absoluteFilePath(), target))
        return {};
    QFile::setPermissions(target, QFile::ReadOwner | QFile::WriteOwner);
    trim(500ll * 1024 * 1024, target);
    return target;
}

void OfficeRender::render(const QString &path, const QString &mime, const QString &extension, int attempt) {
    cancel();
    m_path = path;

    const QString soffice = converter();
#ifdef __APPLE__
    // Without LibreOffice, a Mac still has Quick Look: its picture of the
    // document's first page, kept as a PDF of one page.
    if (soffice.isEmpty()) {
        const QString folio = QFileInfo(cacheDir()).absolutePath();
        QDir().mkpath(cacheDir());
        QFile::setPermissions(folio, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        QFile::setPermissions(cacheDir(), QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        const QString target = cachePath(path);
        const QPointer<OfficeRender> self(this);
        QThreadPool::globalInstance()->start([self, path, target] {
            const QImage page = folioMacThumbnail(path, 2400);
            bool made = false;
            if (!page.isNull()) {
                const QString part = target + ".part";
                {
                    QPdfWriter writer(part);
                    writer.setResolution(144);
                    writer.setPageSize(QPageSize(QSizeF(page.width() / 2.0, page.height() / 2.0), QPageSize::Point));
                    writer.setPageMargins(QMarginsF());
                    QPainter painter(&writer);
                    painter.fillRect(QRect(QPoint(0, 0), page.size()), Qt::white);
                    painter.drawImage(QPoint(0, 0), page);
                }
                QFile::remove(target);
                made = QFileInfo(part).size() > 0 && QFile::rename(part, target);
                if (made)
                    QFile::setPermissions(target, QFile::ReadOwner | QFile::WriteOwner);
            }
            QMetaObject::invokeMethod(qApp, [self, path, target, made] {
                // Dropped for another document, or the preview closed, meanwhile.
                if (!self || self->m_path != path)
                    return;
                self->m_path.clear();
                if (made)
                    trim(500ll * 1024 * 1024, target);
                emit self->done(path, made ? target : QString(), made ? QString() : tr("Couldn't make a preview of this document."));
            }, Qt::QueuedConnection);
        });
        return;
    }
#endif
    if (soffice.isEmpty()) {
        m_path.clear();
        emit done(path, {}, tr("Previewing documents needs LibreOffice."));
        return;
    }

    m_mime = mime;
    m_extension = extension;
    m_attempt = attempt;
    if (!prepare()) {
        m_path.clear();
        emit done(path, {}, tr("Couldn't make a preview of this document."));
        return;
    }
    // The office the file manager keeps running takes it, if it's there:
    // starting one is most of the wait. It takes one document at a time, so
    // while it's on another this one waits a moment for it, and no longer.
    OfficeWarm *office = OfficeWarm::instance();
    if (office->ready()) {
        if (office->rendering() == path || office->begin(path, isSheet(mime, extension))) {
            m_handed = true;
            return;
        }
        // On a document that's taking its time, it isn't waited for again.
        const qint64 left = s_patience - office->busyFor();
        if (left > 0) {
            m_handed = true;
            m_queued = true;
            m_patience.start(int(left));
            return;
        }
    }
    slowly();
}

// The office kept running has been through a document.
void OfficeRender::handedBack(const QString &path, OfficeWarm::Result result) {
    if (!m_handed || m_queued || path != m_path)
        return;
    if (result == OfficeWarm::Lost) {
        // It wasn't there to ask after all.
        slowly();
        return;
    }
    m_handed = false;
    m_path.clear();
    const QString pdf = result == OfficeWarm::Made ? cached(path) : QString();
    if (result == OfficeWarm::Made && pdf.isEmpty() && m_attempt < 2) {
        // Saved while it was converted: it's made again, a couple of times at most.
        render(path, m_mime, m_extension, m_attempt + 1);
        return;
    }
    if (pdf.isEmpty())
        emit done(path, {}, tr("Couldn't make a preview of this document."));
    else
        emit done(path, pdf, {});
}

// The slow way: a LibreOffice started for this document alone.
void OfficeRender::slowly() {
    m_handed = false;
    m_queued = false;
    m_patience.stop();
    const QString path = m_path;
    const QString soffice = converter();
    // The file as it is now: saved again while it converts, the PDF is of the old one.
    const QString target = cachePath(path);
    auto out = std::make_shared<QTemporaryDir>(cacheDir() + "/render-XXXXXX");
    if (soffice.isEmpty() || !out->isValid()) {
        m_path.clear();
        emit done(path, {}, tr("Couldn't make a preview of this document."));
        return;
    }
    convert(Job{path, m_mime, m_extension, m_attempt, target, out}, soffice);
}

// What was made, if anything, becomes the file's PDF.
void OfficeRender::finish(QProcess *process, const Job &job, bool ok) {
    if (process != m_process)
        return;
    m_process = nullptr;
    m_path.clear();
    process->deleteLater();
    // Saved while it was converted: what was made may be of either
    // version, so it's made again, a couple of times at most.
    if (ok && cachePath(job.path) != job.target) {
        if (job.attempt < 2) {
            render(job.path, job.mime, job.extension, job.attempt + 1);
            return;
        }
        ok = false;
    }
    const QString pdf = ok ? keep(job.out->path(), job.target) : QString();
    if (pdf.isEmpty()) {
        emit done(job.path, {}, tr("Couldn't make a preview of this document."));
        return;
    }
    emit done(job.path, pdf, {});
}

// Converted by a LibreOffice started for this document alone.
void OfficeRender::convert(const Job &job, const QString &soffice) {
    const QString &path = job.path;
    const std::shared_ptr<QTemporaryDir> &out = job.out;
    // Its own LibreOffice profile, so a LibreOffice the owner has open is neither waited on nor disturbed.
    const QString profile = UserDirs::cache()
                          + "/folio-dual/libreoffice";

    // A spreadsheet goes one sheet to a page, each sheet named in the outline, so the viewer can offer them as tabs.
    const QString filter = isSheet(job.mime, job.extension)
        ? QStringLiteral("pdf:calc_pdf_Export:{\"SinglePageSheets\":{\"type\":\"boolean\",\"value\":\"true\"},"
                         "\"ExportBookmarks\":{\"type\":\"boolean\",\"value\":\"true\"}}")
        : QStringLiteral("pdf");

    auto *process = new QProcess(this);
    m_process = process;
    const QStringList arguments{"-env:UserInstallation=" + QUrl::fromLocalFile(profile).toString(), "--headless",
                                "--norestore", "--nolockcheck", "--convert-to", filter, "--outdir", out->path(), path};
    // The preview is closed by ending its process, which runs no cleanup, so
    // the kernel is asked to end the conversion with it. LibreOffice itself is
    // simply killed. The script that starts it would die alone and leave it
    // running, so a shell stands over the script and takes the whole group
    // down when it's told the preview is gone.
    const bool direct = QFileInfo(soffice).fileName() == "soffice.bin";
    if (direct) {
        process->setProgram(soffice);
        process->setArguments(arguments);
    } else {
        process->setProgram("/bin/sh");
        process->setArguments(QStringList{"-c", "trap 'kill -KILL 0' TERM; \"$@\" & wait $!", "sh", soffice} + arguments);
    }
    process->setStandardOutputFile(QProcess::nullDevice());
    process->setStandardErrorFile(QProcess::nullDevice());
    process->setChildProcessModifier([direct] {
        ::setpgid(0, 0);
#ifdef __linux__
        ::prctl(PR_SET_PDEATHSIG, direct ? SIGKILL : SIGTERM);
#else
        Q_UNUSED(direct);
#endif
    });

    const auto finish = [this, process, job](bool ok) { this->finish(process, job, ok); };
    connect(process, &QProcess::finished, this, [this, process, job, finish](int code, QProcess::ExitStatus status) {
        // A profile's first run sets it up and ends by asking to be started again, the document untouched.
        if (process == m_process && status == QProcess::NormalExit && code == 81 && job.attempt < 2) {
            m_process = nullptr;
            process->deleteLater();
            render(job.path, job.mime, job.extension, job.attempt + 1);
            return;
        }
        finish(status == QProcess::NormalExit && code == 0);
    });
    connect(process, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            finish(false);
    });
    // A document LibreOffice can't get through is given up on.
    QTimer::singleShot(90 * 1000, process, [process] { stop(process); });
    process->start();
}
