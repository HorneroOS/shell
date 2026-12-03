#pragma once

#include <QtDBus/qdbusunixfiledescriptor.h>
#include <qobject.h>
#include <qqmlintegration.h>
#include <qtimer.h>

namespace hornero::internal {

class LogindManager : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool blockIdleSleep READ blockIdleSleep WRITE setBlockIdleSleep NOTIFY blockIdleSleepChanged)

public:
    explicit LogindManager(QObject* parent = nullptr);
    ~LogindManager() override;

    [[nodiscard]] bool blockIdleSleep() const { return m_blockIdleSleep; }
    void setBlockIdleSleep(bool active);

    Q_INVOKABLE void releaseSleepInhibitor();

signals:
    void aboutToSleep();
    void resumed();
    void lockRequested();
    void unlockRequested();
    void blockIdleSleepChanged();

private slots:
    void handlePrepareForSleep(bool sleep);
    void handleLockRequested();
    void handleUnlockRequested();

private:
    void acquireSleepInhibitor();
    void acquireIdleSleepBlockInhibitor();
    void releaseIdleSleepBlockInhibitor();

    bool m_blockIdleSleep = false;
    QDBusUnixFileDescriptor m_sleepInhibitor;
    QDBusUnixFileDescriptor m_idleSleepBlockInhibitor;
    QTimer m_inhibitReleaseTimer;
};

} // namespace hornero::internal
