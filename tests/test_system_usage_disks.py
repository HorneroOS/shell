"""Native C++ SystemTelemetry disk/sysfs probing (shell#464, shell#735).

Physical disk aggregation walks `/sys/class/block/<dev>` (`partition` and
`slaves` for LUKS/LVM/RAID) without spawning `lsblk`. Full behavioral cases
run in C++ QtTest (`tests/internal/test_internal_backends.cpp` -> `internal-unit`).
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
QML_SRC = (ROOT / "services/SystemUsage.qml").read_text(encoding="utf-8")
CPP_SRC = (ROOT / "plugin/src/Hornero/Internal/systemtelemetry.cpp").read_text(encoding="utf-8")
UNIT_SRC = (ROOT / "tests/internal/test_internal_backends.cpp").read_text(encoding="utf-8")


def test_system_usage_uses_native_telemetry_without_lsblk_or_sensors_cli():
    assert "import Hornero.Internal" in QML_SRC
    assert "SystemTelemetry {" in QML_SRC
    assert "telemetry.sampleDisks()" in QML_SRC
    assert "telemetry.sampleSensors(" in QML_SRC
    assert "telemetry.samplePower()" in QML_SRC
    assert "telemetry.sampleGenericGpu()" in QML_SRC
    assert "lsblk" not in QML_SRC
    assert 'command: ["sensors"]' not in QML_SRC


def test_native_disk_probe_walks_partitions_and_slaves_for_crypt_lvm():
    assert "resolveRootDisksForBlock" in CPP_SRC
    assert '"partition"' in CPP_SRC
    assert '"slaves"' in CPP_SRC
    assert "zram" in CPP_SRC and "loop" in CPP_SRC
    assert "testDisksWalkCryptAndLvmAndSkipUnmountedOrZram" in UNIT_SRC
