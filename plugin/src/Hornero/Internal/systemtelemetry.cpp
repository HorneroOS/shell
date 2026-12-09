#include "systemtelemetry.hpp"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>
#include <QTextStream>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <functional>
#include <sys/stat.h>
#include <sys/statvfs.h>

namespace hornero::internal {

namespace {

QString readTrimmedFile(const QString& path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return {};
    return QString::fromUtf8(f.readAll()).trimmed();
}

bool readDoubleFile(const QString& path, double* out) {
    const QString text = readTrimmedFile(path);
    if (text.isEmpty())
        return false;
    bool ok = false;
    const double val = text.toDouble(&ok);
    if (!ok || !std::isfinite(val))
        return false;
    *out = val;
    return true;
}

bool isIgnoredBlockDevice(const QString& name) {
    return name.isEmpty() || name.startsWith(QLatin1String("zram")) || name.startsWith(QLatin1String("loop")) ||
           name.startsWith(QLatin1String("ram")) || name.startsWith(QLatin1String("fd")) ||
           name.startsWith(QLatin1String("sr"));
}

bool isPciGpuHwmon(const QDir& hwmonEntry, const QString& driverName) {
    if (driverName == QLatin1String("amdgpu") || driverName == QLatin1String("radeon") ||
        driverName == QLatin1String("i915") || driverName == QLatin1String("xe") ||
        driverName == QLatin1String("nouveau") || driverName == QLatin1String("panfrost") ||
        driverName == QLatin1String("lima") || driverName == QLatin1String("v3d")) {
        return true;
    }

    const QFileInfo subsystem(hwmonEntry.filePath(QStringLiteral("device/subsystem")));
    if (subsystem.exists() && subsystem.isSymLink()) {
        const QString target = subsystem.symLinkTarget();
        if (target.endsWith(QLatin1String("/pci"))) {
            // Skip known non-GPU PCI sensors (NVMe SSDs, network cards, CPU/ACPI bridges).
            return driverName != QLatin1String("nvme") && driverName != QLatin1String("k10temp") &&
                   driverName != QLatin1String("zenpower") && driverName != QLatin1String("coretemp") &&
                   !driverName.startsWith(QLatin1String("iwlwifi")) &&
                   !driverName.startsWith(QLatin1String("r8169"));
        }
    }
    return false;
}

QStringList resolveRootDisksForBlock(const QString& blockName, const QString& sysBlockDir) {
    QSet<QString> roots;
    QSet<QString> visited;

    std::function<void(const QString&)> walk = [&](const QString& cur) {
        if (cur.isEmpty() || visited.contains(cur))
            return;
        visited.insert(cur);

        const QDir curDir(sysBlockDir + QLatin1Char('/') + cur);
        if (!curDir.exists())
            return;

        // Partition under a parent disk: Linux exposes /sys/class/block/<part>/partition
        // and the parent directory in sysfs (/sys/block/<disk>/<part>/..) resolves to <disk>.
        if (curDir.exists(QStringLiteral("partition"))) {
            const QFileInfo devInfo(sysBlockDir + QLatin1Char('/') + cur);
            const QString sysfsPath = devInfo.canonicalFilePath();
            if (!sysfsPath.isEmpty()) {
                const QFileInfo parentInfo(QDir(sysfsPath + QLatin1String("/..")).canonicalPath());
                const QString parentName = parentInfo.fileName();
                if (!parentName.isEmpty() && parentName != cur) {
                    walk(parentName);
                    return;
                }
            }
        }

        // Device-mapper / LUKS / LVM / RAID virtual block device exposes underlying slaves.
        const QDir slavesDir(curDir.filePath(QStringLiteral("slaves")));
        if (slavesDir.exists()) {
            const QStringList slaves = slavesDir.entryList(QDir::NoDotAndDotDot | QDir::Dirs | QDir::Files | QDir::System);
            if (!slaves.isEmpty()) {
                for (const QString& slave : slaves) {
                    walk(slave);
                }
                return;
            }
        }

        if (!isIgnoredBlockDevice(cur))
            roots.insert(cur);
    };

    walk(blockName);
    QStringList list = roots.values();
    std::sort(list.begin(), list.end());
    return list;
}

} // namespace

SystemTelemetry::SystemTelemetry(QObject* parent)
    : QObject(parent) {}

bool SystemTelemetry::hasNvidiaSmi() const {
    return !QStandardPaths::findExecutable(QStringLiteral("nvidia-smi")).isEmpty();
}

bool SystemTelemetry::hasDrmBusyPercent() const {
    return hasDrmBusyPercentInDir(QStringLiteral("/sys/class/drm"));
}

QString SystemTelemetry::detectGpuType() const {
    if (hasNvidiaSmi())
        return QStringLiteral("NVIDIA");
    if (hasDrmBusyPercent())
        return QStringLiteral("GENERIC");
    return QStringLiteral("NONE");
}

bool SystemTelemetry::hasDrmBusyPercentInDir(const QString& drmClassDir) {
    const QDir drm(drmClassDir);
    if (!drm.exists())
        return false;
    const QStringList cards = drm.entryList({QStringLiteral("card*")}, QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString& card : cards) {
        if (card.contains(QLatin1Char('-')))
            continue;
        if (QFileInfo::exists(drm.filePath(card + QStringLiteral("/device/gpu_busy_percent"))))
            return true;
    }
    return false;
}

QVariantMap SystemTelemetry::sampleGenericGpu() const {
    return sampleGenericGpuFromDir(QStringLiteral("/sys/class/drm"));
}

QVariantMap SystemTelemetry::sampleGenericGpuFromDir(const QString& drmClassDir) {
    const QDir drm(drmClassDir);
    double busySum = 0.0;
    int busyCount = 0;
    double vramUsedKib = 0.0;
    double vramTotalKib = 0.0;

    if (drm.exists()) {
        const QStringList cards = drm.entryList({QStringLiteral("card*")}, QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QString& card : cards) {
            if (card.contains(QLatin1Char('-')))
                continue;
            const QString devDir = drm.filePath(card + QStringLiteral("/device"));
            double busy = 0.0;
            if (!readDoubleFile(devDir + QStringLiteral("/gpu_busy_percent"), &busy))
                continue;
            busySum += busy;
            ++busyCount;

            double usedBytes = 0.0;
            double totalBytes = 0.0;
            if (readDoubleFile(devDir + QStringLiteral("/mem_info_vram_used"), &usedBytes) &&
                readDoubleFile(devDir + QStringLiteral("/mem_info_vram_total"), &totalBytes) && totalBytes > 0.0) {
                vramUsedKib += usedBytes / 1024.0;
                vramTotalKib += totalBytes / 1024.0;
            }
        }
    }

    QVariantMap out;
    out.insert(QStringLiteral("gpuPerc"), busyCount > 0 ? (busySum / busyCount) / 100.0 : 0.0);
    out.insert(QStringLiteral("vramUsed"), vramTotalKib > 0.0 ? vramUsedKib : 0.0);
    out.insert(QStringLiteral("vramTotal"), vramTotalKib > 0.0 ? vramTotalKib : 0.0);
    return out;
}

QVariantMap SystemTelemetry::samplePower() const {
    return samplePowerFromSysRoot(QStringLiteral("/sys/class"));
}

QVariantMap SystemTelemetry::samplePowerFromSysRoot(const QString& sysClassDir) {
    auto makeResult = [](double watts, bool available) {
        QVariantMap out;
        out.insert(QStringLiteral("powerWatts"), watts);
        out.insert(QStringLiteral("powerAvailable"), available);
        return out;
    };

    const QDir psDir(sysClassDir + QStringLiteral("/power_supply"));
    if (psDir.exists()) {
        const QStringList directGlobs = {QStringLiteral("BAT*"), QStringLiteral("AC*"), QStringLiteral("ACAD*")};
        for (const QString& pattern : directGlobs) {
            const QStringList entries = psDir.entryList({pattern}, QDir::Dirs | QDir::NoDotAndDotDot);
            for (const QString& entry : entries) {
                double microwatts = 0.0;
                if (readDoubleFile(psDir.filePath(entry + QStringLiteral("/power_now")), &microwatts) &&
                    microwatts > 0.0) {
                    return makeResult(microwatts / 1e6, true);
                }
            }
        }

        const QStringList bats = psDir.entryList({QStringLiteral("BAT*")}, QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QString& bat : bats) {
            double microamps = 0.0;
            double microvolts = 0.0;
            if (readDoubleFile(psDir.filePath(bat + QStringLiteral("/current_now")), &microamps) &&
                readDoubleFile(psDir.filePath(bat + QStringLiteral("/voltage_now")), &microvolts) &&
                microamps > 0.0 && microvolts > 0.0) {
                const double watts = (microamps * microvolts) / 1e12;
                if (watts > 0.0)
                    return makeResult(watts, true);
            }
        }
    }

    const QDir hwmonDir(sysClassDir + QStringLiteral("/hwmon"));
    if (hwmonDir.exists()) {
        const QStringList hwmons = hwmonDir.entryList({QStringLiteral("hwmon*")}, QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QString& hw : hwmons) {
            for (const QString& file : {QStringLiteral("/power1_input"), QStringLiteral("/power1_average")}) {
                double microwatts = 0.0;
                if (readDoubleFile(hwmonDir.filePath(hw + file), &microwatts) && microwatts > 0.0)
                    return makeResult(microwatts / 1e6, true);
            }
        }
    }

    return makeResult(0.0, false);
}

QVariantMap SystemTelemetry::sampleSensors(const QString& gpuType) const {
    return sampleSensorsFromHwmonRoot(QStringLiteral("/sys/class/hwmon"), gpuType);
}

QVariantMap SystemTelemetry::sampleSensorsFromHwmonRoot(const QString& hwmonRoot, const QString& gpuType) {
    double cpuPackageOrTdie = 0.0;
    bool hasCpuPackageOrTdie = false;
    double cpuTctl = 0.0;
    bool hasCpuTctl = false;
    double cpuFallback = 0.0;
    bool hasCpuFallback = false;

    double gpuPrimarySum = 0.0;
    int gpuPrimaryCount = 0;
    double gpuFallbackSum = 0.0;
    int gpuFallbackCount = 0;

    const QDir root(hwmonRoot);
    if (root.exists()) {
        static const QRegularExpression tempInputRe(QStringLiteral("^temp(\\d+)_input$"));
        static const QRegularExpression pkgRe(QStringLiteral("^Package id \\d+$"));

        QStringList hwmons = root.entryList({QStringLiteral("hwmon*")}, QDir::Dirs | QDir::NoDotAndDotDot);
        std::sort(hwmons.begin(), hwmons.end());

        for (const QString& hw : hwmons) {
            const QDir hwDir(root.filePath(hw));
            const QString driverName = readTrimmedFile(hwDir.filePath(QStringLiteral("name")));
            const bool isCpuDriver =
                (driverName == QLatin1String("coretemp") || driverName == QLatin1String("k10temp") ||
                 driverName == QLatin1String("zenpower") || driverName == QLatin1String("cpu_thermal"));
            const bool isGpuDriver = (gpuType == QLatin1String("GENERIC")) && isPciGpuHwmon(hwDir, driverName);

            const QStringList tempInputs = hwDir.entryList({QStringLiteral("temp*_input")}, QDir::Files);
            for (const QString& inputFile : tempInputs) {
                const QRegularExpressionMatch m = tempInputRe.match(inputFile);
                if (!m.hasMatch())
                    continue;
                double millideg = 0.0;
                if (!readDoubleFile(hwDir.filePath(inputFile), &millideg))
                    continue;
                const double tempC = millideg / 1000.0;
                if (tempC <= -40.0 || tempC >= 200.0)
                    continue;

                const QString idx = m.captured(1);
                const QString label = readTrimmedFile(hwDir.filePath(QStringLiteral("temp%1_label").arg(idx)));

                if (isCpuDriver || pkgRe.match(label).hasMatch() || label == QLatin1String("Tdie") ||
                    label == QLatin1String("Tctl")) {
                    if (pkgRe.match(label).hasMatch() || label == QLatin1String("Tdie")) {
                        if (!hasCpuPackageOrTdie) {
                            cpuPackageOrTdie = tempC;
                            hasCpuPackageOrTdie = true;
                        }
                    } else if (label == QLatin1String("Tctl")) {
                        if (!hasCpuTctl) {
                            cpuTctl = tempC;
                            hasCpuTctl = true;
                        }
                    } else if (isCpuDriver && !hasCpuFallback) {
                        cpuFallback = tempC;
                        hasCpuFallback = true;
                    }
                }

                if (isGpuDriver) {
                    if (label.isEmpty() || label == QLatin1String("edge") || label == QLatin1String("GPU core")) {
                        gpuPrimarySum += tempC;
                        ++gpuPrimaryCount;
                    } else if (label == QLatin1String("junction") || label == QLatin1String("mem")) {
                        gpuFallbackSum += tempC;
                        ++gpuFallbackCount;
                    }
                }
            }
        }
    }

    QVariantMap out;
    if (hasCpuPackageOrTdie) {
        out.insert(QStringLiteral("cpuTemp"), cpuPackageOrTdie);
        out.insert(QStringLiteral("cpuTempAvailable"), true);
    } else if (hasCpuTctl) {
        out.insert(QStringLiteral("cpuTemp"), cpuTctl);
        out.insert(QStringLiteral("cpuTempAvailable"), true);
    } else if (hasCpuFallback) {
        out.insert(QStringLiteral("cpuTemp"), cpuFallback);
        out.insert(QStringLiteral("cpuTempAvailable"), true);
    } else {
        out.insert(QStringLiteral("cpuTemp"), 0.0);
        out.insert(QStringLiteral("cpuTempAvailable"), false);
    }

    if (gpuType == QLatin1String("GENERIC")) {
        if (gpuPrimaryCount > 0) {
            out.insert(QStringLiteral("gpuTemp"), gpuPrimarySum / gpuPrimaryCount);
            out.insert(QStringLiteral("gpuTempAvailable"), true);
        } else if (gpuFallbackCount > 0) {
            out.insert(QStringLiteral("gpuTemp"), gpuFallbackSum / gpuFallbackCount);
            out.insert(QStringLiteral("gpuTempAvailable"), true);
        } else {
            out.insert(QStringLiteral("gpuTemp"), 0.0);
            out.insert(QStringLiteral("gpuTempAvailable"), false);
        }
    }

    return out;
}

QVariantList SystemTelemetry::sampleDisks() const {
    const StatFn statFn = [](const QString& mountPoint) -> DiskStat {
        DiskStat st;
        const QByteArray encoded = QFile::encodeName(mountPoint);
        struct statvfs vfs {};
        if (::statvfs(encoded.constData(), &vfs) != 0 || vfs.f_blocks == 0)
            return st;
        struct stat sb {};
        if (::stat(encoded.constData(), &sb) == 0)
            st.devId = static_cast<quint64>(sb.st_dev);
        const quint64 frsize = vfs.f_frsize > 0 ? vfs.f_frsize : vfs.f_bsize;
        st.totalBytes = static_cast<quint64>(vfs.f_blocks) * frsize;
        const quint64 freeBytes = static_cast<quint64>(vfs.f_bfree) * frsize;
        st.usedBytes = st.totalBytes >= freeBytes ? (st.totalBytes - freeBytes) : 0;
        st.valid = st.totalBytes > 0;
        return st;
    };
    return sampleDisksFromProcAndSys(
        QStringLiteral("/proc/self/mounts"), QStringLiteral("/sys/class/block"), statFn);
}

QVariantList SystemTelemetry::sampleDisksFromProcAndSys(
    const QString& mountsFilePath, const QString& sysBlockDir, const StatFn& statFn) {
    QFile mounts(mountsFilePath);
    if (!mounts.open(QIODevice::ReadOnly | QIODevice::Text))
        return {};

    struct DiskAccum {
        quint64 usedBytes = 0;
        quint64 totalBytes = 0;
    };

    QMap<QString, DiskAccum> byDisk;
    QSet<QString> seenDiskFs;

    const QString content = QString::fromUtf8(mounts.readAll());
    const QStringList lines = content.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString& line : lines) {
        const QStringList fields = line.split(QLatin1Char(' '));
        if (fields.size() < 3)
            continue;

        QString source = fields[0];
        QString mountPoint = fields[1];
        const QString fsType = fields[2];

        // Unescape standard octal sequences used by /proc/self/mounts (\040 -> space).
        mountPoint.replace(QLatin1String("\\040"), QLatin1String(" "));
        mountPoint.replace(QLatin1String("\\011"), QLatin1String("\t"));
        mountPoint.replace(QLatin1String("\\012"), QLatin1String("\n"));
        mountPoint.replace(QLatin1String("\\134"), QLatin1String("\\"));

        if (!source.startsWith(QLatin1String("/dev/")))
            continue;
        if (fsType == QLatin1String("squashfs") || fsType == QLatin1String("iso9660"))
            continue;

        QString canonicalDev = QFileInfo(source).canonicalFilePath();
        if (canonicalDev.isEmpty())
            canonicalDev = source;
        const QString blockName = QFileInfo(canonicalDev).fileName();
        if (isIgnoredBlockDevice(blockName))
            continue;

        const QStringList rootDisks = resolveRootDisksForBlock(blockName, sysBlockDir);
        if (rootDisks.isEmpty())
            continue;

        const DiskStat st = statFn(mountPoint);
        if (!st.valid || st.totalBytes == 0)
            continue;

        for (const QString& disk : rootDisks) {
            const QString fsKey = QStringLiteral("%1@%2").arg(disk, canonicalDev);
            if (seenDiskFs.contains(fsKey))
                continue;
            seenDiskFs.insert(fsKey);

            DiskAccum& acc = byDisk[disk];
            acc.usedBytes += st.usedBytes;
            acc.totalBytes += st.totalBytes;
        }
    }

    QVariantList out;
    for (auto it = byDisk.cbegin(); it != byDisk.cend(); ++it) {
        const DiskAccum& acc = it.value();
        if (acc.totalBytes == 0)
            continue;
        const double totalKib = static_cast<double>(acc.totalBytes) / 1024.0;
        const double usedKib = static_cast<double>(acc.usedBytes) / 1024.0;
        const double freeKib = std::max(0.0, totalKib - usedKib);
        QVariantMap entry;
        entry.insert(QStringLiteral("mount"), it.key());
        entry.insert(QStringLiteral("used"), usedKib);
        entry.insert(QStringLiteral("total"), totalKib);
        entry.insert(QStringLiteral("free"), freeKib);
        entry.insert(QStringLiteral("perc"), totalKib > 0.0 ? usedKib / totalKib : 0.0);
        out.append(entry);
    }

    return out;
}

} // namespace hornero::internal
