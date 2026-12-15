#pragma once

#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QString>
#include <QTemporaryDir>
#include <QTimer>
#include <memory>

#include "officewarm.h"

// Word, Excel and PowerPoint files (and their OpenDocument cousins) have no
// viewer of their own: LibreOffice renders them to a PDF in the background,
// as Sushi does for Nautilus, and the PDF viewer shows that. The one the file
// manager keeps running does it where there is one (see OfficeWarm), and
// otherwise one started for the document. The PDFs are
// kept in ~/.cache/folio-dual/office, named by the file's path, size and time,
// so looking at a document again is instant.
class OfficeRender : public QObject {
    Q_OBJECT

public:
    explicit OfficeRender(QObject *parent = nullptr);
    ~OfficeRender() override;

    // Whether LibreOffice is asked to render this type.
    static bool handles(const QString &mime, const QString &extension = {});
    // A spreadsheet: rendered one sheet to a page, each named in the PDF's outline.
    static bool isSheet(const QString &mime, const QString &extension = {});
    // The rendered PDF for the file as it is now, or nothing if it has none yet.
    static QString cached(const QString &path);
    // Where the file's PDF is kept, rendered or not.
    static QString cachePath(const QString &path);
    static QString cacheDir();
    // Makes the cache's folder, its owner's alone.
    static bool prepare();
    // Moves the PDF made in `folder` to `target`, in the cache: gives it, or nothing.
    static QString keep(const QString &folder, const QString &target);
    // How long a document waits for the office kept running while that is
    // on another, in milliseconds, before a LibreOffice is started for it.
    static int s_patience;
    // Drops the PDFs used longest ago once the cache passes `limit` bytes.
    // `keep` stays whatever its size: the PDF about to be shown.
    static void trim(qint64 limit = 500ll * 1024 * 1024, const QString &keep = {});

    // Renders `path`, dropping whatever was being rendered before. Answers
    // with done(): the PDF, or a sentence saying what went wrong.
    void render(const QString &path, const QString &mime, const QString &extension, int attempt = 0);
    void cancel();
    QString rendering() const { return m_path; }

signals:
    void done(const QString &path, const QString &pdf, const QString &error);

private:
    // One file on its way to a PDF: `target` is where it's kept, `out` where it's made.
    struct Job {
        QString path, mime, extension;
        int attempt;
        QString target;
        std::shared_ptr<QTemporaryDir> out;
    };
    void handedBack(const QString &path, OfficeWarm::Result result);
    void slowly();
    void convert(const Job &job, const QString &soffice);
    void finish(QProcess *process, const Job &job, bool ok);

    // The LibreOffice started for this document, when it goes the slow way.
    QPointer<QProcess> m_process;
    // Handed to the office kept running; `m_queued` while that is still on
    // another document, which `m_patience` waits for only so long.
    bool m_handed = false;
    bool m_queued = false;
    QTimer m_patience;
    QString m_path, m_mime, m_extension;
    int m_attempt = 0;
};
