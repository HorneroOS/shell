#pragma once

#include <QDBusContext>
#include <QDBusObjectPath>
#include <QList>
#include <QMap>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

namespace hornero::internal {

using NMConnectionMap = QMap<QString, QVariantMap>;

class NetworkManagerBackend : public QObject, protected QDBusContext {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(bool wifiEnabled READ wifiEnabled NOTIFY wifiEnabledChanged)
    Q_PROPERTY(bool scanning READ scanning NOTIFY scanningChanged)
    Q_PROPERTY(QStringList savedConnections READ savedConnections NOTIFY savedConnectionsChanged)
    Q_PROPERTY(QStringList savedConnectionSsids READ savedConnectionSsids NOTIFY savedConnectionSsidsChanged)
    Q_PROPERTY(QVariantList networks READ networks NOTIFY networksChanged)
    Q_PROPERTY(QVariantList ethernetDevices READ ethernetDevices NOTIFY ethernetDevicesChanged)

public:
    explicit NetworkManagerBackend(QObject* parent = nullptr);

    [[nodiscard]] bool available() const { return m_available; }
    [[nodiscard]] bool wifiEnabled() const { return m_wifiEnabled; }
    [[nodiscard]] bool scanning() const { return m_scanning; }
    [[nodiscard]] QStringList savedConnections() const { return m_savedConnections; }
    [[nodiscard]] QStringList savedConnectionSsids() const { return m_savedConnectionSsids; }
    [[nodiscard]] QVariantList networks() const { return m_networks; }
    [[nodiscard]] QVariantList ethernetDevices() const { return m_ethernetDevices; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void loadSavedConnections();
    Q_INVOKABLE bool hasSavedProfile(const QString& ssid) const;
    Q_INVOKABLE void setWifiEnabled(bool enabled);
    Q_INVOKABLE void rescanWifi();
    Q_INVOKABLE void connectToNetwork(const QString& ssid, const QString& password, const QString& bssid);
    Q_INVOKABLE void disconnectWifi();
    Q_INVOKABLE void forgetNetwork(const QString& ssid);
    Q_INVOKABLE void connectEthernet(const QString& connectionName, const QString& interfaceName);
    Q_INVOKABLE void disconnectEthernet(const QString& connectionName, const QString& interfaceName);
    Q_INVOKABLE QVariantMap getDeviceDetails(const QString& interfaceName, bool isEthernet) const;

    // Pure helpers (unit-tested in tests/internal/).
    static QString cidrToSubnetMask(int prefix);
    static QString ipv4UintToString(quint32 rawAddr);
    static QString formatSecurityFlags(quint32 flags, quint32 wpaFlags, quint32 rsnFlags);
    static bool isNoSecretsDeviceReason(quint32 newState, quint32 reason);
    static bool isNoSecretsActiveConnReason(quint32 state, quint32 reason);
    static QString extractSsidFromSettings(const NMConnectionMap& settings);
    static NMConnectionMap buildWifiConnectionMap(
        const QString& ssid, const QString& password, const QString& bssid, bool saeOnly = false);
    static NMConnectionMap buildEthernetConnectionMap(
        const QString& connectionName, const QString& interfaceName);
    static QList<QDBusObjectPath> demarshalObjectPathList(const QVariant& value);

    // Pending-attempt state transitions (exposed for unit tests).
    quint64 beginPendingConnection(const QString& ssid, const QString& devicePath);
    bool handleActivationReplySuccess(quint64 requestId, const QString& activeConnPath);
    bool handleActivationReplyError(
        quint64 requestId, const QString& ssid, const QString& errorName, const QString& errorMessage);
    [[nodiscard]] QString pendingSsid() const { return m_pendingSsid; }
    [[nodiscard]] QString pendingActiveConnPath() const { return m_pendingActiveConnPath; }

signals:
    void availableChanged();
    void wifiEnabledChanged();
    void scanningChanged();
    void savedConnectionsChanged();
    void savedConnectionSsidsChanged();
    void networksChanged();
    void ethernetDevicesChanged();
    void connectionCompleted(const QString& ssid, bool success, bool needsPassword, const QString& error);
    void ethernetActionCompleted(bool success);

private slots:
    void handlePropertiesChanged(const QString& interfaceName, const QVariantMap& changed, const QStringList& invalidated);
    void handleDeviceStateChanged(quint32 newState, quint32 oldState, quint32 reason);
    void handleActiveConnectionStateChanged(quint32 state, quint32 reason);
    void scheduleRefresh();

private:
    void refreshState();
    void updateWifiEnabled(bool value);
    void updateScanning(bool value);
    QString findWifiDevicePath() const;
    QString findDevicePathByInterface(const QString& interfaceName, quint32 deviceType) const;
    QString findAccessPointPath(const QString& devicePath, const QString& ssid, const QString& bssid, bool* saeOnly = nullptr) const;
    QVariantMap readIp4Config(const QString& ip4Path) const;
    QStringList findSavedConnectionPathsBySsid(const QString& ssid) const;
    bool isSecretsErrorMessage(const QString& errorName, const QString& errorMessage) const;

    bool m_available = false;
    bool m_wifiEnabled = true;
    bool m_scanning = false;
    QStringList m_savedConnections;
    QStringList m_savedConnectionSsids;
    QVariantList m_networks;
    QVariantList m_ethernetDevices;

    quint64 m_pendingRequestId = 0;
    QString m_pendingSsid;
    QString m_pendingDevicePath;
    QString m_pendingActiveConnPath;

    QTimer m_refreshTimer;
    QTimer m_scanStopTimer;
    QTimer m_pendingTimeoutTimer;
};

} // namespace hornero::internal

Q_DECLARE_METATYPE(hornero::internal::NMConnectionMap)
