#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>
#include <functional>

namespace hornero::internal {

class SystemTelemetry : public QObject {
    Q_OBJECT
    QML_ELEMENT

public:
    struct DiskStat {
        quint64 usedBytes = 0;
        quint64 totalBytes = 0;
        quint64 devId = 0;
        bool valid = false;
    };

    using StatFn = std::function<DiskStat(const QString& mountPoint)>;

    explicit SystemTelemetry(QObject* parent = nullptr);

    Q_INVOKABLE bool hasNvidiaSmi() const;
    Q_INVOKABLE bool hasDrmBusyPercent() const;
    Q_INVOKABLE QString detectGpuType() const;

    Q_INVOKABLE QVariantMap sampleGenericGpu() const;
    Q_INVOKABLE QVariantMap samplePower() const;
    Q_INVOKABLE QVariantMap sampleSensors(const QString& gpuType) const;
    Q_INVOKABLE QVariantList sampleDisks() const;

    // Testable helpers operating on arbitrary sysfs / procfs / drm roots.
    static bool hasDrmBusyPercentInDir(const QString& drmClassDir);
    static QVariantMap sampleGenericGpuFromDir(const QString& drmClassDir);
    static QVariantMap samplePowerFromSysRoot(const QString& sysClassDir);
    static QVariantMap sampleSensorsFromHwmonRoot(const QString& hwmonDir, const QString& gpuType);
    static QVariantList sampleDisksFromProcAndSys(
        const QString& mountsFilePath, const QString& sysBlockDir, const StatFn& statFn);
};

} // namespace hornero::internal
