// Offscreen QtTest suite for the 5 experimental compositor backends
// (MangoWC, Sway, Scroll, MiracleWM, labwc) using mock IPC/env stubs.
// QML-level mock-IPC evidence only — no live compositor session claimed.
import QtQuick
import QtTest
import Quickshell
import Quickshell.I3
import qs.services.compositor

Item {
    id: root

    width: 320
    height: 240

    I3Backend {
        id: i3Backend
        variant: "sway"
        live: false
    }

    MangoBackend {
        id: mangoBackend
        live: false
    }

    LabwcBackend {
        id: labwcBackend
        live: false
    }

    TestCase {
        name: "CompositorBackends"

        function resetStubs() {
            Quickshell.envMap = ({});
            I3.socketPath = "";
            I3.dispatches = [];
            I3.workspaces.values = [];
            I3.monitors.values = [];
            i3Backend.variant = "sway";
            i3Backend.live = false;
            mangoBackend.live = false;
            mangoBackend.snapshotReceived = false;
            mangoBackend.tags = [];
            mangoBackend.clients = [];
            mangoBackend.monitors = [];
            labwcBackend.live = false;
        }

        function test_graceful_fallback_when_sockets_absent() {
            resetStubs();

            // Sway / Scroll / MiracleWM without sockets
            for (const variant of ["sway", "scroll", "miracle"]) {
                i3Backend.variant = variant;
                compare(i3Backend.backendId, variant);
                compare(i3Backend.detected, false);
                compare(i3Backend.available, false);
                compare(i3Backend.connected, false);
                compare(i3Backend.unavailableReason, "no-live-i3-socket");
                compare(i3Backend.workspacesForScreen({ name: "DP-1" }).length, 0);
                compare(i3Backend.allWindowSummaries().length, 0);
                compare(i3Backend.focusWorkspace({ name: "1" }), false);
                compare(i3Backend.dispatch("workspace 2"), false);
                compare(i3Backend.supports("workspaces"), false);
                compare(i3Backend.supports("specialWorkspaces"), false);
                compare(i3Backend.supports("windowRules"), false);
                compare(i3Backend.supports("liveWorkspaceMutations"), false);
                const unavail = i3Backend.unavailable("windowRules");
                compare(unavail.available, false);
                compare(unavail.backendId, variant);
                compare(unavail.reason, "no-live-i3-socket");
            }

            // Stale socket env var with live=false stays unavailable
            Quickshell.envMap = ({ SWAYSOCK: "/tmp/stale-sway.sock" });
            i3Backend.variant = "sway";
            i3Backend.live = false;
            compare(i3Backend.detected, true);
            compare(i3Backend.available, false);
            compare(i3Backend.unavailableReason, "i3-socket-not-live");

            // MangoWC without socket
            Quickshell.envMap = ({});
            compare(mangoBackend.detected, false);
            compare(mangoBackend.available, false);
            compare(mangoBackend.connected, false);
            compare(mangoBackend.unavailableReason, "no-live-mango-socket");
            compare(mangoBackend.workspacesForScreen({ name: "DP-1" }).length, 0);
            compare(mangoBackend.allWindowSummaries().length, 0);
            compare(mangoBackend.supports("tags"), false);
            compare(mangoBackend.supports("specialWorkspaces"), false);
            compare(mangoBackend.supports("windowRules"), false);
            compare(mangoBackend.supports("liveWorkspaceMutations"), false);

            // labwc without PID
            compare(labwcBackend.detected, false);
            compare(labwcBackend.available, false);
            compare(labwcBackend.connected, false);
            compare(labwcBackend.unavailableReason, "no-live-labwc-session");
            compare(labwcBackend.workspacesForScreen({ name: "DP-1" }).length, 0);
            compare(labwcBackend.allWindowSummaries().length, 0);
            compare(labwcBackend.focusWorkspace({ id: 1 }), false);
            compare(labwcBackend.supports("specialWorkspaces"), false);
            compare(labwcBackend.supports("windowRules"), false);
            compare(labwcBackend.supports("liveWorkspaceMutations"), false);
        }

        function test_i3_variants_mock_ipc_switching_urgent_outputs_and_caps() {
            resetStubs();

            const envVars = {
                sway: { SWAYSOCK: "/run/user/1000/sway-ipc.sock" },
                scroll: { SCROLLSOCK: "/run/user/1000/scroll-ipc.sock" },
                miracle: { MIRACLESOCK: "/run/user/1000/miracle-ipc.sock" }
            };

            let activatedCount = 0;
            const ws1 = {
                id: 1, name: "1", num: 1, focused: true, urgent: false,
                monitor: { name: "DP-1" },
                activate: function() { activatedCount++; }
            };
            const ws2 = {
                id: 2, name: "2", num: 2, focused: false, urgent: true,
                monitor: { name: "DP-1" }
            };
            const ws3 = {
                id: 3, name: "3", num: 3, focused: false, urgent: false,
                monitor: { name: "HDMI-A-1" }
            };

            for (const variant of ["sway", "scroll", "miracle"]) {
                Quickshell.envMap = envVars[variant];
                I3.socketPath = envVars[variant][Object.keys(envVars[variant])[0]];
                I3.dispatches = [];
                I3.workspaces.values = [ws1, ws2, ws3];
                I3.monitors.values = [{ name: "DP-1" }, { name: "HDMI-A-1" }];
                activatedCount = 0;

                i3Backend.variant = variant;
                i3Backend.live = true;

                compare(i3Backend.backendId, variant);
                compare(i3Backend.detected, true);
                compare(i3Backend.available, true);
                compare(i3Backend.connected, true);

                // Capability gating
                compare(i3Backend.supports("workspaces"), true);
                compare(i3Backend.supports("workspaceEvents"), true);
                compare(i3Backend.supports("workspaceFocus"), true);
                compare(i3Backend.supports("monitorPower"), true);
                compare(i3Backend.supports("dpms"), true);
                compare(i3Backend.supports("specialWorkspaces"), false);
                compare(i3Backend.supports("windowRules"), false);
                compare(i3Backend.supports("liveWorkspaceMutations"), false);
                compare(i3Backend.supports("tags"), false);

                // Output mapping & urgent state preservation
                const dp1 = i3Backend.workspacesForScreen({ name: "DP-1" });
                compare(dp1.length, 2);
                compare(dp1[0].name, "1");
                compare(dp1[0].focused, true);
                compare(dp1[1].name, "2");
                compare(dp1[1].urgent, true);

                const hdmi = i3Backend.workspacesForScreen({ name: "HDMI-A-1" });
                compare(hdmi.length, 1);
                compare(hdmi[0].name, "3");

                // Null screen stays safe
                compare(i3Backend.workspacesForScreen(null).length, 0);

                // Workspace switching via activate() and I3.dispatch()
                compare(i3Backend.focusWorkspace(ws1), true);
                compare(activatedCount, 1);
                compare(i3Backend.focusWorkspace(ws2), true);
                compare(I3.dispatches.length, 1);
                compare(I3.dispatches[0], "workspace 2");
                compare(i3Backend.focusWorkspace(null), false);

                // Honest empty window summaries
                compare(i3Backend.allWindowSummaries().length, 0);
            }
        }

        function test_mango_mock_ipc_tags_switching_urgent_outputs_and_caps() {
            resetStubs();

            Quickshell.envMap = ({ MANGO_INSTANCE_SIGNATURE: "/run/user/1000/mango-0.sock" });
            mangoBackend.live = true;

            // Live socket without snapshot stays unconnected and caps gated off
            compare(mangoBackend.detected, true);
            compare(mangoBackend.available, true);
            compare(mangoBackend.connected, false);
            compare(mangoBackend.unavailableReason, "mango-ipc-awaiting-snapshot");
            compare(mangoBackend.supports("tags"), false);

            // Malformed line never sets snapshotReceived
            mangoBackend.consumeLine("not-valid-json");
            mangoBackend.consumeLine(JSON.stringify({ unrelated: true }));
            compare(mangoBackend.connected, false);

            // Initial monitor + tag snapshot across two outputs
            mangoBackend.consumeLine(JSON.stringify({
                monitors: [
                    {
                        name: "DP-1",
                        focused: true,
                        layout: "tile",
                        tags: [
                            { id: 1, active: true, clients: 2 },
                            { id: 2, active: false, urgent: true, clients: 1 },
                            { id: 3, active: false, clients: 0 }
                        ]
                    },
                    {
                        name: "HDMI-A-1",
                        focused: false,
                        layout: "monocle",
                        tags: [
                            { id: 4, active: true, clients: 1 }
                        ]
                    }
                ]
            }));

            compare(mangoBackend.connected, true);
            compare(mangoBackend.supports("tags"), true);
            compare(mangoBackend.supports("workspaceEvents"), true);
            compare(mangoBackend.supports("windowEvents"), true);
            compare(mangoBackend.supports("windowGeometry"), true);
            compare(mangoBackend.supports("specialWorkspaces"), false);
            compare(mangoBackend.supports("windowRules"), false);
            compare(mangoBackend.supports("liveWorkspaceMutations"), false);
            compare(mangoBackend.supports("workspaceFocus"), false);

            // Output mapping + urgent state
            const dp1Tags = mangoBackend.workspacesForScreen({ name: "DP-1" });
            compare(dp1Tags.length, 3);
            compare(dp1Tags[0].active, true);
            compare(dp1Tags[0].occupied, true);
            compare(dp1Tags[1].urgent, true);
            compare(dp1Tags[2].occupied, false);

            const hdmiTags = mangoBackend.workspacesForScreen({ name: "HDMI-A-1" });
            compare(hdmiTags.length, 1);
            compare(hdmiTags[0].id, 4);
            compare(hdmiTags[0].active, true);

            // Tag switching delta (tag 1 -> tag 2, urgent cleared)
            mangoBackend.consumeLine(JSON.stringify({
                monitors: [
                    {
                        name: "DP-1",
                        focused: true,
                        layout: "tile",
                        tags: [
                            { id: 1, active: false, clients: 2 },
                            { id: 2, active: true, urgent: false, clients: 1 },
                            { id: 3, active: false, clients: 0 }
                        ]
                    }
                ]
            }));
            const switched = mangoBackend.workspacesForScreen({ name: "DP-1" });
            compare(switched[0].active, false);
            compare(switched[1].active, true);
            compare(switched[1].urgent, false);

            // Client snapshot feeds allWindowSummaries()
            mangoBackend.consumeLine(JSON.stringify({
                clients: [
                    { id: 42, app_id: "kitty", title: "nvim", tag: 2, output: "DP-1", focused: true, floating: false }
                ]
            }));
            const wins = mangoBackend.allWindowSummaries();
            compare(wins.length, 1);
            compare(wins[0].appClass, "kitty");
            compare(wins[0].workspaceId, 2);
            compare(wins[0].activated, true);

            // Read-only focusWorkspace remains honest false
            compare(mangoBackend.focusWorkspace({ id: 1 }), false);
        }

        function test_labwc_stays_honestly_unavailable_even_when_pid_live() {
            resetStubs();
            Quickshell.envMap = ({ LABWC_PID: "12345" });
            labwcBackend.live = true;

            compare(labwcBackend.backendId, "labwc");
            compare(labwcBackend.detected, true);
            compare(labwcBackend.available, false);
            compare(labwcBackend.connected, false);
            compare(labwcBackend.unavailableReason, "ext-workspace-unsupported-by-quickshell");
            compare(labwcBackend.supports("workspaces"), false);
            compare(labwcBackend.supports("specialWorkspaces"), false);
            compare(labwcBackend.supports("windowRules"), false);
            compare(labwcBackend.supports("liveWorkspaceMutations"), false);
            compare(labwcBackend.supports("extWorkspace"), false);
            compare(labwcBackend.workspacesForScreen({ name: "DP-1" }).length, 0);
            compare(labwcBackend.allWindowSummaries().length, 0);
            compare(labwcBackend.focusWorkspace({ id: 1 }), false);
            const unavail = labwcBackend.unavailable("specialWorkspaces");
            compare(unavail.available, false);
            compare(unavail.backendId, "labwc");
            compare(unavail.reason, "ext-workspace-unsupported-by-quickshell");
        }
    }
}
