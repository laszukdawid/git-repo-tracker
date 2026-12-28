import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "laszukdawid.git-repo-tracker"
  ipcTarget: "laszukdawid.git-repo-tracker"
  manageIpc: false

  // Properties injected by Omarchy's bar host (including inside bar.layout.tray).
  property string fixedEdge: "center"
  property bool inTraySection: false
  property bool underFullscreen: false
  readonly property bool vertical: bar ? bar.vertical : false

  // Visual preview override for `omarchy agent look plugin --set previewState=...`
  // Values: "", "synced", "behind", "behindMany", "dirty", "error", "missing".
  property string previewState: ""
  readonly property bool isPreview: previewState !== ""

  // Filter, sort, expansion, and keyboard cursor state.
  property string query: ""
  property string filterMode: "all" // "all" | "behind" | "dirty"
  property string sortMode: "behind" // "behind" | "name"
  property string expandedPath: ""
  property var collapsedGroups: ({})
  property int selectedRow: 0
  property bool cursorActive: false
  property double nowMs: Date.now()

  // Lazily built panel children exposed from KeyboardPanel.loadedContent.
  readonly property Item listFlick: panel.loadedContent ? panel.loadedContent.listFlick : null
  readonly property var rowRepeater: panel.loadedContent ? panel.loadedContent.rowRepeater : null
  readonly property Item searchField: panel.loadedContent ? panel.loadedContent.searchField : null
  readonly property var pointerGate: panel.loadedContent ? panel.loadedContent.pointerGate : null

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color accent: Commons.Color.accent
  readonly property color warning: Commons.Color.warning
  readonly property color dim: Qt.darker(foreground, 1.5)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property bool showCount: tracker.boolSetting("showCount", true)
  readonly property int displayTotal: {
    if (!isPreview) return tracker.total
    if (previewState === "missing") return 0
    return 12
  }
  readonly property int displayBehind: {
    if (!isPreview) return tracker.behind
    if (previewState === "behind") return 3
    if (previewState === "behindMany") return 120
    if (previewState === "error") return 2
    return 0
  }
  readonly property int displayDirty: {
    if (!isPreview) return tracker.dirtyCount
    if (previewState === "dirty") return 2
    return 0
  }
  readonly property int displayErrors: {
    if (!isPreview) return tracker.errorCount
    if (previewState === "error") return 1
    return 0
  }
  readonly property bool displayCliInstalled: {
    if (!isPreview) return tracker.cliInstalled
    return previewState !== "missing"
  }

  readonly property bool hasError: displayErrors > 0 || (!displayCliInstalled && (tracker.cliChecked || isPreview)) || tracker.lastError !== ""
  readonly property bool hasBehind: displayBehind > 0
  readonly property bool hasDirty: displayDirty > 0

  readonly property string barLabel: {
    if (vertical || !showCount) return ""
    if (!displayCliInstalled && (tracker.cliChecked || isPreview)) return "!"
    if (displayErrors > 0 && displayBehind === 0) return "!"
    if (displayBehind > 0) return Model.formatBadgeCount(displayBehind)
    return ""
  }

  readonly property color barIconColor: {
    if (hasError) return urgent
    if (hasBehind) return accent
    return barForeground
  }

  readonly property color barBadgeColor: {
    if (hasError) return urgent
    if (hasBehind) return accent
    if (hasDirty) return warning
    return "transparent"
  }

  readonly property bool showBarBadge: hasError || hasBehind || hasDirty

  readonly property string tooltipSummary: Model.tooltipText(
    {
      cliInstalled: displayCliInstalled || (!tracker.cliChecked && !isPreview),
      loading: !isPreview && tracker.loading,
      total: displayTotal,
      behind: displayBehind,
      errors: displayErrors,
      lastError: isPreview ? "" : tracker.lastError
    },
    function(k, fb) { return tr(k, fb) },
    function(k, n, one, other) { return tn(k, n, one, other) },
    function(v) { return Commons.I18n.formatNumber(v) }
  )

  readonly property var groupedRepos: root.opened
    ? Model.groupRepos(tracker.repos, tracker.roots, {
        query: query,
        filterMode: filterMode,
        sortMode: sortMode,
        homeDir: tracker.homeDir
      })
    : []

  readonly property var flatRows: Model.flattenGroups(groupedRepos, collapsedGroups)

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function tr(key, fallback) {
    var v = strings.t(key)
    return v === key ? fallback : v
  }

  function tn(key, count, one, other) {
    var v = strings.tn(key, count)
    return v === key ? (count === 1 ? one : other) : v
  }

  function formatRelative(iso) {
    return Model.relativeTime(
      iso,
      root.nowMs,
      function(k, fb) { return root.tr(k, fb) },
      function(v) { return Commons.I18n.formatNumber(v) }
    )
  }

  function heroMetaText() {
    if (!tracker.cliInstalled && tracker.cliChecked) return tr("meta.missingCli", "CLI not installed")
    if (tracker.updatingAll) return tr("meta.updatingAll", "Updating all repositories…")
    if (tracker.refreshing && tracker.total === 0) return tr("meta.refreshing", "Refreshing repositories…")
    if (tracker.behind > 0) {
      return tn("meta.behind", tracker.total, "%1 repo · %2 behind", "%1 repos · %2 behind")
        .replace("%1", Commons.I18n.formatNumber(tracker.total))
        .replace("%2", Commons.I18n.formatNumber(tracker.behind))
    }
    return tn("meta.upToDate", tracker.total, "%1 repo · up to date", "%1 repos · up to date")
      .replace("%1", Commons.I18n.formatNumber(tracker.total))
  }

  function groupStatusText(group) {
    if (!group) return ""
    var parts = []
    if (group.errors > 0) {
      parts.push(tn("group.errors", group.errors, "%1 error", "%1 errors").replace("%1", Commons.I18n.formatNumber(group.errors)))
    }
    if (group.behind > 0) {
      parts.push(tr("group.behind", "%1 behind").replace("%1", Commons.I18n.formatNumber(group.behind)))
    }
    if (group.dirty > 0) {
      parts.push(tr("group.dirty", "%1 dirty").replace("%1", Commons.I18n.formatNumber(group.dirty)))
    }
    return parts.length > 0 ? parts.join(" · ") : tr("group.upToDate", "up to date")
  }

  function clampSelection() {
    if (flatRows.length === 0) {
      selectedRow = 0
      return
    }
    if (selectedRow < 0) selectedRow = 0
    if (selectedRow >= flatRows.length) selectedRow = flatRows.length - 1
  }

  function currentRow() {
    if (selectedRow < 0 || selectedRow >= flatRows.length) return null
    return flatRows[selectedRow]
  }

  function moveCursor(dy) {
    if (flatRows.length === 0) return
    if (pointerGate) pointerGate.reset()
    if (!cursorActive) {
      cursorActive = true
      clampSelection()
      scrollSelectedIntoView()
      return
    }
    selectedRow = Math.max(0, Math.min(flatRows.length - 1, selectedRow + dy))
    scrollSelectedIntoView()
  }

  function scrollSelectedIntoView() {
    if (!listFlick || !rowRepeater || selectedRow < 0) return
    Qt.callLater(function() {
      if (!listFlick || !rowRepeater || selectedRow < 0 || selectedRow >= rowRepeater.count) return
      var item = rowRepeater.itemAt(selectedRow)
      if (!item) return
      var margin = Style.space(6)
      var pt = item.mapToItem(listFlick.contentItem, 0, 0)
      var top = pt.y
      var bottom = top + item.height
      var viewTop = listFlick.contentY
      var viewBottom = viewTop + listFlick.height
      var maxY = Math.max(0, listFlick.contentHeight - listFlick.height)
      if (top < viewTop + margin) listFlick.contentY = Math.max(0, top - margin)
      else if (bottom > viewBottom - margin) listFlick.contentY = Math.min(maxY, bottom + margin - listFlick.height)
    })
  }

  function toggleGroup(groupName) {
    var next = {}
    for (var k in collapsedGroups) {
      if (collapsedGroups[k] === true) next[k] = true
    }
    if (next[groupName]) delete next[groupName]
    else next[groupName] = true
    collapsedGroups = next
    clampSelection()
  }

  function pruneViewState() {
    var pruned = Model.pruneCollapsedGroups(collapsedGroups, tracker.repos, tracker.roots, tracker.homeDir)
    if (pruned.changed) collapsedGroups = pruned.map
    if (expandedPath !== "") {
      var found = false
      var list = tracker.repos || []
      for (var i = 0; i < list.length; i++) {
        if (list[i] && list[i].path === expandedPath) {
          found = true
          break
        }
      }
      if (!found) expandedPath = ""
    }
  }

  function toggleExpand(path) {
    if (!path) return
    if (expandedPath === path) {
      expandedPath = ""
      return
    }
    expandedPath = path
    tracker.ensureDetails(path)
  }

  function activateCurrentRow() {
    var row = currentRow()
    if (!row) return
    if (row.kind === "group") {
      toggleGroup(row.group.name)
    } else if (row.kind === "repo") {
      tracker.openRepo(row.repo.path)
    }
  }

  function toggleCurrentRowDetails(expandDir) {
    var row = currentRow()
    if (!row) return
    if (row.kind === "group") {
      if (expandDir === 0) toggleGroup(row.group.name)
      else if (expandDir > 0 && row.collapsed) toggleGroup(row.group.name)
      else if (expandDir < 0 && !row.collapsed) toggleGroup(row.group.name)
      return
    }
    if (row.kind === "repo") {
      if (expandDir === 0) toggleExpand(row.repo.path)
      else if (expandDir > 0 && expandedPath !== row.repo.path) toggleExpand(row.repo.path)
      else if (expandDir < 0 && expandedPath === row.repo.path) expandedPath = ""
    }
  }

  function pullCurrentRow() {
    var row = currentRow()
    if (row && row.kind === "repo" && row.repo.behind > 0) {
      tracker.pullRepo(row.repo.path)
    }
  }

  function toggleKeepFreshCurrentRow() {
    var row = currentRow()
    if (row && row.kind === "repo") {
      tracker.toggleKeepFresh(row.repo.path)
    }
  }

  onFlatRowsChanged: clampSelection()

  onOpenedChanged: {
    if (opened) {
      nowMs = Date.now()
      cursorActive = false
      if (pointerGate) pointerGate.allowInitialSample()
      if (listFlick) listFlick.contentY = 0
      Qt.callLater(function() {
        if (panel.loadedContent) panel.loadedContent.forceActiveFocus()
      })
    }
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  Service {
    id: tracker
    settings: root.settings
    panelOpen: root.opened
    strings: strings
    onReposChanged: root.pruneViewState()
    onRootsChanged: root.pruneViewState()
  }

  Timer {
    interval: 30000
    repeat: true
    running: root.opened
    onTriggered: root.nowMs = Date.now()
  }

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): string { tracker.refresh(false); return "ok" }
    function fetch(): string { tracker.refresh(true); return "ok" }
    function updateAll(): string { tracker.updateAll(); return "ok" }
    function status(): string {
      return JSON.stringify({
        total: tracker.total,
        behind: tracker.behind,
        dirty: tracker.dirtyCount,
        errors: tracker.errorCount
      })
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.hasError
    labelText: root.barLabel
    tooltipText: root.tooltipSummary

    iconComponent: Component {
      GitTrackerIcon {
        iconSize: 24
        strokeColor: root.barIconColor
        badgeColor: root.barBadgeColor
        showBadge: root.showBarBadge && root.barLabel === ""
        dimmed: !root.displayCliInstalled && (tracker.cliChecked || root.isPreview)
      }
    }

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        tracker.refresh(tracker.autoFetchEnabled)
      } else if (mouseButton === Qt.MiddleButton) {
        if (tracker.appInstalled) tracker.openFullApp()
        else tracker.refresh(false)
      } else {
        root.toggle()
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(580))

    content: PanelKeyCatcher {
      id: keyCatcher

      property alias listFlick: listFlick
      property alias rowRepeater: rowRepeater
      property alias searchField: searchField
      property alias pointerGate: pointerGate
      property bool _handledReturn: false

      readonly property real desiredListHeight: Math.min(
        Math.max(listColumn.implicitHeight, Style.space(52)),
        Style.space(370)
      )
      implicitHeight: headerSection.implicitHeight + desiredListHeight + footerSection.implicitHeight + Style.space(18)
      anchors.fill: parent
      blocked: searchField.activeFocus

      onMoveRequested: function(dx, dy) {
        if (dy !== 0) {
          root.moveCursor(dy)
        } else if (dx !== 0 && root.cursorActive) {
          root.toggleCurrentRowDetails(dx)
        }
      }
      onReturnRequested: {
        _handledReturn = true
        if (root.cursorActive) root.activateCurrentRow()
      }
      onActivateRequested: function() {
        if (_handledReturn) {
          _handledReturn = false
          return
        }
        if (root.cursorActive) root.toggleCurrentRowDetails(0)
      }
      onCloseRequested: {
        if (root.query !== "") {
          root.query = ""
        } else if (root.expandedPath !== "") {
          root.expandedPath = ""
        } else {
          root.close()
        }
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "/") {
          searchField.forceActiveFocus()
        } else if (t === "r" || t === "R") {
          tracker.refresh(tracker.autoFetchEnabled)
        } else if (t === "u" || t === "U") {
          tracker.updateAll()
        } else if (t === "p" || t === "P") {
          if (root.cursorActive) root.pullCurrentRow()
        } else if (t === "f" || t === "F") {
          if (root.cursorActive) root.toggleKeepFreshCurrentRow()
        }
      }

      PointerMoveGate {
        id: pointerGate
        referenceItem: listFlick
      }

      ColumnLayout {
        anchors.fill: parent
        spacing: Style.space(9)

        Column {
          id: headerSection
          Layout.fillWidth: true
          spacing: Style.space(10)

          PanelHero {
            id: hero
            width: parent.width
            title: root.tr("title", "Git Repo Tracker")
            meta: root.heroMetaText()
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconComponent: Component {
              GitTrackerIcon {
                iconSize: Style.font.display
                strokeColor: root.hasError ? root.urgent : (root.hasBehind ? root.accent : root.foreground)
                badgeColor: root.barBadgeColor
                showBadge: root.showBarBadge
              }
            }
            trailingControl: Component {
              Row {
                spacing: Style.space(4)

                PanelActionButton {
                  iconText: "󰑐"
                  tooltipText: root.tr("action.refresh", "Refresh now")
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  enabled: tracker.cliInstalled && !tracker.refreshing
                  onClicked: tracker.refresh(tracker.autoFetchEnabled)
                }

                PanelActionButton {
                  iconText: "󰇚"
                  tooltipText: root.tr("action.updateAll", "Update all behind repositories")
                  foreground: root.hasBehind ? root.accent : root.foreground
                  hoverColor: root.accent
                  fontFamily: root.fontFamily
                  enabled: tracker.cliInstalled && !tracker.updatingAll
                  onClicked: tracker.updateAll()
                }

                PanelActionButton {
                  iconText: "󰒓"
                  tooltipText: root.tr("action.settings", "Settings")
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onClicked: {
                    tracker.openSettings()
                    root.close()
                  }
                }

                PanelActionButton {
                  visible: tracker.appInstalled
                  iconText: "󰏌"
                  tooltipText: root.tr("action.openApp", "Open full app")
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onClicked: {
                    tracker.openFullApp()
                    root.close()
                  }
                }
              }
            }
          }

          RowLayout {
            visible: tracker.cliInstalled
            width: parent.width
            spacing: Style.space(6)

            TextField {
              id: searchField
              Layout.fillWidth: true
              foreground: root.foreground
              placeholderText: root.tr("search.placeholder", "Search repositories…")
              text: root.query
              trailingPadding: clearSearchBtn.visible ? Style.space(26) : 0
              onTextChanged: {
                if (root.query !== text) root.query = text
              }
              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                  if (root.query !== "") {
                    root.query = ""
                  } else {
                    keyCatcher.forceActiveFocus()
                    root.close()
                  }
                  event.accepted = true
                } else if (event.key === Qt.Key_Down) {
                  keyCatcher.forceActiveFocus()
                  root.cursorActive = true
                  root.selectedRow = 0
                  root.scrollSelectedIntoView()
                  event.accepted = true
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                  keyCatcher.forceActiveFocus()
                  for (var i = 0; i < root.flatRows.length; i++) {
                    if (root.flatRows[i].kind === "repo") {
                      tracker.openRepo(root.flatRows[i].repo.path)
                      break
                    }
                  }
                  event.accepted = true
                }
              }

              PanelActionButton {
                id: clearSearchBtn
                visible: root.query !== ""
                anchors.right: parent.right
                anchors.rightMargin: Style.space(3)
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰅖"
                size: Style.space(20)
                fontSize: Style.font.caption
                foreground: root.dim
                fontFamily: root.fontFamily
                onClicked: {
                  root.query = ""
                  searchField.forceActiveFocus()
                }
              }
            }
          }

          RowLayout {
            visible: tracker.cliInstalled
            width: parent.width
            spacing: Style.space(4)

            Button {
              text: root.tr("filter.all", "All")
              selected: root.filterMode === "all"
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(4)
              onClicked: root.filterMode = "all"
            }

            Button {
              text: tracker.behind > 0
                ? root.tr("filter.behind", "Behind") + " " + Commons.I18n.formatNumber(tracker.behind)
                : root.tr("filter.behind", "Behind")
              selected: root.filterMode === "behind"
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(4)
              onClicked: root.filterMode = "behind"
            }

            Button {
              text: tracker.dirtyCount > 0
                ? root.tr("filter.dirty", "Dirty") + " " + Commons.I18n.formatNumber(tracker.dirtyCount)
                : root.tr("filter.dirty", "Dirty")
              selected: root.filterMode === "dirty"
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(4)
              onClicked: root.filterMode = "dirty"
            }

            Item { Layout.fillWidth: true }

            Button {
              text: root.sortMode === "behind"
                ? root.tr("sort.outdated", "Outdated")
                : root.tr("sort.name", "A–Z")
              bordered: true
              foreground: root.dim
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(4)
              onClicked: root.sortMode = (root.sortMode === "behind" ? "name" : "behind")
            }
          }

          Text {
            visible: tracker.actionStatus !== "" || tracker.lastError !== ""
            width: parent.width
            textFormat: Text.PlainText
            text: tracker.actionStatus !== "" ? tracker.actionStatus : tracker.lastError
            color: tracker.actionStatus === "" && tracker.lastError !== "" ? root.urgent : root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          PanelSeparator {
            foreground: root.foreground
          }
        }

        Flickable {
          id: listFlick
          Layout.fillWidth: true
          Layout.fillHeight: true
          contentWidth: width
          contentHeight: listColumn.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          WheelScroll {
            flickable: listFlick
            gate: pointerGate
          }

          Column {
            id: listColumn
            width: listFlick.width
            spacing: Style.space(4)

            // Missing CLI empty state.
            CursorSurface {
              visible: tracker.cliChecked && !tracker.cliInstalled
              width: parent.width
              bordered: true
              foreground: root.foreground
              implicitHeight: missingCol.implicitHeight + Style.space(18)

              Column {
                id: missingCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Style.space(10)
                spacing: Style.space(6)

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: root.tr("missing.title", "git-repo-tracker-cli not found")
                  color: root.urgent
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  wrapMode: Text.WordWrap
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: root.tr("missing.help", "Install git-repo-tracker-cli into ~/.local/bin (from github.com/laszukdawid/git-repo-tracker) and click Retry.")
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  wrapMode: Text.WordWrap
                }

                Button {
                  text: root.tr("action.retry", "Retry")
                  bordered: true
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  fontSize: Style.font.bodySmall
                  onClicked: tracker.resolveBinaries()
                }
              }
            }

            // Empty / no-matches state.
            Text {
              visible: tracker.cliInstalled && !tracker.loading && root.flatRows.length === 0
              width: parent.width
              topPadding: Style.space(14)
              bottomPadding: Style.space(14)
              textFormat: Text.PlainText
              text: root.query !== "" || root.filterMode !== "all"
                ? root.tr("empty.noMatches", "No matching repositories.")
                : root.tr("empty.noRepos", "No repositories found — check your roots in Settings.")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.WordWrap
            }

            Repeater {
              id: rowRepeater
              model: root.flatRows

              Loader {
                required property var modelData
                required property int index
                width: listColumn.width
                sourceComponent: modelData.kind === "group" ? groupRowComp : repoRowComp
                onLoaded: {
                  item.rowData = Qt.binding(function() { return modelData })
                  item.rowIndex = Qt.binding(function() { return index })
                }
              }
            }
          }
        }

        Column {
          id: footerSection
          Layout.fillWidth: true
          spacing: Style.space(6)

          PanelSeparator {
            foreground: root.foreground
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.tn("footer.summary", tracker.total, "%1 repo · %2 behind", "%1 repos · %2 behind")
                .replace("%1", Commons.I18n.formatNumber(tracker.total))
                .replace("%2", Commons.I18n.formatNumber(tracker.behind))
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            Text {
              textFormat: Text.PlainText
              text: root.tn("footer.roots", root.groupedRepos.length, "%1 root", "%1 roots")
                .replace("%1", Commons.I18n.formatNumber(root.groupedRepos.length))
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
    }
  }

  Component {
    id: groupRowComp

    CursorSurface {
      id: groupSurface
      property var rowData: null
      property int rowIndex: 0
      readonly property var group: rowData ? rowData.group : null
      readonly property bool collapsed: rowData ? rowData.collapsed === true : false

      hasCursor: root.cursorActive && root.selectedRow === rowIndex
      foreground: root.foreground
      implicitHeight: groupContent.implicitHeight + Style.space(8)

      MouseArea {
        id: groupMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: function(mouse) {
          if (root.pointerGate && !root.pointerGate.moved(groupMouse, mouse)) return
          root.cursorActive = true
          root.selectedRow = groupSurface.rowIndex
        }
        onClicked: {
          if (groupSurface.group) root.toggleGroup(groupSurface.group.name)
        }
      }

      RowLayout {
        id: groupContent
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: groupSurface.collapsed
            ? (Commons.I18n.rightToLeft ? "\u{F0141}" : "󰅂")
            : "󰅀"
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        PanelSectionHeader {
          text: groupSurface.group ? groupSurface.group.name : ""
          foreground: root.foreground
          fontFamily: root.fontFamily
          elide: Text.ElideMiddle
          Layout.maximumWidth: parent.width * 0.55
        }

        Text {
          textFormat: Text.PlainText
          text: groupSurface.group
            ? Commons.I18n.formatNumber(groupSurface.group.count)
            : ""
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        Item { Layout.fillWidth: true }

        Text {
          textFormat: Text.PlainText
          text: groupSurface.group ? root.groupStatusText(groupSurface.group) : ""
          color: groupSurface.group && groupSurface.group.errors > 0
            ? root.urgent
            : (groupSurface.group && (groupSurface.group.behind > 0 || groupSurface.group.dirty > 0) ? root.accent : root.dim)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }
  }

  Component {
    id: repoRowComp

    CursorSurface {
      id: repoSurface
      property var rowData: null
      property int rowIndex: 0
      readonly property var repo: rowData ? rowData.repo : null
      readonly property string repoPath: repo ? repo.path : ""
      readonly property string statusKind: Model.repoStatusKind(repo)
      readonly property bool isExpanded: repoPath !== "" && root.expandedPath === repoPath
      readonly property bool isPulling: repoPath !== "" && tracker.isPulling(repoPath)
      readonly property var detailState: repoPath !== "" ? (tracker.detailsByPath[repoPath] || null) : null
      readonly property bool rowHot: root.cursorActive && root.selectedRow === rowIndex

      hasCursor: rowHot
      current: isExpanded
      foreground: root.foreground
      implicitHeight: rowOuter.implicitHeight + Style.space(10)

      MouseArea {
        id: repoMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: function(mouse) {
          if (root.pointerGate && !root.pointerGate.moved(repoMouse, mouse)) return
          root.cursorActive = true
          root.selectedRow = repoSurface.rowIndex
        }
        onClicked: {
          if (repoSurface.repoPath !== "") root.toggleExpand(repoSurface.repoPath)
        }
      }

      Column {
        id: rowOuter
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        spacing: Style.space(6)

        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          // Status glyph.
          Text {
            textFormat: Text.PlainText
            text: {
              if (repoSurface.statusKind === "error") return "󰗖"
              if (repoSurface.statusKind === "dirty") return "󰧞"
              if (repoSurface.statusKind === "behind") return "󰁅"
              return "󰄬"
            }
            color: {
              if (repoSurface.statusKind === "error") return root.urgent
              if (repoSurface.statusKind === "dirty") return root.warning
              if (repoSurface.statusKind === "behind") return root.accent
              return root.dim
            }
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            Layout.alignment: Qt.AlignVCenter
          }

          // Name + branch.
          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(1)

            RowLayout {
              Layout.fillWidth: true
              spacing: Style.space(6)

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: repoSurface.repo ? repoSurface.repo.name : ""
                color: repoSurface.statusKind === "synced" ? root.dim : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: repoSurface.statusKind !== "synced"
                elide: Text.ElideRight
              }

              Text {
                visible: !!repoSurface.repo && repoSurface.repo.keepFresh === true
                textFormat: Text.PlainText
                text: "󰓦"
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: Style.space(6)

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: repoSurface.repo && repoSurface.repo.branch !== "" ? repoSurface.repo.branch : "—"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }

              Text {
                visible: !!repoSurface.repo && (repoSurface.repo.linesAdded > 0 || repoSurface.repo.linesDeleted > 0)
                textFormat: Text.PlainText
                text: repoSurface.repo
                  ? "+" + Commons.I18n.formatNumber(repoSurface.repo.linesAdded) + "/-" + Commons.I18n.formatNumber(repoSurface.repo.linesDeleted)
                  : ""
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }

          // Compact status metrics (hidden while action buttons take focus on hover/cursor if space is tight, or shown alongside).
          Row {
            visible: !repoSurface.isPulling && !repoSurface.rowHot && !repoSurface.isExpanded
            spacing: Style.space(6)
            Layout.alignment: Qt.AlignVCenter

            Text {
              visible: !!repoSurface.repo && repoSurface.repo.behind > 0
              textFormat: Text.PlainText
              text: "↓" + Commons.I18n.formatNumber(repoSurface.repo ? repoSurface.repo.behind : 0)
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            Text {
              visible: !!repoSurface.repo && repoSurface.repo.ahead > 0
              textFormat: Text.PlainText
              text: "↑" + Commons.I18n.formatNumber(repoSurface.repo ? repoSurface.repo.ahead : 0)
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }

            Text {
              visible: !!repoSurface.repo && repoSurface.repo.dirty
              textFormat: Text.PlainText
              text: root.tr("status.dirty", "dirty")
              color: root.warning
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // Pulling label.
          Text {
            visible: repoSurface.isPulling
            textFormat: Text.PlainText
            text: root.tr("status.pulling", "Pulling…")
            color: root.accent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            Layout.alignment: Qt.AlignVCenter
          }

          // Hover / active row inline action buttons.
          Row {
            visible: !repoSurface.isPulling && (repoSurface.rowHot || repoSurface.isExpanded)
            spacing: Style.space(2)
            Layout.alignment: Qt.AlignVCenter

            PanelActionButton {
              visible: !!repoSurface.repo && repoSurface.repo.behind > 0
              iconText: "󰇚"
              tooltipText: root.tr("action.pull", "Pull (fast-forward)")
              foreground: root.accent
              hoverColor: root.accent
              fontFamily: root.fontFamily
              onClicked: tracker.pullRepo(repoSurface.repoPath)
            }

            PanelActionButton {
              visible: !!repoSurface.repo && repoSurface.repo.behind === 0
              iconText: "󰓦"
              tooltipText: repoSurface.repo && repoSurface.repo.keepFresh
                ? root.tr("action.keepFreshOff", "Stop keeping fresh")
                : root.tr("action.keepFreshOn", "Keep fresh (auto fast-forward)")
              foreground: repoSurface.repo && repoSurface.repo.keepFresh ? root.accent : root.dim
              hoverColor: root.accent
              fontFamily: root.fontFamily
              onClicked: tracker.toggleKeepFresh(repoSurface.repoPath)
            }

            PanelActionButton {
              iconText: "󰷏"
              tooltipText: root.tr("action.openRepo", "Open repository")
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: tracker.openRepo(repoSurface.repoPath)
            }
          }
        }

        // Inline expanded detail view.
        Column {
          visible: repoSurface.isExpanded
          width: parent.width - Style.space(22)
          x: LayoutMirroring.enabled ? 0 : Style.space(22)
          spacing: Style.space(4)

          Text {
            visible: !!repoSurface.repo && Model.repoHasError(repoSurface.repo)
            width: parent.width
            textFormat: Text.PlainText
            text: repoSurface.repo && repoSurface.repo.fetchErr !== ""
              ? root.tr("detail.fetchError", "Fetch error: %1").replace("%1", repoSurface.repo.fetchErr)
              : (repoSurface.repo && repoSurface.repo.err !== ""
                  ? root.tr("detail.statusError", "Status error: %1").replace("%1", repoSurface.repo.err)
                  : "")
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: {
              if (!repoSurface.repo) return ""
              var p = Model.collapseHome(repoSurface.repo.path, tracker.homeDir)
              if (repoSurface.repo.behind > 0) {
                p += " · " + root.tn("detail.behind", repoSurface.repo.behind, "behind %1 commit", "behind %1 commits")
                  .replace("%1", Commons.I18n.formatNumber(repoSurface.repo.behind))
              }
              return p
            }
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideMiddle
          }

          Text {
            visible: !!repoSurface.repo && Model.dirtyBreakdown(repoSurface.repo) !== ""
            width: parent.width
            textFormat: Text.PlainText
            text: root.tr("detail.dirty", "Working tree: %1").replace("%1", Model.dirtyBreakdown(repoSurface.repo))
            color: root.warning
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            visible: !repoSurface.detailState || repoSurface.detailState.loading
            width: parent.width
            textFormat: Text.PlainText
            text: root.tr("detail.loading", "Loading commit details…")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            visible: !!repoSurface.detailState && !repoSurface.detailState.loading && repoSurface.detailState.error !== ""
            width: parent.width
            textFormat: Text.PlainText
            text: repoSurface.detailState ? repoSurface.detailState.error : ""
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Column {
            visible: !!repoSurface.detailState && !repoSurface.detailState.loading && !!repoSurface.detailState.detail
            width: parent.width
            spacing: Style.space(2)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.tr("detail.local", "Local %1").replace("%1", repoSurface.repo && repoSurface.repo.branch ? repoSurface.repo.branch : "—")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: {
                var d = repoSurface.detailState ? repoSurface.detailState.detail : null
                if (!d || !d.localHash) return "—"
                return d.localHash + " · " + root.formatRelative(d.localTime)
              }
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }

            Text {
              visible: !!(repoSurface.detailState && repoSurface.detailState.detail && repoSurface.detailState.detail.localMsg)
              width: parent.width
              textFormat: Text.PlainText
              text: repoSurface.detailState && repoSurface.detailState.detail ? repoSurface.detailState.detail.localMsg : ""
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            Text {
              topPadding: Style.space(2)
              width: parent.width
              textFormat: Text.PlainText
              text: root.tr("detail.origin", "Origin %1").replace("%1", (repoSurface.detailState && repoSurface.detailState.detail && repoSurface.detailState.detail.originRef) || "—")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: {
                var d = repoSurface.detailState ? repoSurface.detailState.detail : null
                if (!d || !d.originHash) return "—"
                return d.originHash + " · " + root.formatRelative(d.originTime)
              }
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }

            Text {
              visible: !!(repoSurface.detailState && repoSurface.detailState.detail && repoSurface.detailState.detail.originMsg)
              width: parent.width
              textFormat: Text.PlainText
              text: repoSurface.detailState && repoSurface.detailState.detail ? repoSurface.detailState.detail.originMsg : ""
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }
        }
      }
    }
  }
}
