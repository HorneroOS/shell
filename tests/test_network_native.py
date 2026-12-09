"""Native Quickshell.Networking + Qt6 D-Bus NetworkManager integration (shell#735)."""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NETWORK = (ROOT / "services" / "Network.qml").read_text(encoding="utf-8")
STATUS_ICONS = (ROOT / "modules" / "bar" / "components" / "StatusIcons.qml").read_text(encoding="utf-8")
CPP_BACKEND = (ROOT / "plugin" / "src" / "Hornero" / "Internal" / "networkmanagerbackend.cpp").read_text(encoding="utf-8")


def test_network_service_wires_quickshell_networking_and_dbus_backend():
    assert "import Quickshell.Networking" in NETWORK
    assert "import Hornero.Internal" in NETWORK
    assert "NetworkManagerBackend {" in NETWORK
    assert "Networking.backend !== NetworkBackendType.None" in NETWORK
    assert "Networking.wifiEnabled" in NETWORK
    assert "Networking.devices.values" in NETWORK
    assert "DeviceType.Wifi" in NETWORK
    assert "DeviceType.Wired" in NETWORK
    assert "scannerEnabled" in NETWORK
    assert "WifiSecurityType" in NETWORK
    assert "ConnectionState" in NETWORK


def test_nmcli_wrapper_retired_with_zero_cli_spawning():
    assert not (ROOT / "services" / "Nmcli.qml").exists()
    assert "Nmcli" not in NETWORK
    assert 'command: ["nmcli"' not in NETWORK
    assert "org.freedesktop.NetworkManager" in CPP_BACKEND
    assert "QProcess" not in CPP_BACKEND
    assert '"nmcli"' not in CPP_BACKEND.lower()
    for fn in ("enableWifi", "toggleWifi", "rescanWifi", "disconnectFromNetwork", "hasSavedProfile"):
        idx = NETWORK.index(f"function {fn}(")
        body = NETWORK[idx:idx + 450]
        assert "root.nativeAvailable" in body, fn


def test_network_service_delegates_profiles_passwords_and_details_to_dbus():
    assert "nmBackend.connectToNetwork(" in NETWORK
    assert "nmBackend.forgetNetwork(" in NETWORK
    assert "nmBackend.getDeviceDetails(" in NETWORK
    assert "nmBackend.loadSavedConnections()" in NETWORK


def test_status_icons_consumes_reactive_network_service():
    assert "Network.activeEthernet" in STATUS_ICONS
    assert "Network.active" in STATUS_ICONS
    assert "Nmcli." not in STATUS_ICONS
