#pragma once

#include <QQuickItem>

// A place in a window where, on a Mac, Apple's own Quick Look view shows a
// file: every page of a document and every sheet of a spreadsheet, with the
// sheets as tabs, as Finder's preview column shows them. The view is the
// Mac's own, laid over the window where this item is; anywhere else, and
// with no real screen, the item shows nothing.
class QuickLookItem : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)

public:
    explicit QuickLookItem(QQuickItem *parent = nullptr);
    ~QuickLookItem() override;

    QString path() const { return m_path; }
    void setPath(const QString &path);

    // Whether there's a Quick Look view to be had here at all.
    static bool available();

signals:
    void pathChanged();

protected:
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private:
    void sync();
    void drop();

    QString m_path;
    QString m_shown;
    void *m_view = nullptr;
    QQuickWindow *m_home = nullptr;
    QMetaObject::Connection m_frames;
};
