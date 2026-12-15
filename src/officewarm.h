#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QStringList>
#include <QTemporaryDir>
#include <memory>

// Starting LibreOffice is most of what a document's preview waits for, so the
// file manager keeps one running behind it for as long as it's open, with a
// profile of its own, and hands it each document over the Python bridge that
// LibreOffice ships. A preview window or a file chooser hands its documents
// to the same one while it's there. Whatever goes wrong here, the document is
// still converted the slow way, by a LibreOffice started for it alone (see
// OfficeRender).
class OfficeWarm : public QObject {
    Q_OBJECT

public:
    static OfficeWarm *instance();
    ~OfficeWarm() override;

    // The file manager calls this once: the office is started `delay`
    // milliseconds on, and kept until the app quits.
    void keep(int delay = 1500);
    // Whether there is an office to hand a document to.
    bool ready();
    // The office takes one document at a time and can't be told to stop, so
    // one is handed over only when it's free; a document stepped away from
    // is finished all the same, and its PDF kept for coming back to.
    // The file being rendered now, if any.
    QString rendering() const { return m_path; }
    // How long it has been on that file, in milliseconds.
    qint64 busyFor() const { return m_client && m_since.isValid() ? m_since.elapsed() : 0; }
    // Hands `path` over, a spreadsheet's `sheets` one to a page: false if
    // the office is busy or not there. Answered with finished().
    bool begin(const QString &path, bool sheets);
    // Ends the office, and stops keeping it.
    void stop();
    qint64 officePid() const { return m_office ? m_office->processId() : 0; }

    // Made: the PDF is in the cache. Refused: the document can't be shown,
    // as with one that wants a password. Lost: the office wasn't there to
    // ask after all, and the document is still to be converted.
    enum Result { Made, Refused, Lost };
    Q_ENUM(Result)
    // The office is started afresh after this many documents, or once it
    // has grown past this many megabytes: it gains memory over a long run.
    static int s_maxDocuments;
    static int s_maxMegabytes;

signals:
    void finished(const QString &path, OfficeWarm::Result result);
    // Free to take another document (or gone: see ready()).
    void idle();

private:
    explicit OfficeWarm(QObject *parent);
    QString pipe() const;
    QString socketPath() const;
    QProcess *client(const QStringList &request, int wait, QObject *parent);
    void done(QProcess *process, Result result);
    void start();
    void launch();
    void warm(int wait);
    void restart();
    void end();
    void ended(bool answered);
    int megabytes() const;

    QPointer<QProcess> m_office;
    // What is asking a newly started office whether it's there yet.
    QPointer<QProcess> m_warming;
    bool m_kept = false;
    bool m_ready = false;
    bool m_starting = false;
    // Hand-overs that found nobody there, in a row: after a few, it's given up.
    int m_failures = 0;
    int m_documents = 0;
    int m_firstRuns = 0;
    // The hand-over under way, and the file it is of.
    QPointer<QProcess> m_client;
    QString m_path;
    QElapsedTimer m_since;
};
