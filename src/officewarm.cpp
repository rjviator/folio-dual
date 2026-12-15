#include "officewarm.h"
#include "officerender.h"
#include "userdirs.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <signal.h>
#ifdef __linux__
#include <sys/prctl.h>
#endif
#include <unistd.h>

int OfficeWarm::s_maxDocuments = 200;
int OfficeWarm::s_maxMegabytes = 600;

// Hand-overs that may find nobody there, in a row, before it's given up.
static const int s_tries = 5;

namespace {
// What hands a document to the office: LibreOffice's own Python bridge,
// run as `python3 -I -c <this> <pipe> <seconds to wait>` and then either
// `convert <file> <pdf> <sheets: 1 or 0>` or `warm <folder> <kinds>...`.
// It ends with 0 when done, 2 when the document can't be shown, 3 when the
// office isn't there and 4 when it went away meanwhile.
const char *const bridge = R"PY(
import os, stat, sys, time
import uno
from com.sun.star.beans import PropertyValue
from com.sun.star.lang import DisposedException

def value(name, it):
    p = PropertyValue()
    p.Name = name
    p.Value = it
    return p

pipe, wait, mode = sys.argv[1], float(sys.argv[2]), sys.argv[3]
socket = "/tmp/OSL_PIPE_%d_%s" % (os.getuid(), pipe)
desktop = None
until = time.monotonic() + wait
while desktop is None:
    try:
        # Nobody else's socket is talked to, whatever its name.
        found = os.lstat(socket)
        if not stat.S_ISSOCK(found.st_mode) or found.st_uid != os.getuid():
            sys.exit(3)
        local = uno.getComponentContext()
        resolver = local.ServiceManager.createInstanceWithContext("com.sun.star.bridge.UnoUrlResolver", local)
        there = resolver.resolve("uno:pipe,name=%s;urp;StarOffice.ComponentContext" % pipe)
        desktop = there.ServiceManager.createInstanceWithContext("com.sun.star.frame.Desktop", there)
    except SystemExit:
        raise
    except Exception:
        if time.monotonic() >= until:
            sys.exit(3)
        time.sleep(0.05)

def exporter(document):
    kinds = (("com.sun.star.sheet.SpreadsheetDocument", "calc_pdf_Export"),
             ("com.sun.star.presentation.PresentationDocument", "impress_pdf_Export"),
             ("com.sun.star.drawing.DrawingDocument", "draw_pdf_Export"),
             ("com.sun.star.text.WebDocument", "writer_web_pdf_Export"),
             ("com.sun.star.text.GlobalDocument", "writer_globaldocument_pdf_Export"))
    for service, name in kinds:
        if document.supportsService(service):
            return name
    return "writer_pdf_Export"

if mode == "warm":
    # An empty document of each kind is written, read back and made a PDF,
    # so the first real one doesn't wait for its parts of the office.
    kinds = sys.argv[5:]
    if kinds:
        import shutil, tempfile
        work = tempfile.mkdtemp(prefix="warm-", dir=sys.argv[4])
        try:
            for kind in kinds:
                factory, written, extension = kind.split(":")
                try:
                    sample = uno.systemPathToFileUrl(os.path.join(work, "sample." + extension))
                    made = desktop.loadComponentFromURL("private:factory/" + factory, "_blank", 0, (value("Hidden", True),))
                    made.storeToURL(sample, (value("FilterName", written),))
                    made.close(True)
                    read = desktop.loadComponentFromURL(sample, "_blank", 0, (value("Hidden", True), value("ReadOnly", True)))
                    read.storeToURL(uno.systemPathToFileUrl(os.path.join(work, "sample.pdf")), (value("FilterName", exporter(read)),))
                    read.close(True)
                except DisposedException:
                    sys.exit(4)
                except Exception:
                    pass
        finally:
            shutil.rmtree(work, ignore_errors=True)
    sys.exit(0)

source, pdf, sheets = sys.argv[4], sys.argv[5], sys.argv[6] == "1"
document = None
try:
    # Unseen and unchanged, with no macro run and no link followed.
    document = desktop.loadComponentFromURL(uno.systemPathToFileUrl(source), "_blank", 0,
        (value("Hidden", True), value("ReadOnly", True), value("MacroExecutionMode", 0), value("UpdateDocMode", 0)))
    # One that wants a password, or isn't a document, comes back as nothing.
    if document is None:
        sys.exit(2)
    export = exporter(document)
    how = [value("FilterName", export)]
    # A spreadsheet goes one sheet to a page, each named in the outline.
    if sheets and export == "calc_pdf_Export":
        how.append(value("FilterOptions", '{"SinglePageSheets":{"type":"boolean","value":"true"},'
                                          '"ExportBookmarks":{"type":"boolean","value":"true"}}'))
    document.storeToURL(uno.systemPathToFileUrl(pdf), tuple(how))
except SystemExit:
    raise
except DisposedException:
    sys.exit(4)
except Exception:
    sys.exit(2)
finally:
    try:
        if document is not None:
            document.close(True)
    except Exception:
        pass
sys.exit(0 if os.path.getsize(pdf) > 0 else 2)
)PY";

// LibreOffice itself, not the script that starts it: the one kept running
// has to be the process that's ended when the app is.
QString officeBinary() {
    const QString soffice = QStandardPaths::findExecutable("soffice");
    if (soffice.isEmpty())
        return {};
    const QString binary = QFileInfo(QFileInfo(soffice).canonicalFilePath()).absolutePath() + "/soffice.bin";
    return QFileInfo(binary).isExecutable() ? binary : QString();
}

// A process group of its own, ended with whoever started it.
void tied(QProcess *process) {
    process->setStandardOutputFile(QProcess::nullDevice());
    process->setStandardErrorFile(QProcess::nullDevice());
    process->setChildProcessModifier([] {
        ::setpgid(0, 0);
#ifdef __linux__
        ::prctl(PR_SET_PDEATHSIG, SIGKILL);
#endif
    });
}

void endGroup(QProcess *process) {
    const qint64 pid = process->processId();
    if (pid > 0)
        ::kill(-pid_t(pid), SIGKILL);
    process->kill();
}
}

OfficeWarm *OfficeWarm::instance() {
    static QPointer<OfficeWarm> it;
    if (!it)
        it = new OfficeWarm(QCoreApplication::instance());
    return it;
}

OfficeWarm::OfficeWarm(QObject *parent) : QObject(parent) {
    if (QCoreApplication::instance())
        connect(QCoreApplication::instance(), &QCoreApplication::aboutToQuit, this, &OfficeWarm::stop);
}

OfficeWarm::~OfficeWarm() { stop(); }

// One office to a cache: each user has their own, and so does each test.
QString OfficeWarm::pipe() const {
    return "folio-" + QString::fromLatin1(QCryptographicHash::hash(UserDirs::cache().toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
}

QString OfficeWarm::socketPath() const {
    return QStringLiteral("/tmp/OSL_PIPE_%1_%2").arg(::getuid()).arg(pipe());
}

void OfficeWarm::keep(int delay) {
#ifdef __linux__
    if (m_kept)
        return;
    m_kept = true;
    m_failures = 0;
    // After the window is up: the office is for later, the window is for now.
    QTimer::singleShot(delay, this, [this] {
        if (m_kept && !m_office && !m_ready)
            start();
    });
#else
    Q_UNUSED(delay);
#endif
}

bool OfficeWarm::ready() {
    if (m_kept)
        return m_ready;
    // Somebody else's office, if it has left a socket of this user's.
    const QFileInfo socket(socketPath());
    return socket.exists() && !socket.isFile() && !socket.isDir() && socket.ownerId() == ::getuid()
        && !QStandardPaths::findExecutable("python3").isEmpty();
}

QProcess *OfficeWarm::client(const QStringList &request, int wait, QObject *parent) {
    auto *process = new QProcess(parent);
    process->setProgram(QStandardPaths::findExecutable("python3"));
    process->setArguments(QStringList{"-I", "-c", QString::fromLatin1(bridge), pipe(), QString::number(wait)} + request);
    tied(process);
    return process;
}

bool OfficeWarm::begin(const QString &path, bool sheets) {
    if (m_client || !ready() || !OfficeRender::prepare())
        return false;
    // The file as it is now: saved again meanwhile, what's made is dropped.
    const QString target = OfficeRender::cachePath(path);
    const auto out = std::make_shared<QTemporaryDir>(OfficeRender::cacheDir() + "/render-XXXXXX");
    if (!out->isValid())
        return false;
    QProcess *process = client({"convert", path, out->path() + "/preview.pdf", sheets ? "1" : "0"}, 0, this);
    m_client = process;
    m_path = path;
    m_since.start();
    connect(process, &QProcess::finished, this, [this, process, path, target, out](int code, QProcess::ExitStatus status) {
        Result result = Lost;
        if (process->property("givenUp").toBool()) {
            result = Refused;
        } else if (status == QProcess::NormalExit && code == 0) {
            result = Made;
            if (OfficeRender::cachePath(path) == target)
                OfficeRender::keep(out->path(), target);
        } else if (status == QProcess::NormalExit && code == 2) {
            result = Refused;
        }
        done(process, result);
    });
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            done(process, Lost);
    });
    // A document LibreOffice can't get through is given up on, and the
    // office with it: it's started afresh.
    QTimer::singleShot(90 * 1000, process, [process] {
        process->setProperty("givenUp", true);
        endGroup(process);
    });
    process->start();
    return true;
}

void OfficeWarm::done(QProcess *process, Result result) {
    if (process != m_client)
        return;
    const QString path = m_path;
    m_client = nullptr;
    m_path.clear();
    process->deleteLater();
    ended(result != Lost && !process->property("givenUp").toBool());
    emit finished(path, result);
    emit idle();
}

// A document has been through, or not. One the office never answered means
// the office is gone or stuck; an answered one counts towards starting it afresh.
void OfficeWarm::ended(bool answered) {
    if (!m_kept)
        return;
    if (!answered) {
        if (++m_failures < s_tries)
            restart();
        else
            end();
        return;
    }
    m_failures = 0;
    ++m_documents;
    if (m_ready && (m_documents >= s_maxDocuments || megabytes() > s_maxMegabytes))
        restart();
}

int OfficeWarm::megabytes() const {
    if (!m_office || m_office->processId() <= 0)
        return 0;
    QFile status(QStringLiteral("/proc/%1/status").arg(m_office->processId()));
    if (!status.open(QIODevice::ReadOnly))
        return 0;
    for (const QByteArray &line : status.readAll().split('\n'))
        if (line.startsWith("VmRSS:"))
            return int(line.mid(6).trimmed().split(' ').first().toLongLong() / 1024);
    return 0;
}

void OfficeWarm::end() {
    m_ready = false;
    m_starting = false;
    // What was being rendered ends with the office, and is answered as lost.
    if (m_client)
        endGroup(m_client);
    if (m_warming) {
        QProcess *asking = m_warming;
        m_warming = nullptr;
        asking->disconnect(this);
        connect(asking, &QProcess::finished, asking, &QObject::deleteLater);
        endGroup(asking);
        if (asking->state() == QProcess::NotRunning)
            asking->deleteLater();
    }
    if (m_office) {
        QProcess *office = m_office;
        m_office = nullptr;
        office->disconnect(this);
        connect(office, &QProcess::finished, office, &QObject::deleteLater);
        endGroup(office);
        if (office->state() == QProcess::NotRunning)
            office->deleteLater();
        // Ended like that, it leaves its socket behind.
        QFile::remove(socketPath());
    }
}

void OfficeWarm::restart() {
    end();
    if (m_kept)
        start();
}

void OfficeWarm::stop() {
    m_kept = false;
    end();
}

// The office answers, or is started and asked again.
void OfficeWarm::start() {
    if (m_starting || m_failures >= s_tries || QStandardPaths::findExecutable("python3").isEmpty() || officeBinary().isEmpty())
        return;
    m_starting = true;
    m_documents = 0;
    m_firstRuns = 0;
    // Another window's app may be keeping one already.
    if (QFileInfo::exists(socketPath())) {
        QProcess *ask = client({"warm"}, 0, this);
        m_warming = ask;
        const auto answer = [this, ask](bool there) {
            ask->deleteLater();
            // Started afresh, or given up, meanwhile.
            if (ask != m_warming)
                return;
            m_warming = nullptr;
            if (there) {
                m_starting = false;
                m_ready = true;
            } else {
                launch();
            }
        };
        connect(ask, &QProcess::finished, this, [answer](int code, QProcess::ExitStatus status) {
            answer(status == QProcess::NormalExit && code == 0);
        });
        connect(ask, &QProcess::errorOccurred, this, [answer](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart)
                answer(false);
        });
        ask->start();
        return;
    }
    launch();
}

void OfficeWarm::launch() {
    const QString profile = UserDirs::cache() + "/folio-dual/libreoffice-warm";
    QDir().mkpath(UserDirs::cache() + "/folio-dual");
    QFile::setPermissions(UserDirs::cache() + "/folio-dual", QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);

    auto *office = new QProcess(this);
    m_office = office;
    office->setProgram(officeBinary());
    // A profile apart from the owner's, and from the one a document converted
    // the slow way uses: a LibreOffice started on a profile in use hands its
    // work to the one using it, and ends it.
    office->setArguments({"-env:UserInstallation=" + QUrl::fromLocalFile(profile).toString(), "--headless", "--norestore",
                          "--nolockcheck", "--accept=pipe,name=" + pipe() + ";urp;StarOffice.ComponentContext"});
    tied(office);
    connect(office, &QProcess::finished, this, [this, office](int code, QProcess::ExitStatus status) {
        if (office != m_office)
            return;
        office->deleteLater();
        m_office = nullptr;
        m_ready = false;
        // A profile's first run ends by asking to be started again.
        if (status == QProcess::NormalExit && code == 81 && m_kept && ++m_firstRuns <= 2) {
            launch();
            return;
        }
        m_starting = false;
        if (m_kept && ++m_failures < s_tries)
            QTimer::singleShot(1000, this, [this] {
                if (m_kept && !m_office && !m_ready)
                    start();
            });
    });
    connect(office, &QProcess::errorOccurred, this, [this, office](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart || office != m_office)
            return;
        office->deleteLater();
        m_office = nullptr;
        m_starting = false;
        m_failures = s_tries;
    });
    office->start();
    if (m_firstRuns == 0)
        warm(60);
}

// Ready once it has answered, and been through a document of each kind.
void OfficeWarm::warm(int wait) {
    QProcess *first = client({"warm", UserDirs::cache() + "/folio-dual", "scalc:Calc MS Excel 2007 XML:xlsx",
                              "swriter:MS Word 2007 XML:docx", "simpress:Impress MS PowerPoint 2007 XML:pptx"},
                             wait, this);
    m_warming = first;
    const auto answer = [this, first](bool there) {
        first->deleteLater();
        // Started afresh, or given up, meanwhile.
        if (first != m_warming)
            return;
        m_warming = nullptr;
        m_starting = false;
        if (there && m_office) {
            m_ready = true;
        } else if (m_kept) {
            if (++m_failures < s_tries)
                restart();
            else
                end();
        }
    };
    connect(first, &QProcess::finished, this, [answer](int code, QProcess::ExitStatus status) {
        answer(status == QProcess::NormalExit && code == 0);
    });
    connect(first, &QProcess::errorOccurred, this, [answer](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            answer(false);
    });
    // An office that never answers isn't waited on for ever.
    QTimer::singleShot((wait + 30) * 1000, first, [first] { endGroup(first); });
    first->start();
}
