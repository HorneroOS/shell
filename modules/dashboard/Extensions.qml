import qs.config
import qs.modules.plugins
import QtQuick

// Dashboard Extensions tab: community plugins that declare
// `placement: "dashboard"`, rendered as cards. The loading and fault
// isolation live in modules/plugins/PluginDashboardCards.qml.
PluginDashboardCards {
    property int paneWidth: Math.round(Math.max(720, Math.min(1400, Config.dashboard.paneWidth)) * Math.max(0.75, Math.min(1.35, Config.dashboard.scale)))

    implicitWidth: paneWidth
}
