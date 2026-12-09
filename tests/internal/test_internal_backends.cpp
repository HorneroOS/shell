#include "networkmanagerbackend.hpp"
#include "systemtelemetry.hpp"

#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QtTest>

using namespace hornero::internal;

namespace {

void writeFile(const QString& path, const QByteArray& data) {
    QFileInfo info(path);
    QDir().mkpath(info.absolutePath());
    QFile f(path);
    QVERIFY2(f.open(QIODevice::WriteOnly | QIODevice::Truncate), qPrintable(path));
    QCOMPARE(f.write(data), data.size());
}

} // namespace

class TestInternalBackends : public QObject {
    Q_OBJECT

private slots:
    void testSensorsIntelCoretempAndAmdGpu() {
        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
        const QString hwmon = tmp.path() + QStringLiteral("/hwmon");

        writeFile(hwmon + QStringLiteral("/hwmon0/name"), "coretemp\n");
        writeFile(hwmon + QStringLiteral("/hwmon0/temp1_label"), "Package id 0\n");
        writeFile(hwmon + QStringLiteral("/hwmon0/temp1_input"), "54250\n");

        writeFile(hwmon + QStringLiteral("/hwmon1/name"), "amdgpu\n");
        writeFile(hwmon + QStringLiteral("/hwmon1/temp1_label"), "edge\n");
        writeFile(hwmon + QStringLiteral("/hwmon1/temp1_input"), "62000\n");
        writeFile(hwmon + QStringLiteral("/hwmon1/temp2_label"), "junction\n");
        writeFile(hwmon + QStringLiteral("/hwmon1/temp2_input"), "74000\n");

        const QVariantMap res = SystemTelemetry::sampleSensorsFromHwmonRoot(hwmon, QStringLiteral("GENERIC"));
        QCOMPARE(res.value(QStringLiteral("cpuTempAvailable")).toBool(), true);
        QCOMPARE(res.value(QStringLiteral("cpuTemp")).toDouble(), 54.25);
        QCOMPARE(res.value(QStringLiteral("gpuTempAvailable")).toBool(), true);
        QCOMPARE(res.value(QStringLiteral("gpuTemp")).toDouble(), 62.0);
    }

    void testSensorsAmdTctlFallbackAndJunctionFallback() {
        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
        const QString hwmon = tmp.path() + QStringLiteral("/hwmon");

        writeFile(hwmon + QStringLiteral("/hwmon0/name"), "k10temp\n");
        writeFile(hwmon + QStringLiteral("/hwmon0/temp1_label"), "Tctl\n");
        writeFile(hwmon + QStringLiteral("/hwmon0/temp1_input"), "48500\n");

        writeFile(hwmon + QStringLiteral("/hwmon1/name"), "amdgpu\n");
        writeFile(hwmon + QStringLiteral("/hwmon1/temp1_label"), "junction\n");
        writeFile(hwmon + QStringLiteral("/hwmon1/temp1_input"), "68000\n");

        const QVariantMap res = SystemTelemetry::sampleSensorsFromHwmonRoot(hwmon, QStringLiteral("GENERIC"));
        QCOMPARE(res.value(QStringLiteral("cpuTempAvailable")).toBool(), true);
        QCOMPARE(res.value(QStringLiteral("cpuTemp")).toDouble(), 48.5);
        QCOMPARE(res.value(QStringLiteral("gpuTempAvailable")).toBool(), true);
        QCOMPARE(res.value(QStringLiteral("gpuTemp")).toDouble(), 68.0);
    }

    void testGenericGpuVramAndBusy() {
        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
        const QString drm = tmp.path() + QStringLiteral("/drm");

        writeFile(drm + QStringLiteral("/card0/device/gpu_busy_percent"), "45\n");
        writeFile(drm + QStringLiteral("/card0/device/mem_info_vram_used"), "1048576\n");
        writeFile(drm + QStringLiteral("/card0/device/mem_info_vram_total"), "4194304\n");
        writeFile(drm + QStringLiteral("/card0-DP-1/status"), "connected\n");

        QVERIFY(SystemTelemetry::hasDrmBusyPercentInDir(drm));
        const QVariantMap gpu = SystemTelemetry::sampleGenericGpuFromDir(drm);
        QCOMPARE(gpu.value(QStringLiteral("gpuPerc")).toDouble(), 0.45);
        QCOMPARE(gpu.value(QStringLiteral("vramUsed")).toDouble(), 1024.0);
        QCOMPARE(gpu.value(QStringLiteral("vramTotal")).toDouble(), 4096.0);
    }

    void testPowerSupplyAndHwmonFallback() {
        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
        const QString sys = tmp.path() + QStringLiteral("/sys_class");

        writeFile(sys + QStringLiteral("/power_supply/BAT0/current_now"), "2000000\n");
        writeFile(sys + QStringLiteral("/power_supply/BAT0/voltage_now"), "12000000\n");

        const QVariantMap p1 = SystemTelemetry::samplePowerFromSysRoot(sys);
        QCOMPARE(p1.value(QStringLiteral("powerAvailable")).toBool(), true);
        QCOMPARE(p1.value(QStringLiteral("powerWatts")).toDouble(), 24.0);

        QDir(sys + QStringLiteral("/power_supply")).removeRecursively();
        writeFile(sys + QStringLiteral("/hwmon/hwmon0/power1_average"), "15500000\n");

        const QVariantMap p2 = SystemTelemetry::samplePowerFromSysRoot(sys);
        QCOMPARE(p2.value(QStringLiteral("powerAvailable")).toBool(), true);
        QCOMPARE(p2.value(QStringLiteral("powerWatts")).toDouble(), 15.5);
    }

    void testDisksWalkCryptAndLvmAndSkipUnmountedOrZram() {
        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
        const QString sysBlock = tmp.path() + QStringLiteral("/sys_block");
        const QString realSysBlock = tmp.path() + QStringLiteral("/sys/block");

        // Real physical disks sda (unmounted), sdb (sdb1 + LUKS dm-0 -> LVM dm-1), nvme0n1, zram0.
        QDir().mkpath(realSysBlock + QStringLiteral("/sda/sda1"));
        QDir().mkpath(realSysBlock + QStringLiteral("/sdb/sdb1"));
        QDir().mkpath(realSysBlock + QStringLiteral("/sdb/sdb2"));
        QDir().mkpath(realSysBlock + QStringLiteral("/nvme0n1/nvme0n1p1"));
        QDir().mkpath(realSysBlock + QStringLiteral("/zram0"));
        QDir().mkpath(sysBlock);

        // Symlinks in /sys/class/block/<dev> -> real /sys/block/...
        QVERIFY(QFile::link(realSysBlock + QStringLiteral("/sda"), sysBlock + QStringLiteral("/sda")));
        QVERIFY(QFile::link(realSysBlock + QStringLiteral("/sda/sda1"), sysBlock + QStringLiteral("/sda1")));
        writeFile(realSysBlock + QStringLiteral("/sda/sda1/partition"), "1\n");

        QVERIFY(QFile::link(realSysBlock + QStringLiteral("/sdb"), sysBlock + QStringLiteral("/sdb")));
        QVERIFY(QFile::link(realSysBlock + QStringLiteral("/sdb/sdb1"), sysBlock + QStringLiteral("/sdb1")));
        writeFile(realSysBlock + QStringLiteral("/sdb/sdb1/partition"), "1\n");
        QVERIFY(QFile::link(realSysBlock + QStringLiteral("/sdb/sdb2"), sysBlock + QStringLiteral("/sdb2")));
        writeFile(realSysBlock + QStringLiteral("/sdb/sdb2/partition"), "2\n");

        // dm-0 (crypt) <- sdb2, dm-1 (lvm) <- dm-0
        QDir().mkpath(sysBlock + QStringLiteral("/dm-0/slaves"));
        QVERIFY(QFile::link(sysBlock + QStringLiteral("/sdb2"), sysBlock + QStringLiteral("/dm-0/slaves/sdb2")));
        QDir().mkpath(sysBlock + QStringLiteral("/dm-1/slaves"));
        QVERIFY(QFile::link(sysBlock + QStringLiteral("/dm-0"), sysBlock + QStringLiteral("/dm-1/slaves/dm-0")));

        QVERIFY(QFile::link(realSysBlock + QStringLiteral("/nvme0n1"), sysBlock + QStringLiteral("/nvme0n1")));
        QVERIFY(QFile::link(realSysBlock + QStringLiteral("/nvme0n1/nvme0n1p1"), sysBlock + QStringLiteral("/nvme0n1p1")));
        writeFile(realSysBlock + QStringLiteral("/nvme0n1/nvme0n1p1/partition"), "1\n");
        QVERIFY(QFile::link(realSysBlock + QStringLiteral("/zram0"), sysBlock + QStringLiteral("/zram0")));

        const QString mountsPath = tmp.path() + QStringLiteral("/mounts");
        const QByteArray procMounts =
            "/dev/disk/by-test/sdb1 /boot ext4 rw 0 0\n"
            "/dev/disk/by-test/dm-1 / ext4 rw 0 0\n"
            "/dev/disk/by-test/dm-1 /home btrfs rw 0 0\n"
            "/dev/disk/by-test/nvme0n1p1 /efi vfat rw 0 0\n"
            "/dev/zram0 none swap sw 0 0\n";
        writeFile(mountsPath, procMounts);

        const SystemTelemetry::StatFn statFn = [](const QString& mp) -> SystemTelemetry::DiskStat {
            if (mp == QLatin1String("/boot"))
                return {1000 * 1024ULL, 4000 * 1024ULL, 10, true};
            if (mp == QLatin1String("/") || mp == QLatin1String("/home"))
                return {3000 * 1024ULL, 8000 * 1024ULL, 11, true};
            if (mp == QLatin1String("/efi"))
                return {512 * 1024ULL, 1024 * 1024ULL, 12, true};
            return {};
        };

        const QVariantList disks = SystemTelemetry::sampleDisksFromProcAndSys(mountsPath, sysBlock, statFn);
        QCOMPARE(disks.size(), 2);
        QCOMPARE(disks[0].toMap().value(QStringLiteral("mount")).toString(), QStringLiteral("nvme0n1"));
        QCOMPARE(disks[0].toMap().value(QStringLiteral("perc")).toDouble(), 0.5);

        // sdb sums sdb1 (1000/4000 KiB) + dm-1 (3000/8000 KiB), deduplicating /home bind/subvol on dm-1!
        const QVariantMap sdb = disks[1].toMap();
        QCOMPARE(sdb.value(QStringLiteral("mount")).toString(), QStringLiteral("sdb"));
        QCOMPARE(sdb.value(QStringLiteral("used")).toDouble(), 4000.0);
        QCOMPARE(sdb.value(QStringLiteral("total")).toDouble(), 12000.0);
    }

    void testNetworkManagerHelpers() {
        QCOMPARE(NetworkManagerBackend::cidrToSubnetMask(24), QStringLiteral("255.255.255.0"));
        QCOMPARE(NetworkManagerBackend::cidrToSubnetMask(16), QStringLiteral("255.255.0.0"));
        QCOMPARE(NetworkManagerBackend::cidrToSubnetMask(0), QStringLiteral("0.0.0.0"));
        QCOMPARE(NetworkManagerBackend::cidrToSubnetMask(33), QString());

        QCOMPARE(NetworkManagerBackend::formatSecurityFlags(0x1, 0, 0x100), QStringLiteral("WPA2"));
        QCOMPARE(NetworkManagerBackend::formatSecurityFlags(0x1, 0, 0x400), QStringLiteral("WPA3"));
        QCOMPARE(NetworkManagerBackend::formatSecurityFlags(0x1, 0, 0), QStringLiteral("WEP"));
        QCOMPARE(NetworkManagerBackend::formatSecurityFlags(0, 0, 0), QString());

        QVERIFY(!NetworkManagerBackend::isNoSecretsDeviceReason(60, 0));
        QVERIFY(NetworkManagerBackend::isNoSecretsDeviceReason(120, 7));
        QVERIFY(!NetworkManagerBackend::isNoSecretsDeviceReason(120, 4));
        QVERIFY(NetworkManagerBackend::isNoSecretsActiveConnReason(4, 9));
        QVERIFY(!NetworkManagerBackend::isNoSecretsActiveConnReason(4, 6));
        QVERIFY(!NetworkManagerBackend::isNoSecretsActiveConnReason(4, 2));

        const NMConnectionMap wifi = NetworkManagerBackend::buildWifiConnectionMap(
            QStringLiteral("Cafe ☕"), QStringLiteral("s3cr3t"), QStringLiteral("aa:bb:cc:dd:ee:ff"), true);
        QCOMPARE(NetworkManagerBackend::extractSsidFromSettings(wifi), QStringLiteral("Cafe ☕"));
        QCOMPARE(wifi.value(QStringLiteral("802-11-wireless-security")).value(QStringLiteral("key-mgmt")).toString(),
            QStringLiteral("sae"));
        QCOMPARE(wifi.value(QStringLiteral("802-11-wireless")).value(QStringLiteral("bssid")).toByteArray().size(), 6);
    }
};

QTEST_MAIN(TestInternalBackends)
#include "test_internal_backends.moc"
