#pragma once

#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QStringList>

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
    // Whether a document can be handed over now.
    bool ready();
    // The hand-over of one document, ready to start: `source` rendered to
    // `pdf`, a spreadsheet's `sheets` one to a page. It ends with 0 when the
    // PDF is made, with Refused when the document can't be shown, and with
    // anything else when the office wasn't there to ask.
    QProcess *convert(const QString &source, const QString &pdf, bool sheets, QObject *parent);
    // A hand-over nobody is waiting for any more is left to finish, briefly:
    // the office can't be told to stop, and one held up by a huge document
    // is started afresh rather than keep the next one waiting.
    void abandon(QProcess *client);
    // Ends the office, and stops keeping it.
    void stop();
    qint64 officePid() const { return m_office ? m_office->processId() : 0; }

    static constexpr int Refused = 2;
    // The office is started afresh after this many documents, or once it
    // has grown past this many megabytes: it gains memory over a long run.
    static int s_maxDocuments;
    static int s_maxMegabytes;
    // How long an abandoned hand-over may hold the office up, in milliseconds.
    static int s_patience;

private:
    explicit OfficeWarm(QObject *parent);
    QString pipe() const;
    QString socketPath() const;
    QProcess *client(const QStringList &request, int wait, QObject *parent);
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
    int m_active = 0;
    int m_firstRuns = 0;
};
