pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "TailscaleModel.js" as Model

// Tailscale state and actions (port of Omarchy's tailscale service, without Hyprland or
// omarchy-* calls). Polls `tailscale status --json --peers=false` every 30 s while no panel
// is open (light; every 5 minutes while tailscaled is not running), and the full status, the Mullvad exit-node list and the account list
// every 5 s while one is (panelOpen > 0, set through wantDetails()).
//
// State
//   installed (tailscale on PATH), daemonRunning (tailscaled answers), running,
//   active (optimistic while a toggle is in flight), needsLogin, backendState,
//   statusText, selfName, selfDnsName, selfIp, tailnet, fileSharing, authUrl
//   peers: [{ id, name, dnsName, ip, ips, online, os, exitNodeOption, exitNode, mullvad,
//     taildrop }] (Mullvad nodes excluded), peersLoaded
//   exitNodes (tailnet exit nodes, same shape), mullvadNodes, mullvadRegions
//     ([{ value: ip, label, description, ip, active }]), currentExitNode (row or null)
//   accounts: [{ id, nickname, tailnet, account, selected, label }], selectedAccountId,
//     selectedAccountLabel, switchingAccountId, renamingAccountId, settingExitNodeId
//   operatorNeeded (the last command was refused for lack of operator rights),
//   busy, actionStatus (a short transient line), lastError
// Actions
//   refresh(), wantDetails(on), up() (opens the login page when one is needed), down(),
//   toggle(), login(), setExitNode(rowOrNull), setExitNodeIp(ip), switchAccount(id),
//   renameAccount(id, nickname), authorizeOperator() (terminal), startDaemon() (terminal),
//   sendFiles(peer) (bin/mercury-tailscale-send with the file picker), copyText(t),
//   copyPeer(peer, "ip" | "name" | "dns"), osIcon(os)
// IPC target `tailscale`: status, up, down, toggle, refresh, login, exitNode <ip|"">.
Singleton {
  id: root

  readonly property string binDir: Quickshell.shellDir + "/../bin/"

  property bool installed: Util.has("tailscale")
  property bool daemonRunning: true
  property bool running: false
  property int desired: -1
  readonly property bool active: root.desired === -1 ? root.running : root.desired === 1
  property bool needsLogin: false
  property string backendState: "Unknown"
  property string selfName: ""
  property string selfDnsName: ""
  property string selfIp: ""
  property string selfUserId: ""
  property string tailnet: ""
  property bool fileSharing: false
  property string authUrl: ""
  property var peers: []
  property bool peersLoaded: false
  property var exitNodes: []
  property var mullvadNodes: []
  property var mullvadRegions: []
  property var currentExitNode: null
  property string exitNodeIp: ""
  property var accounts: []
  property string selectedAccountId: ""
  property string selectedAccountLabel: ""
  property string switchingAccountId: ""
  property string renamingAccountId: ""
  property string settingExitNodeId: ""
  property bool operatorNeeded: false
  property string actionStatus: ""
  property string lastError: ""
  property int actionsRunning: 0
  readonly property bool busy: root.actionsRunning > 0

  readonly property string statusText: {
    if (!root.installed) return "Not installed"
    if (!root.daemonRunning) return "Service not running"
    if (root.needsLogin) return "Needs login"
    if (root.running) return "Connected"
    if (root.backendState === "Stopped") return "Disconnected"
    return root.backendState === "Unknown" ? "Checking" : root.backendState
  }

  // Panels add 1 while open.
  property int panelOpen: 0
  property string peersSig: ""
  property string accountsSig: ""
  property bool statusBusy: false
  property bool loginInProgress: false
  property bool loginUrlOpened: false

  function wantDetails(on) {
    root.panelOpen = Math.max(0, root.panelOpen + (on ? 1 : -1))
    if (on) root.refresh()
  }

  function osIcon(os) {
    return Model.osIcon(os)
  }

  // --- polling ------------------------------------------------------------------

  function refresh() {
    if (!root.installed) return
    var full = root.panelOpen > 0
    if (!root.statusBusy) {
      root.statusBusy = true
      let argv = full ? ["tailscale", "status", "--json"] : ["tailscale", "status", "--json", "--peers=false"]
      root.captureBoth(argv, function(out, err, code) {
        root.statusBusy = false
        root.applyStatus(out, err, code, full)
      })
    }
    if (full && root.daemonRunning) {
      root.captureBoth(["tailscale", "exit-node", "list"], function(out, err, code) {
        if (code !== 0) return
        root.mullvadNodes = Model.parseExitNodeList(out)
        root.mullvadRegions = Model.mullvadRegions(root.mullvadNodes)
      })
      root.captureBoth(["tailscale", "switch", "--list", "--json"], function(out, err, code) {
        if (code !== 0) {
          if (Model.isAccessDenied(err)) root.operatorNeeded = true
          return
        }
        var parsed = Model.parseAccounts(out)
        var sig = JSON.stringify(parsed)
        if (sig === root.accountsSig) return
        root.accountsSig = sig
        root.accounts = parsed.accounts
        root.selectedAccountId = parsed.selectedAccountId
        root.selectedAccountLabel = parsed.selectedAccountLabel
      })
    }
  }

  function applyStatus(out, err, code, full) {
    var parsed = Model.parseStatus(out)
    if (!parsed.ok || parsed.unavailable) {
      let daemonDown = /tailscaled|doesn't appear to be running|connect: no such file|connection refused/i.test(err)
      root.daemonRunning = !daemonDown
      root.running = false
      root.needsLogin = false
      root.backendState = daemonDown ? "NoDaemon" : "Unknown"
      root.desired = -1
      root.peers = []
      root.exitNodes = []
      root.peersLoaded = false
      root.currentExitNode = null
      return
    }
    root.daemonRunning = true
    root.backendState = parsed.backendState
    root.running = parsed.running
    if (root.desired !== -1 && root.running === (root.desired === 1)) root.desired = -1
    root.needsLogin = parsed.needsLogin
    root.authUrl = parsed.authUrl
    if (root.needsLogin && root.loginInProgress && !root.loginUrlOpened && root.authUrl !== "") root.openAuthUrl(root.authUrl)
    if (root.running) {
      root.loginInProgress = false
      root.loginUrlOpened = false
    }
    root.selfName = parsed.selfName
    root.selfDnsName = parsed.selfDnsName
    root.selfIp = parsed.selfIp
    root.selfUserId = parsed.selfUserId
    root.tailnet = parsed.tailnet
    root.fileSharing = parsed.fileSharing
    root.exitNodeIp = parsed.exitNodeIp
    if (full) {
      let sig = JSON.stringify([parsed.peers, parsed.exitNodes, parsed.currentExitNode])
      if (sig !== root.peersSig) {
        root.peersSig = sig
        root.peers = parsed.running ? parsed.peers : []
        root.exitNodes = parsed.running ? parsed.exitNodes : []
        root.currentExitNode = parsed.currentExitNode
      }
      root.peersLoaded = parsed.running
    } else if (!parsed.running) {
      root.peers = []
      root.exitNodes = []
      root.peersLoaded = false
      root.currentExitNode = null
    }
  }

  // Runs argv and hands back stdout and stderr separately.
  function captureBoth(argv, done) {
    captureComponent.createObject(root, { command: argv, done: done })
  }

  property Component captureComponent: Component {
    Process {
      id: proc
      // Starts on creation.
      running: true
      property var done: null
      property string out: ""
      property string err: ""
      property int code: -1
      property int pending: 3
      property bool started: false

      // A command that cannot start gets no exited or stream signals: finish as code 127.
      onStarted: proc.started = true
      onRunningChanged: {
        if (proc.running || proc.started || proc.pending <= 0) return
        proc.code = 127
        proc.pending = 1
        proc.step()
      }

      function step() {
        proc.pending--
        if (proc.pending > 0) return
        try {
          if (proc.done) proc.done(proc.out, proc.err, proc.code)
        } finally {
          proc.destroy()
        }
      }

      stdout: StdioCollector {
        onStreamFinished: {
          proc.out = text
          proc.step()
        }
      }
      stderr: StdioCollector {
        onStreamFinished: {
          proc.err = text
          proc.step()
        }
      }
      onExited: (exitCode) => {
        proc.code = exitCode
        proc.step()
      }
    }
  }

  // Runs a changing command; on failure keeps its message, and notices a missing operator.
  function runAction(argv, label, after) {
    root.actionsRunning++
    root.lastError = ""
    if (label) root.actionStatus = label
    root.captureBoth(argv, function(out, err, code) {
      root.actionsRunning = Math.max(0, root.actionsRunning - 1)
      if (code !== 0) {
        let message = Model.elide(err || out || "tailscale failed")
        if (Model.isAccessDenied(message)) {
          root.operatorNeeded = true
          message = "Tailscale needs you as its operator: choose \"Allow without sudo\""
        }
        root.lastError = message
        root.desired = -1
      } else {
        root.operatorNeeded = false
      }
      root.actionStatus = ""
      if (after) after(code === 0, out, err)
      delayedRefresh.restart()
    })
  }

  // --- actions --------------------------------------------------------------------

  function up() {
    if (!root.installed) return
    if (root.needsLogin && /^https?:\/\//.test(root.authUrl)) {
      root.loginUrlOpened = false
      root.openAuthUrl(root.authUrl)
      return
    }
    root.login()
  }

  // `tailscale up`; a login URL it prints is opened in the browser.
  function login() {
    if (!root.installed || loginProc.running) return
    root.loginInProgress = root.needsLogin
    root.loginUrlOpened = false
    if (!root.needsLogin) root.desired = 1
    root.actionStatus = root.needsLogin ? "Starting login..." : ""
    root.lastError = ""
    loginProc.text = ""
    loginProc.running = true
    loginTimeout.restart()
  }

  function down() {
    if (!root.installed) return
    root.desired = 0
    root.runAction(["tailscale", "down"], "")
  }

  function toggle() {
    if (root.active) root.down()
    else root.up()
  }

  function openAuthUrl(text) {
    if (root.loginUrlOpened) return true
    var match = String(text || "").match(/https?:\/\/\S+/)
    if (!match) return false
    root.loginUrlOpened = true
    root.loginInProgress = false
    root.desired = -1
    root.actionStatus = "Opened the login page"
    statusClear.restart()
    Util.run(["xdg-open", match[0]])
    return true
  }

  Process {
    id: loginProc
    property string text: ""
    command: ["tailscale", "up"]
    stdout: SplitParser {
      onRead: (line) => {
        loginProc.text += line + "\n"
        root.openAuthUrl(line)
      }
    }
    stderr: SplitParser {
      onRead: (line) => {
        loginProc.text += line + "\n"
        root.openAuthUrl(line)
      }
    }
    onExited: (code) => {
      loginTimeout.stop()
      if (code !== 0 && !root.loginUrlOpened) {
        let message = Model.elide(loginProc.text || "tailscale up failed")
        if (Model.isAccessDenied(message)) {
          root.operatorNeeded = true
          message = "Tailscale needs you as its operator: choose \"Allow without sudo\""
        }
        root.lastError = message
        root.desired = -1
      }
      root.actionStatus = ""
      root.loginInProgress = false
      delayedRefresh.restart()
    }
  }

  Timer {
    id: loginTimeout
    interval: 15000
    onTriggered: {
      if (!root.loginInProgress || root.loginUrlOpened) return
      if (!root.openAuthUrl(root.authUrl)) root.actionStatus = "No login link yet; try again"
    }
  }

  // Exit node: a peer row or a Mullvad node (both carry ip), or null for none.
  function setExitNode(row) {
    if (!root.running) return
    var target = row && !row.exitNode ? String(row.ip || "") : ""
    if (row && !row.exitNode && target === "") return
    root.settingExitNodeId = row ? String(row.id || target) : "none"
    root.runAction(["tailscale", "set", "--exit-node=" + target], "", function() {
      root.settingExitNodeId = ""
    })
  }

  function setExitNodeIp(ip) {
    var value = String(ip || "")
    if (value !== "" && !/^[0-9a-fA-F.:]+$/.test(value)) return
    root.settingExitNodeId = value === "" ? "none" : value
    root.runAction(["tailscale", "set", "--exit-node=" + value], "", function() {
      root.settingExitNodeId = ""
    })
  }

  function switchAccount(id) {
    var value = String(id || "")
    if (value === "" || value === root.selectedAccountId || root.switchingAccountId !== "") return
    root.switchingAccountId = value
    root.runAction(["tailscale", "switch", value], "", function(ok) {
      root.switchingAccountId = ""
      root.accountsSig = ""
    })
  }

  function renameAccount(id, nickname) {
    var name = String(nickname || "").trim()
    if (String(id || "") === "" || name === "" || root.renamingAccountId !== "") return
    root.renamingAccountId = String(id)
    root.runAction([root.binDir + "mercury-tailscale-rename", String(id), name], "", function() {
      root.renamingAccountId = ""
      root.accountsSig = ""
    })
  }

  function runInTerminal(title, argv) {
    Util.run(["xdg-terminal-exec", "--title=" + title, "-e", "bash", "-c",
      '"$@"; echo; read -r -p "Press Enter to close " _', "bash"].concat(argv))
  }

  // Makes this user a Tailscale operator (sudo once, in a terminal).
  function authorizeOperator() {
    root.runInTerminal("Tailscale operator", [root.binDir + "mercury-tailscale-operator"])
    operatorRecheck.restart()
  }

  function startDaemon() {
    root.runInTerminal("Start Tailscale", ["sudo", "systemctl", "enable", "--now", "tailscaled"])
    operatorRecheck.restart()
  }

  function sendFiles(peer) {
    var address = Model.peerAddress(peer)
    if (address === "") return
    Util.run([root.binDir + "mercury-tailscale-send", address])
  }

  function copyText(text) {
    if (text) Util.run(["wl-copy", "--", String(text)])
  }

  function copyPeer(peer, what) {
    if (!peer) return
    var value = what === "name" ? peer.name : (what === "dns" ? peer.dnsName : peer.ip)
    if (!value) return
    root.copyText(value)
    root.actionStatus = "Copied " + value
    statusClear.restart()
  }

  // --- timers -------------------------------------------------------------------------

  // With tailscaled stopped, each poll waits about 2 s for the socket and then fails, so the
  // closed-panel poll backs off to 5 minutes. startDaemon() re-checks quickly by itself
  // (operatorRecheck), and opening the panel polls every 5 s.
  Timer {
    interval: root.panelOpen > 0 ? 5000 : (root.daemonRunning ? 30000 : 300000)
    running: root.installed
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  // After boot, tailscaled may come up after the first poll: poll quickly for a while.
  Timer {
    id: startupRamp
    property int ticks: 0
    interval: 2000
    repeat: true
    running: root.installed
    onTriggered: {
      startupRamp.ticks++
      if (root.running || startupRamp.ticks >= 15) startupRamp.running = false
      else root.refresh()
    }
  }

  Timer {
    id: delayedRefresh
    interval: 600
    onTriggered: root.refresh()
  }

  // Re-checks a few times after a terminal step that may have fixed things.
  Timer {
    id: operatorRecheck
    property int ticks: 0
    interval: 4000
    repeat: true
    onRunningChanged: if (operatorRecheck.running) operatorRecheck.ticks = 0
    onTriggered: {
      operatorRecheck.ticks++
      root.operatorNeeded = false
      root.accountsSig = ""
      root.refresh()
      if (operatorRecheck.ticks >= 15) operatorRecheck.running = false
    }
  }

  Timer {
    id: statusClear
    interval: 2200
    onTriggered: root.actionStatus = ""
  }

  onInstalledChanged: if (root.installed) root.refresh()

  IpcHandler {
    target: "tailscale"

    function status(): string {
      return JSON.stringify({
        installed: root.installed, running: root.running, state: root.backendState,
        name: root.selfName, ip: root.selfIp, exitNode: root.exitNodeIp, account: root.selectedAccountLabel
      })
    }
    function up(): void { root.up() }
    function down(): void { root.down() }
    function toggle(): void { root.toggle() }
    function refresh(): void { root.refresh() }
    function login(): void { root.login() }
    function exitNode(ip: string): void { root.setExitNodeIp(ip) }
  }
}
