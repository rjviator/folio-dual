#include "quicklookitem.h"

#include <QGuiApplication>
#include <QQuickWindow>

#ifdef __APPLE__
// quicklook_mac.mm
void *folioMacLookCreate(quintptr window);
void folioMacLookSet(void *view, const QString &path);
void folioMacLookPlace(void *view, const QRectF &rect, bool visible);
void folioMacLookDestroy(void *view);
#endif

QuickLookItem::QuickLookItem(QQuickItem *parent) : QQuickItem(parent) {}

QuickLookItem::~QuickLookItem() { drop(); }

bool QuickLookItem::available() {
#ifdef __APPLE__
    return QGuiApplication::platformName() == QLatin1String("cocoa");
#else
    return false;
#endif
}

void QuickLookItem::setPath(const QString &path) {
    if (path == m_path)
        return;
    m_path = path;
    emit pathChanged();
    sync();
}

void QuickLookItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) {
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    sync();
}

void QuickLookItem::itemChange(ItemChange change, const ItemChangeData &value) {
    QQuickItem::itemChange(change, value);
    if (change == ItemSceneChange)
        drop(); // The view belongs to the window it was made in.
    if (change == ItemSceneChange || change == ItemVisibleHasChanged)
        sync();
}

void QuickLookItem::drop() {
#ifdef __APPLE__
    if (m_view)
        folioMacLookDestroy(m_view);
#endif
    m_view = nullptr;
    m_home = nullptr;
    m_shown.clear();
    disconnect(m_frames);
}

void QuickLookItem::sync() {
#ifdef __APPLE__
    if (!available())
        return;
    QQuickWindow *here = window();
    const QRectF rect = here ? mapRectToScene(boundingRect()) : QRectF();
    const bool visible = here && isVisible() && !m_path.isEmpty() && rect.width() >= 1 && rect.height() >= 1;
    if (!m_view) {
        if (!visible)
            return;
        m_view = folioMacLookCreate(quintptr(here->winId()));
        if (!m_view)
            return;
        m_home = here;
        // Whatever moves the item (a divider dragged, the window resized)
        // draws a frame: the view is put where the item is after each.
        m_frames = connect(here, &QQuickWindow::frameSwapped, this, &QuickLookItem::sync);
    }
    if (visible && m_shown != m_path) {
        m_shown = m_path;
        folioMacLookSet(m_view, m_path);
    }
    folioMacLookPlace(m_view, rect, visible);
#endif
}
