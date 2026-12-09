#include "networkmanagerbackend.hpp"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusError>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QDBusVariant>
#include <QSet>
#include <QUuid>
#include <QtEndian>
#include <algorithm>

namespace hornero::internal {

namespace {

constexpr const char* NM_SERVICE = "org.freedesktop.NetworkManager";
constexpr const char* NM_PATH = "/org/freedesktop/NetworkManager";
constexpr const char* NM_IFACE = "org.freedesktop.NetworkManager";
constexpr const char* NM_SETTINGS_PATH = "/org/freedesktop/NetworkManager/Settings";
constexpr const char* NM_SETTINGS_IFACE = "org.freedesktop.NetworkManager.Settings";
constexpr const char* NM_CONNECTION_IFACE = "org.freedesktop.NetworkManager.Settings.Connection";
constexpr const char* NM_ACTIVE_CONN_IFACE = "org.freedesktop.NetworkManager.Connection.Active";
constexpr const char* NM_DEVICE_IFACE = "org.freedesktop.NetworkManager.Device";
constexpr const char* NM_WIRED_IFACE = "org.freedesktop.NetworkManager.Device.Wired";
constexpr const char* NM_WIRELESS_IFACE = "org.freedesktop.NetworkManager.Device.Wireless";
constexpr const char* NM_AP_IFACE = "org.freedesktop.NetworkManager.AccessPoint";
constexpr const char* NM_IP4_IFACE = "org.freedesktop.NetworkManager.IP4Config";
constexpr const char* DBUS_PROPS_IFACE = "org.freedesktop.DBus.Properties";

constexpr quint32 NM_DEVICE_TYPE_ETHERNET = 1;
constexpr quint32 NM_DEVICE_TYPE_WIFI = 2;

constexpr quint32 NM_DEVICE_STATE_ACTIVATED = 100;
constexpr quint32 NM_DEVICE_STATE_FAILED = 120;
constexpr quint32 NM_DEVICE_STATE_REASON_NO_SECRETS = 7;

constexpr quint32 NM_ACTIVE_STATE_ACTIVATED = 2;
constexpr quint32 NM_ACTIVE_STATE_DEACTIVATED = 4;
// NMActiveConnectionStateReason: 9 = NM_ACTIVE_CONNECTION_STATE_REASON_NO_SECRETS.
constexpr quint32 NM_ACTIVE_REASON_NO_SECRETS = 9;

constexpr quint32 NM_AP_FLAGS_PRIVACY = 0x1;
constexpr quint32 NM_AP_SEC_KEY_MGMT_PSK = 0x100;
constexpr quint32 NM_AP_SEC_KEY_MGMT_802_1X = 0x200;
constexpr quint32 NM_AP_SEC_KEY_MGMT_SAE = 0x400;
constexpr quint32 NM_AP_SEC_KEY_MGMT_OWE = 0x800;

void ensureMetaTypesRegistered() {
    static const bool registered = []() {
        qDBusRegisterMetaType<NMConnectionMap>();
        return true;
    }();
    Q_UNUSED(registered);
}

QVariant readDbusProperty(
    const QDBusConnection& bus, const QString& path, const QString& iface, const QString& prop) {
    if (path.isEmpty() || path == QLatin1String("/"))
        return {};
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QLatin1String(NM_SERVICE), path, QLatin1String(DBUS_PROPS_IFACE), QStringLiteral("Get"));
    msg << iface << prop;
    const QDBusReply<QVariant> reply = bus.call(msg);
    if (!reply.isValid())
        return {};
    QVariant v = reply.value();
    if (v.userType() == qMetaTypeId<QDBusVariant>())
        return v.value<QDBusVariant>().variant();
    return v;
}

QVariantMap readAllDbusProperties(const QDBusConnection& bus, const QString& path, const QString& iface) {
    if (path.isEmpty() || path == QLatin1String("/"))
        return {};
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QLatin1String(NM_SERVICE), path, QLatin1String(DBUS_PROPS_IFACE), QStringLiteral("GetAll"));
    msg << iface;
    const QDBusReply<QVariantMap> reply = bus.call(msg);
    if (!reply.isValid())
        return {};
    return reply.value();
}

QList<QVariantMap> demarshalMapList(const QVariant& value) {
    QList<QVariantMap> out;
    if (value.canConvert<QDBusArgument>()) {
        const auto arg = value.value<QDBusArgument>();
        arg.beginArray();
        while (!arg.atEnd()) {
            QVariantMap m;
            arg >> m;
            out.append(m);
        }
        arg.endArray();
    }
    return out;
}

NMConnectionMap readConnectionSettings(const QDBusConnection& bus, const QString& connPath) {
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QLatin1String(NM_SERVICE), connPath, QLatin1String(NM_CONNECTION_IFACE), QStringLiteral("GetSettings"));
    const QDBusMessage reply = bus.call(msg);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty())
        return {};
    const QVariant first = reply.arguments().constFirst();
    if (first.canConvert<QDBusArgument>()) {
        NMConnectionMap map;
        first.value<QDBusArgument>() >> map;
        return map;
    }
    return first.value<NMConnectionMap>();
}

QString deviceStateName(quint32 state) {
    switch (state) {
    case 10: return QStringLiteral("unmanaged");
    case 20: return QStringLiteral("unavailable");
    case 30: return QStringLiteral("disconnected");
    case 40: return QStringLiteral("prepare");
    case 50: return QStringLiteral("config");
    case 60: return QStringLiteral("need-auth");
    case 70: return QStringLiteral("ip-config");
    case 80: return QStringLiteral("ip-check");
    case 90: return QStringLiteral("secondaries");
    case 100: return QStringLiteral("activated");
    case 110: return QStringLiteral("deactivating");
    case 120: return QStringLiteral("failed");
    default: return QStringLiteral("unknown");
    }
}

} // namespace

NetworkManagerBackend::NetworkManagerBackend(QObject* parent)
    : QObject(parent) {
    ensureMetaTypesRegistered();

    m_refreshTimer.setSingleShot(true);
    m_refreshTimer.setInterval(120);
    connect(&m_refreshTimer, &QTimer::timeout, this, &NetworkManagerBackend::refreshState);

    m_scanStopTimer.setSingleShot(true);
    m_scanStopTimer.setInterval(10000);
    connect(&m_scanStopTimer, &QTimer::timeout, this, [this]() { updateScanning(false); });

    m_pendingTimeoutTimer.setSingleShot(true);
    m_pendingTimeoutTimer.setInterval(30000);
    connect(&m_pendingTimeoutTimer, &QTimer::timeout, this, [this]() {
        if (!m_pendingSsid.isEmpty()) {
            const QString ssid = m_pendingSsid;
            m_pendingSsid.clear();
            m_pendingDevicePath.clear();
            m_pendingActiveConnPath.clear();
            emit connectionCompleted(ssid, false, false, QStringLiteral("Connection attempt timed out"));
        }
    });

    auto bus = QDBusConnection::systemBus();
    if (!bus.isConnected())
        return;

    const QDBusConnectionInterface* iface = bus.interface();
    if (!iface || !iface->isServiceRegistered(QLatin1String(NM_SERVICE)))
        return;

    m_available = true;

    bus.connect(QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(DBUS_PROPS_IFACE),
        QStringLiteral("PropertiesChanged"), this,
        SLOT(handlePropertiesChanged(QString, QVariantMap, QStringList)));
    bus.connect(QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE),
        QStringLiteral("DeviceAdded"), this, SLOT(scheduleRefresh()));
    bus.connect(QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE),
        QStringLiteral("DeviceRemoved"), this, SLOT(scheduleRefresh()));
    bus.connect(QLatin1String(NM_SERVICE), QLatin1String(NM_SETTINGS_PATH), QLatin1String(NM_SETTINGS_IFACE),
        QStringLiteral("NewConnection"), this, SLOT(scheduleRefresh()));
    bus.connect(QLatin1String(NM_SERVICE), QLatin1String(NM_SETTINGS_PATH), QLatin1String(NM_SETTINGS_IFACE),
        QStringLiteral("ConnectionRemoved"), this, SLOT(scheduleRefresh()));
    bus.connect(QLatin1String(NM_SERVICE), QString(), QLatin1String(NM_WIRELESS_IFACE),
        QStringLiteral("AccessPointAdded"), this, SLOT(scheduleRefresh()));
    bus.connect(QLatin1String(NM_SERVICE), QString(), QLatin1String(NM_WIRELESS_IFACE),
        QStringLiteral("AccessPointRemoved"), this, SLOT(scheduleRefresh()));
    bus.connect(QLatin1String(NM_SERVICE), QString(), QLatin1String(NM_DEVICE_IFACE),
        QStringLiteral("StateChanged"), this, SLOT(handleDeviceStateChanged(uint, uint, uint)));
    bus.connect(QLatin1String(NM_SERVICE), QString(), QLatin1String(NM_ACTIVE_CONN_IFACE),
        QStringLiteral("StateChanged"), this, SLOT(handleActiveConnectionStateChanged(uint, uint)));

    refreshState();
}

void NetworkManagerBackend::refresh() {
    refreshState();
}

void NetworkManagerBackend::scheduleRefresh() {
    if (m_available && !m_refreshTimer.isActive())
        m_refreshTimer.start();
}

void NetworkManagerBackend::updateWifiEnabled(bool value) {
    if (m_wifiEnabled != value) {
        m_wifiEnabled = value;
        emit wifiEnabledChanged();
    }
}

void NetworkManagerBackend::updateScanning(bool value) {
    if (m_scanning != value) {
        m_scanning = value;
        emit scanningChanged();
    }
}

void NetworkManagerBackend::handlePropertiesChanged(
    const QString& interfaceName, const QVariantMap& changed, const QStringList& invalidated) {
    Q_UNUSED(invalidated);
    if (interfaceName == QLatin1String(NM_IFACE)) {
        if (changed.contains(QStringLiteral("WirelessEnabled")))
            updateWifiEnabled(changed.value(QStringLiteral("WirelessEnabled")).toBool());
        scheduleRefresh();
    }
}

void NetworkManagerBackend::handleDeviceStateChanged(quint32 newState, quint32 oldState, quint32 reason) {
    Q_UNUSED(oldState);
    const QString sigPath = calledFromDBus() ? message().path() : QString();
    if (!m_pendingSsid.isEmpty() && (m_pendingDevicePath.isEmpty() || sigPath == m_pendingDevicePath)) {
        if (newState == NM_DEVICE_STATE_ACTIVATED) {
            const QString ssid = m_pendingSsid;
            m_pendingTimeoutTimer.stop();
            m_pendingSsid.clear();
            m_pendingDevicePath.clear();
            m_pendingActiveConnPath.clear();
            emit connectionCompleted(ssid, true, false, QString());
        } else if (isNoSecretsDeviceReason(newState, reason)) {
            const QString ssid = m_pendingSsid;
            m_pendingTimeoutTimer.stop();
            m_pendingSsid.clear();
            m_pendingDevicePath.clear();
            m_pendingActiveConnPath.clear();
            emit connectionCompleted(ssid, false, true, QStringLiteral("Authentication secrets required"));
        } else if (newState == NM_DEVICE_STATE_FAILED) {
            const QString ssid = m_pendingSsid;
            m_pendingTimeoutTimer.stop();
            m_pendingSsid.clear();
            m_pendingDevicePath.clear();
            m_pendingActiveConnPath.clear();
            emit connectionCompleted(ssid, false, false, QStringLiteral("Failed to connect (reason %1)").arg(reason));
        }
    }
    scheduleRefresh();
}

void NetworkManagerBackend::handleActiveConnectionStateChanged(quint32 state, quint32 reason) {
    const QString sigPath = calledFromDBus() ? message().path() : QString();
    if (!m_pendingSsid.isEmpty() &&
        (m_pendingActiveConnPath.isEmpty() || sigPath == m_pendingActiveConnPath)) {
        if (state == NM_ACTIVE_STATE_ACTIVATED) {
            const QString ssid = m_pendingSsid;
            m_pendingTimeoutTimer.stop();
            m_pendingSsid.clear();
            m_pendingDevicePath.clear();
            m_pendingActiveConnPath.clear();
            emit connectionCompleted(ssid, true, false, QString());
        } else if (state == NM_ACTIVE_STATE_DEACTIVATED) {
            const bool needsPwd = isNoSecretsActiveConnReason(state, reason);
            const QString ssid = m_pendingSsid;
            m_pendingTimeoutTimer.stop();
            m_pendingSsid.clear();
            m_pendingDevicePath.clear();
            m_pendingActiveConnPath.clear();
            emit connectionCompleted(ssid, false, needsPwd,
                needsPwd ? QStringLiteral("Authentication secrets required")
                         : QStringLiteral("Connection deactivated (reason %1)").arg(reason));
        }
    }
    scheduleRefresh();
}

void NetworkManagerBackend::refreshState() {
    auto bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        if (m_available) {
            m_available = false;
            emit availableChanged();
        }
        return;
    }

    const QDBusConnectionInterface* iface = bus.interface();
    const bool reg = iface && iface->isServiceRegistered(QLatin1String(NM_SERVICE));
    if (m_available != reg) {
        m_available = reg;
        emit availableChanged();
    }
    if (!m_available)
        return;

    const QVariantMap nmProps = readAllDbusProperties(bus, QLatin1String(NM_PATH), QLatin1String(NM_IFACE));
    if (nmProps.contains(QStringLiteral("WirelessEnabled")))
        updateWifiEnabled(nmProps.value(QStringLiteral("WirelessEnabled")).toBool());

    loadSavedConnections();

    QDBusInterface nmIface(QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE), bus);
    const QDBusReply<QList<QDBusObjectPath>> devReply = nmIface.call(QStringLiteral("GetDevices"));
    if (!devReply.isValid())
        return;

    QVariantList ethList;
    QMap<QString, QVariantMap> bestApBySsid;

    for (const QDBusObjectPath& devPathObj : devReply.value()) {
        const QString devPath = devPathObj.path();
        const QVariantMap devProps = readAllDbusProperties(bus, devPath, QLatin1String(NM_DEVICE_IFACE));
        const quint32 devType = devProps.value(QStringLiteral("DeviceType")).toUInt();
        const QString ifaceName = devProps.value(QStringLiteral("Interface")).toString();
        const quint32 state = devProps.value(QStringLiteral("State")).toUInt();
        const bool connected = (state == NM_DEVICE_STATE_ACTIVATED);
        const QString activeConnPath =
            devProps.value(QStringLiteral("ActiveConnection")).value<QDBusObjectPath>().path();

        QString activeConnId;
        if (!activeConnPath.isEmpty() && activeConnPath != QLatin1String("/"))
            activeConnId = readDbusProperty(bus, activeConnPath, QLatin1String(NM_ACTIVE_CONN_IFACE),
                QStringLiteral("Id")).toString();

        if (devType == NM_DEVICE_TYPE_ETHERNET) {
            const QVariantMap wiredProps = readAllDbusProperties(bus, devPath, QLatin1String(NM_WIRED_IFACE));
            const quint32 speed = wiredProps.value(QStringLiteral("Speed")).toUInt();
            const QString hwAddr = wiredProps.value(QStringLiteral("HwAddress")).toString();
            const bool carrier = wiredProps.value(QStringLiteral("Carrier")).toBool();

            const QString ip4Path = devProps.value(QStringLiteral("Ip4Config")).value<QDBusObjectPath>().path();
            const QVariantMap ip4 = connected ? readIp4Config(ip4Path) : QVariantMap{};

            QVariantMap eth;
            eth.insert(QStringLiteral("interface"), ifaceName);
            eth.insert(QStringLiteral("type"), QStringLiteral("ethernet"));
            eth.insert(QStringLiteral("state"), deviceStateName(state));
            eth.insert(QStringLiteral("connection"), activeConnId);
            eth.insert(QStringLiteral("connected"), connected);
            eth.insert(QStringLiteral("ipAddress"), ip4.value(QStringLiteral("ipAddress")).toString());
            eth.insert(QStringLiteral("gateway"), ip4.value(QStringLiteral("gateway")).toString());
            eth.insert(QStringLiteral("dns"), ip4.value(QStringLiteral("dns")).toStringList());
            eth.insert(QStringLiteral("subnet"), ip4.value(QStringLiteral("subnet")).toString());
            eth.insert(QStringLiteral("macAddress"),
                hwAddr.isEmpty() ? devProps.value(QStringLiteral("HwAddress")).toString() : hwAddr);
            eth.insert(QStringLiteral("speed"), speed > 0 ? QStringLiteral("%1 Mb/s").arg(speed) : QString());
            eth.insert(QStringLiteral("hasLink"), carrier);
            ethList.append(eth);
        } else if (devType == NM_DEVICE_TYPE_WIFI) {
            const QVariantMap wirelessProps = readAllDbusProperties(bus, devPath, QLatin1String(NM_WIRELESS_IFACE));
            const QString activeApPath =
                wirelessProps.value(QStringLiteral("ActiveAccessPoint")).value<QDBusObjectPath>().path();

            QDBusInterface wifiIface(QLatin1String(NM_SERVICE), devPath, QLatin1String(NM_WIRELESS_IFACE), bus);
            const QDBusReply<QList<QDBusObjectPath>> apReply = wifiIface.call(QStringLiteral("GetAccessPoints"));
            if (!apReply.isValid())
                continue;

            for (const QDBusObjectPath& apPathObj : apReply.value()) {
                const QString apPath = apPathObj.path();
                const QVariantMap apProps = readAllDbusProperties(bus, apPath, QLatin1String(NM_AP_IFACE));
                const QByteArray rawSsid = apProps.value(QStringLiteral("Ssid")).toByteArray();
                const QString ssid = QString::fromUtf8(rawSsid).trimmed();
                if (ssid.isEmpty())
                    continue;

                const QString bssid = apProps.value(QStringLiteral("HwAddress")).toString();
                const int strength = apProps.value(QStringLiteral("Strength")).toInt();
                const int frequency = apProps.value(QStringLiteral("Frequency")).toInt();
                const quint32 flags = apProps.value(QStringLiteral("Flags")).toUInt();
                const quint32 wpaFlags = apProps.value(QStringLiteral("WpaFlags")).toUInt();
                const quint32 rsnFlags = apProps.value(QStringLiteral("RsnFlags")).toUInt();
                const bool active = connected && !activeApPath.isEmpty() && apPath == activeApPath;
                const QString security = formatSecurityFlags(flags, wpaFlags, rsnFlags);

                QVariantMap net;
                net.insert(QStringLiteral("ssid"), ssid);
                net.insert(QStringLiteral("bssid"), bssid);
                net.insert(QStringLiteral("strength"), strength);
                net.insert(QStringLiteral("frequency"), frequency);
                net.insert(QStringLiteral("active"), active);
                net.insert(QStringLiteral("security"), security);
                net.insert(QStringLiteral("known"), hasSavedProfile(ssid));

                if (!bestApBySsid.contains(ssid)) {
                    bestApBySsid.insert(ssid, net);
                } else {
                    const QVariantMap existing = bestApBySsid.value(ssid);
                    const bool existingActive = existing.value(QStringLiteral("active")).toBool();
                    const int existingStrength = existing.value(QStringLiteral("strength")).toInt();
                    if ((active && !existingActive) || (!existingActive && strength > existingStrength))
                        bestApBySsid.insert(ssid, net);
                }
            }
        }
    }

    QVariantList wifiList;
    wifiList.reserve(bestApBySsid.size());
    for (auto it = bestApBySsid.cbegin(); it != bestApBySsid.cend(); ++it)
        wifiList.append(it.value());

    if (m_ethernetDevices != ethList) {
        m_ethernetDevices = ethList;
        emit ethernetDevicesChanged();
    }
    if (m_networks != wifiList) {
        m_networks = wifiList;
        emit networksChanged();
    }
}

void NetworkManagerBackend::loadSavedConnections() {
    auto bus = QDBusConnection::systemBus();
    if (!m_available || !bus.isConnected())
        return;

    QDBusInterface settingsIface(
        QLatin1String(NM_SERVICE), QLatin1String(NM_SETTINGS_PATH), QLatin1String(NM_SETTINGS_IFACE), bus);
    const QDBusReply<QList<QDBusObjectPath>> reply = settingsIface.call(QStringLiteral("ListConnections"));
    if (!reply.isValid())
        return;

    QStringList names;
    QStringList ssids;
    QSet<QString> seenSsids;

    for (const QDBusObjectPath& connObj : reply.value()) {
        const NMConnectionMap settings = readConnectionSettings(bus, connObj.path());
        const QVariantMap conn = settings.value(QStringLiteral("connection"));
        const QString id = conn.value(QStringLiteral("id")).toString();
        const QString type = conn.value(QStringLiteral("type")).toString();
        if (!id.isEmpty())
            names.append(id);

        if (type == QLatin1String("802-11-wireless")) {
            QString ssid = extractSsidFromSettings(settings);
            if (ssid.isEmpty())
                ssid = id;
            if (!ssid.isEmpty() && !seenSsids.contains(ssid)) {
                seenSsids.insert(ssid);
                ssids.append(ssid);
            }
        }
    }

    names.sort(Qt::CaseInsensitive);
    ssids.sort(Qt::CaseInsensitive);

    if (m_savedConnections != names) {
        m_savedConnections = names;
        emit savedConnectionsChanged();
    }
    if (m_savedConnectionSsids != ssids) {
        m_savedConnectionSsids = ssids;
        emit savedConnectionSsidsChanged();
    }
}

bool NetworkManagerBackend::hasSavedProfile(const QString& ssid) const {
    const QString target = ssid.trimmed().toLower();
    if (target.isEmpty())
        return false;
    for (const QString& s : m_savedConnectionSsids) {
        if (s.trimmed().toLower() == target)
            return true;
    }
    for (const QString& c : m_savedConnections) {
        if (c.trimmed().toLower() == target)
            return true;
    }
    return false;
}

void NetworkManagerBackend::setWifiEnabled(bool enabled) {
    auto bus = QDBusConnection::systemBus();
    if (!m_available || !bus.isConnected())
        return;

    QDBusMessage msg = QDBusMessage::createMethodCall(
        QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(DBUS_PROPS_IFACE), QStringLiteral("Set"));
    msg << QLatin1String(NM_IFACE) << QStringLiteral("WirelessEnabled")
        << QVariant::fromValue(QDBusVariant(enabled));
    const QDBusPendingCall call = bus.asyncCall(msg);
    auto* watcher = new QDBusPendingCallWatcher(call, this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, enabled](QDBusPendingCallWatcher* w) {
        const QDBusPendingReply<void> reply = *w;
        w->deleteLater();
        if (!reply.isError())
            updateWifiEnabled(enabled);
        scheduleRefresh();
    });
}

void NetworkManagerBackend::rescanWifi() {
    auto bus = QDBusConnection::systemBus();
    if (!m_available || !bus.isConnected())
        return;

    QDBusInterface nmIface(QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE), bus);
    const QDBusReply<QList<QDBusObjectPath>> devReply = nmIface.call(QStringLiteral("GetDevices"));
    if (!devReply.isValid())
        return;

    bool triggered = false;
    for (const QDBusObjectPath& devPathObj : devReply.value()) {
        const QString devPath = devPathObj.path();
        const quint32 devType =
            readDbusProperty(bus, devPath, QLatin1String(NM_DEVICE_IFACE), QStringLiteral("DeviceType")).toUInt();
        if (devType != NM_DEVICE_TYPE_WIFI)
            continue;

        QDBusMessage msg = QDBusMessage::createMethodCall(
            QLatin1String(NM_SERVICE), devPath, QLatin1String(NM_WIRELESS_IFACE), QStringLiteral("RequestScan"));
        msg << QVariantMap{};
        const QDBusPendingCall call = bus.asyncCall(msg);
        auto* watcher = new QDBusPendingCallWatcher(call, this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher* w) {
            w->deleteLater();
            scheduleRefresh();
        });
        triggered = true;
    }

    if (triggered) {
        updateScanning(true);
        m_scanStopTimer.start();
    }
}

QList<QDBusObjectPath> NetworkManagerBackend::demarshalObjectPathList(const QVariant& value) {
    if (value.canConvert<QDBusArgument>()) {
        QList<QDBusObjectPath> out;
        const auto arg = value.value<QDBusArgument>();
        arg.beginArray();
        while (!arg.atEnd()) {
            QDBusObjectPath path;
            arg >> path;
            out.append(path);
        }
        arg.endArray();
        return out;
    }
    return value.value<QList<QDBusObjectPath>>();
}

quint64 NetworkManagerBackend::beginPendingConnection(const QString& ssid, const QString& devicePath) {
    ++m_pendingRequestId;
    m_pendingSsid = ssid;
    m_pendingDevicePath = devicePath;
    m_pendingActiveConnPath.clear();
    m_pendingTimeoutTimer.start();
    return m_pendingRequestId;
}

bool NetworkManagerBackend::handleActivationReplySuccess(quint64 requestId, const QString& activeConnPath) {
    if (requestId == 0 || m_pendingRequestId != requestId || m_pendingSsid.isEmpty())
        return false;
    m_pendingActiveConnPath = activeConnPath;
    scheduleRefresh();
    return true;
}

bool NetworkManagerBackend::handleActivationReplyError(
    quint64 requestId, const QString& ssid, const QString& errorName, const QString& errorMessage) {
    if (requestId == 0 || m_pendingRequestId != requestId || m_pendingSsid != ssid)
        return false;
    const bool needsPwd = isSecretsErrorMessage(errorName, errorMessage);
    m_pendingTimeoutTimer.stop();
    m_pendingSsid.clear();
    m_pendingDevicePath.clear();
    m_pendingActiveConnPath.clear();
    emit connectionCompleted(ssid, false, needsPwd, errorMessage);
    return true;
}

void NetworkManagerBackend::connectToNetwork(const QString& ssid, const QString& password, const QString& bssid) {
    const QString trimmedSsid = ssid.trimmed();
    if (trimmedSsid.isEmpty())
        return;

    auto bus = QDBusConnection::systemBus();
    if (!m_available || !bus.isConnected()) {
        emit connectionCompleted(trimmedSsid, false, false, QStringLiteral("NetworkManager unavailable"));
        return;
    }

    const QString wifiDevicePath = findWifiDevicePath();
    if (wifiDevicePath.isEmpty()) {
        emit connectionCompleted(trimmedSsid, false, false, QStringLiteral("No Wi-Fi device found"));
        return;
    }

    bool saeOnly = false;
    const QString apPath = findAccessPointPath(wifiDevicePath, trimmedSsid, bssid, &saeOnly);
    const QString specificObject = apPath.isEmpty() ? QStringLiteral("/") : apPath;

    const quint64 requestId = beginPendingConnection(trimmedSsid, wifiDevicePath);

    const QStringList existingPaths = findSavedConnectionPathsBySsid(trimmedSsid);

    if (password.isEmpty() && !existingPaths.isEmpty()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE),
            QStringLiteral("ActivateConnection"));
        msg << QVariant::fromValue(QDBusObjectPath(existingPaths.first()))
            << QVariant::fromValue(QDBusObjectPath(wifiDevicePath))
            << QVariant::fromValue(QDBusObjectPath(specificObject));
        const QDBusPendingCall call = bus.asyncCall(msg);
        auto* watcher = new QDBusPendingCallWatcher(call, this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, requestId, trimmedSsid](QDBusPendingCallWatcher* w) {
                const QDBusPendingReply<QDBusObjectPath> reply = *w;
                w->deleteLater();
                if (reply.isError()) {
                    const QDBusError err = reply.error();
                    handleActivationReplyError(requestId, trimmedSsid, err.name(), err.message());
                } else {
                    handleActivationReplySuccess(requestId, reply.value().path());
                }
            });
        return;
    }

    if (!password.isEmpty() && !existingPaths.isEmpty()) {
        // Delete stale profile before adding fresh PSK profile so NM does not reject mismatched security.
        for (const QString& p : existingPaths) {
            QDBusMessage delMsg = QDBusMessage::createMethodCall(
                QLatin1String(NM_SERVICE), p, QLatin1String(NM_CONNECTION_IFACE), QStringLiteral("Delete"));
            bus.call(delMsg);
        }
    }

    const NMConnectionMap connMap = buildWifiConnectionMap(trimmedSsid, password, bssid, saeOnly);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE),
        QStringLiteral("AddAndActivateConnection"));
    msg << QVariant::fromValue(connMap)
        << QVariant::fromValue(QDBusObjectPath(wifiDevicePath))
        << QVariant::fromValue(QDBusObjectPath(specificObject));

    const QDBusPendingCall call = bus.asyncCall(msg);
    auto* watcher = new QDBusPendingCallWatcher(call, this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
        [this, requestId, trimmedSsid](QDBusPendingCallWatcher* w) {
            const QDBusPendingReply<QDBusObjectPath, QDBusObjectPath> reply = *w;
            w->deleteLater();
            if (reply.isError()) {
                const QDBusError err = reply.error();
                handleActivationReplyError(requestId, trimmedSsid, err.name(), err.message());
            } else {
                handleActivationReplySuccess(requestId, reply.argumentAt<1>().path());
            }
        });
}

void NetworkManagerBackend::disconnectWifi() {
    auto bus = QDBusConnection::systemBus();
    if (!m_available || !bus.isConnected())
        return;

    QDBusInterface nmIface(QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE), bus);
    const QDBusReply<QList<QDBusObjectPath>> devReply = nmIface.call(QStringLiteral("GetDevices"));
    if (!devReply.isValid())
        return;

    for (const QDBusObjectPath& devObj : devReply.value()) {
        const QVariantMap devProps = readAllDbusProperties(bus, devObj.path(), QLatin1String(NM_DEVICE_IFACE));
        if (devProps.value(QStringLiteral("DeviceType")).toUInt() != NM_DEVICE_TYPE_WIFI)
            continue;
        if (devProps.value(QStringLiteral("State")).toUInt() != NM_DEVICE_STATE_ACTIVATED)
            continue;
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QLatin1String(NM_SERVICE), devObj.path(), QLatin1String(NM_DEVICE_IFACE), QStringLiteral("Disconnect"));
        bus.asyncCall(msg);
    }
    scheduleRefresh();
}

void NetworkManagerBackend::forgetNetwork(const QString& ssid) {
    auto bus = QDBusConnection::systemBus();
    if (!m_available || !bus.isConnected())
        return;

    const QStringList paths = findSavedConnectionPathsBySsid(ssid);
    for (const QString& path : paths) {
        QDBusMessage delMsg = QDBusMessage::createMethodCall(
            QLatin1String(NM_SERVICE), path, QLatin1String(NM_CONNECTION_IFACE), QStringLiteral("Delete"));
        bus.call(delMsg);
    }
    loadSavedConnections();
    scheduleRefresh();
}

void NetworkManagerBackend::connectEthernet(const QString& connectionName, const QString& interfaceName) {
    auto bus = QDBusConnection::systemBus();
    if (!m_available || !bus.isConnected()) {
        emit ethernetActionCompleted(false);
        return;
    }

    const QString devPath = findDevicePathByInterface(interfaceName, NM_DEVICE_TYPE_ETHERNET);
    if (devPath.isEmpty()) {
        emit ethernetActionCompleted(false);
        return;
    }

    QString targetConnPath;
    QDBusInterface settingsIface(
        QLatin1String(NM_SERVICE), QLatin1String(NM_SETTINGS_PATH), QLatin1String(NM_SETTINGS_IFACE), bus);
    const QDBusReply<QList<QDBusObjectPath>> listReply = settingsIface.call(QStringLiteral("ListConnections"));
    if (listReply.isValid()) {
        for (const QDBusObjectPath& connObj : listReply.value()) {
            const NMConnectionMap settings = readConnectionSettings(bus, connObj.path());
            const QVariantMap conn = settings.value(QStringLiteral("connection"));
            if (conn.value(QStringLiteral("type")).toString() != QLatin1String("802-3-ethernet"))
                continue;
            const QString id = conn.value(QStringLiteral("id")).toString();
            const QString ifname = conn.value(QStringLiteral("interface-name")).toString();
            const bool ifaceMatches =
                ifname.isEmpty() || interfaceName.isEmpty() || ifname == interfaceName;
            if (!ifaceMatches)
                continue;
            if (!connectionName.isEmpty()) {
                if (id == connectionName) {
                    targetConnPath = connObj.path();
                    break;
                }
            } else if (!interfaceName.isEmpty() && ifname == interfaceName) {
                targetConnPath = connObj.path();
                break;
            } else if (targetConnPath.isEmpty() && ifname.isEmpty()) {
                targetConnPath = connObj.path();
            }
        }
    }

    if (!targetConnPath.isEmpty()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE),
            QStringLiteral("ActivateConnection"));
        msg << QVariant::fromValue(QDBusObjectPath(targetConnPath))
            << QVariant::fromValue(QDBusObjectPath(devPath))
            << QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")));
        auto* watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher* w) {
            const QDBusPendingReply<QDBusObjectPath> r = *w;
            w->deleteLater();
            scheduleRefresh();
            emit ethernetActionCompleted(!r.isError());
        });
        return;
    }

    const NMConnectionMap ethConn = buildEthernetConnectionMap(connectionName, interfaceName);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE),
        QStringLiteral("AddAndActivateConnection"));
    msg << QVariant::fromValue(ethConn)
        << QVariant::fromValue(QDBusObjectPath(devPath))
        << QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")));
    auto* watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher* w) {
        const QDBusPendingReply<QDBusObjectPath, QDBusObjectPath> r = *w;
        w->deleteLater();
        scheduleRefresh();
        emit ethernetActionCompleted(!r.isError());
    });
}

void NetworkManagerBackend::disconnectEthernet(const QString& connectionName, const QString& interfaceName) {
    auto bus = QDBusConnection::systemBus();
    if (!m_available || !bus.isConnected()) {
        emit ethernetActionCompleted(false);
        return;
    }

    if (!connectionName.isEmpty()) {
        const QVariant rawActive = readDbusProperty(
            bus, QLatin1String(NM_PATH), QLatin1String(NM_IFACE), QStringLiteral("ActiveConnections"));
        const QList<QDBusObjectPath> paths = demarshalObjectPathList(rawActive);
        for (const QDBusObjectPath& p : paths) {
            const QString id = readDbusProperty(bus, p.path(), QLatin1String(NM_ACTIVE_CONN_IFACE), QStringLiteral("Id")).toString();
            if (id == connectionName) {
                QDBusMessage msg = QDBusMessage::createMethodCall(
                    QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE),
                    QStringLiteral("DeactivateConnection"));
                msg << QVariant::fromValue(p);
                auto* watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
                connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher* w) {
                    const QDBusPendingReply<void> r = *w;
                    w->deleteLater();
                    scheduleRefresh();
                    emit ethernetActionCompleted(!r.isError());
                });
                return;
            }
        }
    }

    const QString devPath = findDevicePathByInterface(interfaceName, NM_DEVICE_TYPE_ETHERNET);
    if (!devPath.isEmpty()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QLatin1String(NM_SERVICE), devPath, QLatin1String(NM_DEVICE_IFACE), QStringLiteral("Disconnect"));
        auto* watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher* w) {
            const QDBusPendingReply<void> r = *w;
            w->deleteLater();
            scheduleRefresh();
            emit ethernetActionCompleted(!r.isError());
        });
        return;
    }

    emit ethernetActionCompleted(false);
}

QVariantMap NetworkManagerBackend::getDeviceDetails(const QString& interfaceName, bool isEthernet) const {
    QVariantMap details;
    details.insert(QStringLiteral("ipAddress"), QString());
    details.insert(QStringLiteral("gateway"), QString());
    details.insert(QStringLiteral("dns"), QStringList());
    details.insert(QStringLiteral("subnet"), QString());
    details.insert(QStringLiteral("macAddress"), QString());
    details.insert(QStringLiteral("speed"), QString());

    auto bus = QDBusConnection::systemBus();
    if (!m_available || !bus.isConnected())
        return details;

    const quint32 targetType = isEthernet ? NM_DEVICE_TYPE_ETHERNET : NM_DEVICE_TYPE_WIFI;
    QString devPath = findDevicePathByInterface(interfaceName, targetType);
    if (devPath.isEmpty() && !isEthernet)
        devPath = findWifiDevicePath();
    if (devPath.isEmpty())
        return details;

    const QVariantMap devProps = readAllDbusProperties(bus, devPath, QLatin1String(NM_DEVICE_IFACE));
    const QString ip4Path = devProps.value(QStringLiteral("Ip4Config")).value<QDBusObjectPath>().path();
    const QVariantMap ip4 = readIp4Config(ip4Path);
    if (!ip4.isEmpty()) {
        details.insert(QStringLiteral("ipAddress"), ip4.value(QStringLiteral("ipAddress")).toString());
        details.insert(QStringLiteral("gateway"), ip4.value(QStringLiteral("gateway")).toString());
        details.insert(QStringLiteral("dns"), ip4.value(QStringLiteral("dns")).toStringList());
        details.insert(QStringLiteral("subnet"), ip4.value(QStringLiteral("subnet")).toString());
    }

    if (isEthernet) {
        const QVariantMap wiredProps = readAllDbusProperties(bus, devPath, QLatin1String(NM_WIRED_IFACE));
        const QString hw = wiredProps.value(QStringLiteral("HwAddress")).toString();
        details.insert(QStringLiteral("macAddress"),
            hw.isEmpty() ? devProps.value(QStringLiteral("HwAddress")).toString() : hw);
        const quint32 speed = wiredProps.value(QStringLiteral("Speed")).toUInt();
        details.insert(QStringLiteral("speed"), speed > 0 ? QStringLiteral("%1 Mb/s").arg(speed) : QString());
    } else {
        const QVariantMap wifiProps = readAllDbusProperties(bus, devPath, QLatin1String(NM_WIRELESS_IFACE));
        const QString hw = wifiProps.value(QStringLiteral("HwAddress")).toString();
        details.insert(QStringLiteral("macAddress"),
            hw.isEmpty() ? devProps.value(QStringLiteral("HwAddress")).toString() : hw);
    }

    return details;
}

QVariantMap NetworkManagerBackend::readIp4Config(const QString& ip4Path) const {
    QVariantMap out;
    auto bus = QDBusConnection::systemBus();
    if (ip4Path.isEmpty() || ip4Path == QLatin1String("/") || !bus.isConnected())
        return out;

    const QVariantMap props = readAllDbusProperties(bus, ip4Path, QLatin1String(NM_IP4_IFACE));
    if (props.isEmpty())
        return out;

    const QList<QVariantMap> addrData = demarshalMapList(props.value(QStringLiteral("AddressData")));
    if (!addrData.isEmpty()) {
        const QVariantMap& first = addrData.first();
        out.insert(QStringLiteral("ipAddress"), first.value(QStringLiteral("address")).toString());
        out.insert(QStringLiteral("subnet"), cidrToSubnetMask(first.value(QStringLiteral("prefix")).toInt()));
    }

    out.insert(QStringLiteral("gateway"), props.value(QStringLiteral("Gateway")).toString());

    QStringList dnsList;
    const QList<QVariantMap> nsData = demarshalMapList(props.value(QStringLiteral("NameserverData")));
    for (const QVariantMap& ns : nsData) {
        const QString addr = ns.value(QStringLiteral("address")).toString();
        if (!addr.isEmpty())
            dnsList.append(addr);
    }
    if (dnsList.isEmpty() && props.contains(QStringLiteral("Nameservers"))) {
        const QVariant nsRaw = props.value(QStringLiteral("Nameservers"));
        if (nsRaw.canConvert<QDBusArgument>()) {
            const auto arg = nsRaw.value<QDBusArgument>();
            arg.beginArray();
            while (!arg.atEnd()) {
                quint32 raw = 0;
                arg >> raw;
                const QString ip = ipv4UintToString(raw);
                if (!ip.isEmpty())
                    dnsList.append(ip);
            }
            arg.endArray();
        }
    }
    out.insert(QStringLiteral("dns"), dnsList);
    return out;
}

QString NetworkManagerBackend::findWifiDevicePath() const {
    auto bus = QDBusConnection::systemBus();
    if (!m_available || !bus.isConnected())
        return {};
    QDBusInterface nmIface(QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE), bus);
    const QDBusReply<QList<QDBusObjectPath>> devReply = nmIface.call(QStringLiteral("GetDevices"));
    if (!devReply.isValid())
        return {};

    QString fallback;
    for (const QDBusObjectPath& devObj : devReply.value()) {
        const QVariantMap props = readAllDbusProperties(bus, devObj.path(), QLatin1String(NM_DEVICE_IFACE));
        if (props.value(QStringLiteral("DeviceType")).toUInt() != NM_DEVICE_TYPE_WIFI)
            continue;
        if (props.value(QStringLiteral("State")).toUInt() == NM_DEVICE_STATE_ACTIVATED)
            return devObj.path();
        if (fallback.isEmpty())
            fallback = devObj.path();
    }
    return fallback;
}

QString NetworkManagerBackend::findDevicePathByInterface(const QString& interfaceName, quint32 deviceType) const {
    auto bus = QDBusConnection::systemBus();
    if (!m_available || !bus.isConnected())
        return {};
    QDBusInterface nmIface(QLatin1String(NM_SERVICE), QLatin1String(NM_PATH), QLatin1String(NM_IFACE), bus);
    const QDBusReply<QList<QDBusObjectPath>> devReply = nmIface.call(QStringLiteral("GetDevices"));
    if (!devReply.isValid())
        return {};

    QString firstOfType;
    for (const QDBusObjectPath& devObj : devReply.value()) {
        const QVariantMap props = readAllDbusProperties(bus, devObj.path(), QLatin1String(NM_DEVICE_IFACE));
        if (props.value(QStringLiteral("DeviceType")).toUInt() != deviceType)
            continue;
        if (firstOfType.isEmpty())
            firstOfType = devObj.path();
        if (!interfaceName.isEmpty() && props.value(QStringLiteral("Interface")).toString() == interfaceName)
            return devObj.path();
    }
    return interfaceName.isEmpty() ? firstOfType : QString();
}

QString NetworkManagerBackend::findAccessPointPath(
    const QString& devicePath, const QString& ssid, const QString& bssid, bool* saeOnly) const {
    auto bus = QDBusConnection::systemBus();
    if (devicePath.isEmpty() || !bus.isConnected())
        return {};
    QDBusInterface wifiIface(QLatin1String(NM_SERVICE), devicePath, QLatin1String(NM_WIRELESS_IFACE), bus);
    const QDBusReply<QList<QDBusObjectPath>> apReply = wifiIface.call(QStringLiteral("GetAccessPoints"));
    if (!apReply.isValid())
        return {};

    QString bestPath;
    int bestStrength = -1;
    bool bestSaeOnly = false;
    for (const QDBusObjectPath& apObj : apReply.value()) {
        const QVariantMap props = readAllDbusProperties(bus, apObj.path(), QLatin1String(NM_AP_IFACE));
        const QString apSsid = QString::fromUtf8(props.value(QStringLiteral("Ssid")).toByteArray()).trimmed();
        if (apSsid.compare(ssid.trimmed(), Qt::CaseInsensitive) != 0)
            continue;

        const quint32 rsnFlags = props.value(QStringLiteral("RsnFlags")).toUInt();
        const bool isSaeOnly = ((rsnFlags & NM_AP_SEC_KEY_MGMT_SAE) != 0) && ((rsnFlags & NM_AP_SEC_KEY_MGMT_PSK) == 0);
        const QString apBssid = props.value(QStringLiteral("HwAddress")).toString();
        if (!bssid.isEmpty() && apBssid.compare(bssid, Qt::CaseInsensitive) == 0) {
            if (saeOnly)
                *saeOnly = isSaeOnly;
            return apObj.path();
        }
        const int strength = props.value(QStringLiteral("Strength")).toInt();
        if (strength > bestStrength) {
            bestStrength = strength;
            bestPath = apObj.path();
            bestSaeOnly = isSaeOnly;
        }
    }
    if (saeOnly)
        *saeOnly = bestSaeOnly;
    return bestPath;
}

QStringList NetworkManagerBackend::findSavedConnectionPathsBySsid(const QString& ssid) const {
    QStringList out;
    auto bus = QDBusConnection::systemBus();
    const QString trimmedSsid = ssid.trimmed();
    if (trimmedSsid.isEmpty() || !m_available || !bus.isConnected())
        return out;

    QDBusInterface settingsIface(
        QLatin1String(NM_SERVICE), QLatin1String(NM_SETTINGS_PATH), QLatin1String(NM_SETTINGS_IFACE), bus);
    const QDBusReply<QList<QDBusObjectPath>> reply = settingsIface.call(QStringLiteral("ListConnections"));
    if (!reply.isValid())
        return out;

    for (const QDBusObjectPath& connObj : reply.value()) {
        const NMConnectionMap settings = readConnectionSettings(bus, connObj.path());
        const QVariantMap conn = settings.value(QStringLiteral("connection"));
        if (conn.value(QStringLiteral("type")).toString() != QLatin1String("802-11-wireless"))
            continue;
        const QString cfgSsid = extractSsidFromSettings(settings);
        if (!cfgSsid.isEmpty()) {
            if (cfgSsid == ssid.trimmed())
                out.append(connObj.path());
        } else if (conn.value(QStringLiteral("id")).toString().trimmed() == ssid.trimmed()) {
            out.append(connObj.path());
        }
    }
    return out;
}

bool NetworkManagerBackend::isSecretsErrorMessage(const QString& errorName, const QString& errorMessage) const {
    return errorName.contains(QLatin1String("MissingSecrets"), Qt::CaseInsensitive) ||
           errorName.contains(QLatin1String("NoSecrets"), Qt::CaseInsensitive) ||
           errorName.contains(QLatin1String("PermissionDenied"), Qt::CaseInsensitive) ||
           errorMessage.contains(QLatin1String("No agents"), Qt::CaseInsensitive) ||
           errorMessage.contains(QLatin1String("secrets"), Qt::CaseInsensitive) ||
           errorMessage.contains(QLatin1String("psk"), Qt::CaseInsensitive);
}

QString NetworkManagerBackend::cidrToSubnetMask(int prefix) {
    if (prefix < 0 || prefix > 32)
        return {};
    const quint32 mask = prefix == 0 ? 0u : (0xFFFFFFFFu << (32 - prefix));
    return QStringLiteral("%1.%2.%3.%4")
        .arg((mask >> 24) & 0xFFu)
        .arg((mask >> 16) & 0xFFu)
        .arg((mask >> 8) & 0xFFu)
        .arg(mask & 0xFFu);
}

QString NetworkManagerBackend::ipv4UintToString(quint32 rawAddr) {
    // NetworkManager reports legacy IPv4 addresses as uint32 in host byte order representing network-endian bytes.
    const quint32 net = qToBigEndian(rawAddr);
    return QStringLiteral("%1.%2.%3.%4")
        .arg((net >> 24) & 0xFFu)
        .arg((net >> 16) & 0xFFu)
        .arg((net >> 8) & 0xFFu)
        .arg(net & 0xFFu);
}

QString NetworkManagerBackend::formatSecurityFlags(quint32 flags, quint32 wpaFlags, quint32 rsnFlags) {
    QStringList parts;
    if ((rsnFlags & NM_AP_SEC_KEY_MGMT_SAE) != 0)
        parts.append(QStringLiteral("WPA3"));
    if ((rsnFlags & NM_AP_SEC_KEY_MGMT_PSK) != 0 || (rsnFlags & NM_AP_SEC_KEY_MGMT_802_1X) != 0)
        parts.append(QStringLiteral("WPA2"));
    if (wpaFlags != 0)
        parts.append(QStringLiteral("WPA1"));
    if ((rsnFlags & NM_AP_SEC_KEY_MGMT_802_1X) != 0 || (wpaFlags & NM_AP_SEC_KEY_MGMT_802_1X) != 0)
        parts.append(QStringLiteral("802.1X"));
    if ((rsnFlags & NM_AP_SEC_KEY_MGMT_OWE) != 0)
        parts.append(QStringLiteral("OWE"));

    if (!parts.isEmpty())
        return parts.join(QLatin1Char(' '));
    if ((flags & NM_AP_FLAGS_PRIVACY) != 0)
        return QStringLiteral("WEP");
    return {};
}

bool NetworkManagerBackend::isNoSecretsDeviceReason(quint32 newState, quint32 reason) {
    return newState == NM_DEVICE_STATE_FAILED && reason == NM_DEVICE_STATE_REASON_NO_SECRETS;
}

bool NetworkManagerBackend::isNoSecretsActiveConnReason(quint32 state, quint32 reason) {
    return state == NM_ACTIVE_STATE_DEACTIVATED && reason == NM_ACTIVE_REASON_NO_SECRETS;
}

QString NetworkManagerBackend::extractSsidFromSettings(const NMConnectionMap& settings) {
    const QVariantMap wireless = settings.value(QStringLiteral("802-11-wireless"));
    const QVariant raw = wireless.value(QStringLiteral("ssid"));
    if (raw.typeId() == QMetaType::QByteArray)
        return QString::fromUtf8(raw.toByteArray()).trimmed();
    return raw.toString().trimmed();
}

NMConnectionMap NetworkManagerBackend::buildWifiConnectionMap(
    const QString& ssid, const QString& password, const QString& bssid, bool saeOnly) {
    NMConnectionMap out;

    QVariantMap conn;
    conn.insert(QStringLiteral("id"), ssid);
    conn.insert(QStringLiteral("uuid"), QUuid::createUuid().toString(QUuid::WithoutBraces));
    conn.insert(QStringLiteral("type"), QStringLiteral("802-11-wireless"));
    out.insert(QStringLiteral("connection"), conn);

    QVariantMap wireless;
    wireless.insert(QStringLiteral("ssid"), ssid.toUtf8());
    wireless.insert(QStringLiteral("mode"), QStringLiteral("infrastructure"));
    if (!bssid.trimmed().isEmpty()) {
        const QByteArray bssidBytes = QByteArray::fromHex(bssid.trimmed().toLatin1().replace(':', ""));
        if (bssidBytes.size() == 6)
            wireless.insert(QStringLiteral("bssid"), bssidBytes);
    }
    out.insert(QStringLiteral("802-11-wireless"), wireless);

    if (!password.isEmpty()) {
        QVariantMap sec;
        sec.insert(QStringLiteral("key-mgmt"), saeOnly ? QStringLiteral("sae") : QStringLiteral("wpa-psk"));
        sec.insert(QStringLiteral("psk"), password);
        out.insert(QStringLiteral("802-11-wireless-security"), sec);
    }

    QVariantMap ipv4;
    ipv4.insert(QStringLiteral("method"), QStringLiteral("auto"));
    out.insert(QStringLiteral("ipv4"), ipv4);

    QVariantMap ipv6;
    ipv6.insert(QStringLiteral("method"), QStringLiteral("auto"));
    out.insert(QStringLiteral("ipv6"), ipv6);

    return out;
}

NMConnectionMap NetworkManagerBackend::buildEthernetConnectionMap(
    const QString& connectionName, const QString& interfaceName) {
    NMConnectionMap out;
    const QString connId = !connectionName.isEmpty()
        ? connectionName
        : (!interfaceName.isEmpty() ? interfaceName : QStringLiteral("Wired connection"));

    QVariantMap conn;
    conn.insert(QStringLiteral("id"), connId);
    conn.insert(QStringLiteral("uuid"), QUuid::createUuid().toString(QUuid::WithoutBraces));
    conn.insert(QStringLiteral("type"), QStringLiteral("802-3-ethernet"));
    if (!interfaceName.isEmpty())
        conn.insert(QStringLiteral("interface-name"), interfaceName);
    out.insert(QStringLiteral("connection"), conn);

    QVariantMap eth;
    out.insert(QStringLiteral("802-3-ethernet"), eth);

    QVariantMap ipv4;
    ipv4.insert(QStringLiteral("method"), QStringLiteral("auto"));
    out.insert(QStringLiteral("ipv4"), ipv4);

    QVariantMap ipv6;
    ipv6.insert(QStringLiteral("method"), QStringLiteral("auto"));
    out.insert(QStringLiteral("ipv6"), ipv6);

    return out;
}

} // namespace hornero::internal
