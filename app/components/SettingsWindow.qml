pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import "../services"

FloatingWindow {
    id: root

    required property var theme
    property var draft: null
    property var defaults: null
    property string revision: ""
    property var visionStatus: ({})
    property string errorMessage: ""
    property bool saving: false
    property bool dirty: false
    property int currentPage: 0
    property string confirmAction: ""
    readonly property var monitorChoices: Quickshell.screens.map(screen => screen.name)
    property var pages: [
        { label: "General", description: "Shelf and appearance", icon: "preferences-system", terms: "edge monitor display follow paste theme appearance" },
        { label: "History", description: "Retention and storage", icon: "document-open-recent", terms: "history retention storage budget expiry" },
        { label: "Capture", description: "Limits and exclusions", icon: "edit-paste", terms: "capture mime limit excluded applications binary" },
        { label: "Previews", description: "Links and network", icon: "internet-web-browser", terms: "url preview network metadata links" },
        { label: "Plugins", description: "Extension permissions", icon: "application-x-addon", terms: "plugins permission network" },
        { label: "Image search", description: "OCR and object detection", icon: "image-x-generic", terms: "vision image ocr object detection index search" }
    ]

    signal closeRequested
    signal previewChanged(var config)

    title: `Yobu Settings — ${pages[currentPage].label}`
    visible: true
    implicitWidth: 940
    implicitHeight: 700
    minimumSize: Qt.size(760, 560)
    color: theme.surfaceLow

    function clone(value) { return JSON.parse(JSON.stringify(value)); }
    function load() {
        dirty = false;
        errorMessage = "";
        settingsRequest.send({ method: "settings_get" });
    }
    function setValue(section, key, value) {
        if (!draft)
            return;
        if (section === "")
            draft[key] = value;
        else {
            draft[section][key] = value;
            if (section === "capture" && key === "event_hard_limit_mib") {
                for (const limit of ["text_limit_mib", "html_limit_mib", "image_limit_mib", "uri_list_limit_mib"])
                    draft.capture[limit] = Math.min(draft.capture[limit], value);
            }
        }
        markChanged();
    }
    function markChanged() {
        if (!draft)
            return;
        draftChanged();
        dirty = true;
        previewChanged(clone(draft));
    }
    function save() {
        if (!draft)
            return;
        dirty = true;
        applyChanges();
    }
    function applyChanges() {
        if (!draft || !dirty)
            return;
        if (settingsUpdate.busy)
            return;
        dirty = false;
        saving = true;
        errorMessage = "";
        settingsUpdate.send({ method: "settings_update", params: { config: draft, base_revision: revision } });
    }
    function visionCommand(action, id) {
        visionRequest.send({ method: "vision_command", params: { action, id: id ?? null } });
    }
    function pageMatches(page, query) {
        const needle = query.trim().toLowerCase();
        return needle === "" || `${page.label} ${page.description} ${page.terms}`.toLowerCase().includes(needle);
    }

    Component.onCompleted: load()
    onVisibleChanged: visible ? load() : closeRequested()

    Timer {
        interval: 1000
        running: root.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: activityRequest.send({ method: "vision_activity", params: { active: true } })
    }

    DaemonRequest { id: activityRequest }
    DaemonRequest {
        id: settingsRequest
        onCompleted: (ok, data, message) => {
            if (ok) {
                root.draft = root.clone(data.config);
                root.defaults = root.clone(data.defaults);
                root.revision = data.revision ?? "";
                root.visionStatus = data.visionStatus ?? {};
                root.previewChanged(root.clone(root.draft));
            } else {
                root.errorMessage = message;
            }
        }
    }
    DaemonRequest {
        id: settingsUpdate
        onCompleted: (ok, data, message) => {
            root.saving = false;
            if (ok) {
                root.revision = data.revision ?? root.revision;
                root.errorMessage = "";
            } else {
                root.dirty = true;
                root.errorMessage = message;
            }
        }
    }
    DaemonRequest {
        id: visionRequest
        onCompleted: (ok, data, message) => {
            if (!ok)
                root.errorMessage = message;
            root.load();
        }
    }

    component YobuButton: Rectangle {
        id: button
        required property string label
        property bool filled: false
        property bool danger: false
        signal clicked

        implicitWidth: buttonLabel.implicitWidth + 28
        implicitHeight: 38
        radius: 19
        opacity: enabled ? 1 : 0.45
        color: danger ? (buttonMouse.containsMouse ? Qt.alpha(root.theme.error, 0.24) : Qt.alpha(root.theme.error, 0.12))
                      : filled ? (buttonMouse.containsMouse ? Qt.lighter(root.theme.primary, 1.08) : root.theme.primary)
                               : (buttonMouse.containsMouse ? root.theme.surfaceHigh : Qt.alpha(root.theme.surfaceHigh, 0.72))
        border.width: filled ? 0 : 1
        border.color: danger ? Qt.alpha(root.theme.error, 0.5) : root.theme.outline

        Text {
            id: buttonLabel
            anchors.centerIn: parent
            text: button.label
            color: button.filled ? root.theme.primaryText : button.danger ? root.theme.error : root.theme.text
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }
        MouseArea {
            id: buttonMouse
            anchors.fill: parent
            enabled: button.enabled
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    component SettingGroup: Rectangle {
        default property alias rows: groupColumn.data
        Layout.fillWidth: true
        implicitHeight: groupColumn.implicitHeight + 12
        radius: 22
        color: Qt.alpha(root.theme.surfaceHigh, 0.70)
        border.width: 1
        border.color: Qt.alpha(root.theme.outline, 0.75)

        ColumnLayout {
            id: groupColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: 6
            spacing: 2
        }
    }

    component SettingToggle: Rectangle {
        id: toggleRow
        required property string label
        required property bool checked
        property string detail: ""
        property bool available: true
        signal toggled(bool value)

        Layout.fillWidth: true
        implicitHeight: detail === "" ? 56 : 70
        radius: 17
        color: rowMouse.containsMouse ? Qt.alpha(root.theme.primary, 0.08) : "transparent"
        opacity: available ? 1 : 0.48

        Column {
            anchors.left: parent.left
            anchors.right: switchTrack.left
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text { width: parent.width; text: toggleRow.label; color: root.theme.text; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight }
            Text { width: parent.width; visible: toggleRow.detail !== ""; text: toggleRow.detail; color: root.theme.muted; font.pixelSize: 10; wrapMode: Text.Wrap }
        }
        Rectangle {
            id: switchTrack
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            width: 48
            height: 28
            radius: 14
            color: toggleRow.checked ? root.theme.primary : root.theme.surface
            border.width: toggleRow.checked ? 0 : 1
            border.color: root.theme.outline
            Rectangle {
                width: 20; height: 20; radius: 10
                x: toggleRow.checked ? parent.width - width - 4 : 4
                anchors.verticalCenter: parent.verticalCenter
                color: toggleRow.checked ? root.theme.primaryText : root.theme.muted
                Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }
            Behavior on color { ColorAnimation { duration: 130 } }
        }
        MouseArea {
            id: rowMouse
            anchors.fill: parent
            enabled: toggleRow.available
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: toggleRow.toggled(!toggleRow.checked)
        }
    }

    component NumberSetting: Rectangle {
        id: numberRow
        required property string label
        required property int value
        property int from: 1
        property int to: 1000
        property string suffix: ""
        signal changed(int value)

        Layout.fillWidth: true
        implicitHeight: 60
        radius: 17
        color: "transparent"
        Text { anchors.left: parent.left; anchors.leftMargin: 16; anchors.verticalCenter: parent.verticalCenter; text: numberRow.label; color: root.theme.text; font.pixelSize: 13; font.weight: Font.Medium }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Rectangle {
                width: 32; height: 32; radius: 16; color: minusMouse.containsMouse ? Qt.alpha(root.theme.primary, 0.15) : root.theme.surface
                Text { anchors.centerIn: parent; text: "−"; color: root.theme.text; font.pixelSize: 18 }
                MouseArea { id: minusMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: numberRow.changed(Math.max(numberRow.from, numberRow.value - 1)) }
            }
            Rectangle {
                width: 86; height: 32; radius: 12; color: root.theme.surface; border.width: 1; border.color: valueInput.activeFocus ? root.theme.primary : root.theme.outline
                TextInput {
                    id: valueInput
                    anchors.fill: parent
                    anchors.margins: 7
                    text: `${numberRow.value}${numberRow.suffix === "" ? "" : ` ${numberRow.suffix}`}`
                    color: root.theme.text
                    font.pixelSize: 11
                    horizontalAlignment: TextInput.AlignHCenter
                    verticalAlignment: TextInput.AlignVCenter
                    selectByMouse: true
                    onEditingFinished: {
                        const parsed = parseInt(text);
                        if (!isNaN(parsed))
                            numberRow.changed(Math.max(numberRow.from, Math.min(numberRow.to, parsed)));
                        text = `${numberRow.value}${numberRow.suffix === "" ? "" : ` ${numberRow.suffix}`}`;
                    }
                }
            }
            Rectangle {
                width: 32; height: 32; radius: 16; color: plusMouse.containsMouse ? Qt.alpha(root.theme.primary, 0.15) : root.theme.surface
                Text { anchors.centerIn: parent; text: "+"; color: root.theme.text; font.pixelSize: 17 }
                MouseArea { id: plusMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: numberRow.changed(Math.min(numberRow.to, numberRow.value + 1)) }
            }
        }
    }

    component ChoiceSetting: Rectangle {
        id: choiceRow
        required property string label
        required property var choices
        required property string selected
        property bool available: true
        signal picked(string value)

        Layout.fillWidth: true
        implicitHeight: 62
        radius: 17
        color: "transparent"
        opacity: available ? 1 : 0.45
        Text { anchors.left: parent.left; anchors.leftMargin: 16; anchors.verticalCenter: parent.verticalCenter; text: choiceRow.label; color: root.theme.text; font.pixelSize: 13; font.weight: Font.Medium }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            Repeater {
                model: choiceRow.choices
                Rectangle {
                    id: choice
                    required property string modelData
                    implicitWidth: choiceText.implicitWidth + 22
                    height: 34
                    radius: 17
                    color: choice.modelData === choiceRow.selected ? root.theme.primary : choiceMouse.containsMouse ? root.theme.surfaceHigh : root.theme.surface
                    Text { id: choiceText; anchors.centerIn: parent; text: choice.modelData; color: choice.modelData === choiceRow.selected ? root.theme.primaryText : root.theme.text; font.pixelSize: 11; font.weight: Font.DemiBold; textFormat: Text.PlainText }
                    MouseArea { id: choiceMouse; anchors.fill: parent; enabled: choiceRow.available; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: choiceRow.picked(choice.modelData) }
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
            }
        }
    }

    component PageHeading: ColumnLayout {
        required property string heading
        required property string description
        Layout.fillWidth: true
        spacing: 4
        Text { Layout.fillWidth: true; text: parent.heading; color: root.theme.text; font.pixelSize: 28; font.weight: Font.Bold }
        Text { Layout.fillWidth: true; text: parent.description; color: root.theme.muted; font.pixelSize: 12 }
    }

    Rectangle {
        anchors.fill: parent
        color: root.theme.surfaceLow

        RowLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 20

            Rectangle {
                Layout.preferredWidth: 270
                Layout.fillHeight: true
                radius: 28
                color: Qt.alpha(root.theme.surfaceHigh, 0.55)
                border.width: 1
                border.color: Qt.alpha(root.theme.outline, 0.7)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.margins: 4
                        Rectangle {
                            width: 44; height: 44; radius: 15; color: root.theme.primary
                            Text { anchors.centerIn: parent; text: "よ"; color: root.theme.primaryText; font.pixelSize: 21; font.weight: Font.Bold }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text { text: "Yobu"; color: root.theme.text; font.pixelSize: 18; font.weight: Font.Bold }
                            Text { text: "Settings"; color: root.theme.muted; font.pixelSize: 11 }
                        }
                        Rectangle {
                            width: 36; height: 36; radius: 18; color: closeMouse.containsMouse ? Qt.alpha(root.theme.error, 0.16) : "transparent"
                            Text { anchors.centerIn: parent; text: "×"; color: closeMouse.containsMouse ? root.theme.error : root.theme.text; font.pixelSize: 22 }
                            MouseArea { id: closeMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.closeRequested() }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 46
                        radius: 17
                        color: root.theme.surfaceLowest
                        border.width: 1
                        border.color: searchInput.activeFocus ? root.theme.primary : root.theme.outline
                        Image { anchors.left: parent.left; anchors.leftMargin: 14; anchors.verticalCenter: parent.verticalCenter; width: 16; height: 16; source: Quickshell.iconPath("system-search", "edit-find"); sourceSize.width: 16; sourceSize.height: 16 }
                        TextInput {
                            id: searchInput
                            anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 42; anchors.rightMargin: 12
                            color: root.theme.text; font.pixelSize: 12; selectByMouse: true; clip: true
                            Text { anchors.verticalCenter: parent.verticalCenter; visible: searchInput.text === ""; text: "Search settings"; color: root.theme.muted; font.pixelSize: 12 }
                            onTextChanged: {
                                for (let index = 0; index < root.pages.length; ++index) {
                                    if (root.pageMatches(root.pages[index], text)) {
                                        root.currentPage = index;
                                        break;
                                    }
                                }
                            }
                        }
                    }

                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: navColumn.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        ColumnLayout {
                            id: navColumn
                            width: parent.width
                            spacing: 4
                            Repeater {
                                model: root.pages
                                Rectangle {
                                    id: navItem
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: visible ? 64 : 0
                                    visible: root.pageMatches(modelData, searchInput.text)
                                    radius: root.currentPage === index ? 24 : 17
                                    color: root.currentPage === index ? root.theme.secondaryContainer : navMouse.containsMouse ? Qt.alpha(root.theme.surfaceHigh, 0.9) : "transparent"
                                    Rectangle {
                                        anchors.left: parent.left; anchors.leftMargin: 9; anchors.verticalCenter: parent.verticalCenter
                                        width: 40; height: 40; radius: 20
                                        color: root.currentPage === navItem.index ? root.theme.primary : root.theme.surface
                                        Image { id: navIcon; anchors.centerIn: parent; width: 19; height: 19; visible: false; source: Quickshell.iconPath(navItem.modelData.icon, "preferences-system"); sourceSize.width: 19; sourceSize.height: 19 }
                                        MultiEffect { anchors.fill: navIcon; source: navIcon; colorization: 1; colorizationColor: root.currentPage === navItem.index ? root.theme.primaryText : root.theme.muted }
                                    }
                                    Column {
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 60; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1
                                        Text { width: parent.width; text: navItem.modelData.label; color: root.theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                        Text { width: parent.width; text: navItem.modelData.description; color: root.theme.muted; font.pixelSize: 10; elide: Text.ElideRight }
                                    }
                                    MouseArea { id: navMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.currentPage = navItem.index; searchInput.text = ""; } }
                                    Behavior on radius { NumberAnimation { duration: 140 } }
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                }
                            }
                        }
                    }

                    Text { Layout.fillWidth: true; Layout.margins: 5; text: "Offline · encrypted · provider-neutral"; color: root.theme.muted; font.pixelSize: 9; horizontalAlignment: Text.AlignHCenter }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 12

                Rectangle {
                    Layout.fillWidth: true
                    visible: root.errorMessage !== ""
                    implicitHeight: errorText.implicitHeight + 20
                    radius: 14
                    color: Qt.alpha(root.theme.error, 0.14)
                    border.width: 1
                    border.color: Qt.alpha(root.theme.error, 0.45)
                    Text { id: errorText; anchors.fill: parent; anchors.margins: 10; text: root.errorMessage; color: root.theme.error; wrapMode: Text.Wrap; font.pixelSize: 11 }
                }

                Flickable {
                    id: pageFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentHeight: pageColumn.implicitHeight + 24
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    flickDeceleration: 5000

                    ColumnLayout {
                        id: pageColumn
                        width: pageFlick.width - 14
                        spacing: 14
                        visible: root.draft !== null

                        ColumnLayout {
                            Layout.fillWidth: true; visible: root.currentPage === 0; spacing: 14
                            PageHeading { heading: "General"; description: "Choose how the shelf opens and follows your desktop style." }
                            SettingGroup {
                                ChoiceSetting { label: "Shelf edge"; choices: ["left", "right", "top", "bottom"]; selected: root.draft?.edge ?? "right"; onPicked: value => root.setValue("", "edge", value) }
                                SettingToggle { label: "Follow focused monitor"; detail: "Open on the monitor that was focused when Yobu was invoked."; checked: root.draft?.follow_focused_monitor ?? true; onToggled: value => root.setValue("", "follow_focused_monitor", value) }
                                ChoiceSetting { label: "Monitor"; choices: root.monitorChoices; available: !(root.draft?.follow_focused_monitor ?? true); selected: root.draft?.monitor || root.monitorChoices[0] || ""; onPicked: value => root.setValue("", "monitor", value) }
                                SettingToggle { label: "Direct paste"; detail: "Paste immediately after selecting an item."; checked: root.draft?.direct_paste ?? true; onToggled: value => root.setValue("", "direct_paste", value) }
                                ChoiceSetting { label: "Theme source"; choices: ["auto", "caelestia", "builtin"]; selected: root.draft?.theme_source ?? "auto"; onPicked: value => root.setValue("", "theme_source", value) }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true; visible: root.currentPage === 1; spacing: 14
                            PageHeading { heading: "History"; description: "Bound retention, item count, disk use, and temporary placeholders." }
                            SettingGroup {
                                NumberSetting { label: "Retention"; suffix: "days"; from: 1; to: 3650; value: root.draft?.retention_days ?? 30; onChanged: value => root.setValue("", "retention_days", value) }
                                NumberSetting { label: "Maximum unpinned items"; from: 1; to: 100000; value: root.draft?.max_unpinned_items ?? 1000; onChanged: value => root.setValue("", "max_unpinned_items", value) }
                                NumberSetting { label: "Soft storage budget"; suffix: "MiB"; from: 16; to: 8192; value: root.draft?.soft_budget_mib ?? 256; onChanged: value => root.setValue("", "soft_budget_mib", value) }
                                NumberSetting { label: "Oversize placeholder expiry"; suffix: "hours"; from: 1; to: 168; value: root.draft?.oversize_expiry_hours ?? 24; onChanged: value => root.setValue("", "oversize_expiry_hours", value) }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true; visible: root.currentPage === 2; spacing: 14
                            PageHeading { heading: "Capture"; description: "Set bounded MIME limits and applications that Yobu must ignore." }
                            SettingGroup {
                                NumberSetting { label: "Plain text"; suffix: "MiB"; from: 1; to: root.draft?.capture?.event_hard_limit_mib ?? 32; value: root.draft?.capture?.text_limit_mib ?? 2; onChanged: value => root.setValue("capture", "text_limit_mib", value) }
                                NumberSetting { label: "HTML"; suffix: "MiB"; from: 1; to: root.draft?.capture?.event_hard_limit_mib ?? 32; value: root.draft?.capture?.html_limit_mib ?? 2; onChanged: value => root.setValue("capture", "html_limit_mib", value) }
                                NumberSetting { label: "Compressed images"; suffix: "MiB"; from: 1; to: root.draft?.capture?.event_hard_limit_mib ?? 32; value: root.draft?.capture?.image_limit_mib ?? 25; onChanged: value => root.setValue("capture", "image_limit_mib", value) }
                                NumberSetting { label: "URI lists"; suffix: "MiB"; from: 1; to: root.draft?.capture?.event_hard_limit_mib ?? 32; value: root.draft?.capture?.uri_list_limit_mib ?? 1; onChanged: value => root.setValue("capture", "uri_list_limit_mib", value) }
                                NumberSetting { label: "Normal event hard limit"; suffix: "MiB"; from: 1; to: 32; value: root.draft?.capture?.event_hard_limit_mib ?? 32; onChanged: value => root.setValue("capture", "event_hard_limit_mib", value) }
                            }
                            SettingGroup {
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 150; radius: 17; color: "transparent"
                                    Text { anchors.left: parent.left; anchors.top: parent.top; anchors.leftMargin: 16; anchors.topMargin: 12; text: "Excluded application IDs"; color: root.theme.text; font.pixelSize: 13; font.weight: Font.Medium }
                                    Text { anchors.left: parent.left; anchors.top: parent.top; anchors.leftMargin: 16; anchors.topMargin: 33; text: "One application ID per line"; color: root.theme.muted; font.pixelSize: 10 }
                                    Rectangle {
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
                                        anchors.leftMargin: 16; anchors.rightMargin: 16; anchors.topMargin: 56; anchors.bottomMargin: 12
                                        radius: 13; color: root.theme.surface; border.width: 1; border.color: excludedApps.activeFocus ? root.theme.primary : root.theme.outline
                                        TextEdit {
                                            id: excludedApps
                                            anchors.fill: parent; anchors.margins: 10
                                            text: (root.draft?.capture?.excluded_apps ?? []).join("\n")
                                            color: root.theme.text; font.pixelSize: 11; font.family: "monospace"; selectByMouse: true; clip: true
                                            onActiveFocusChanged: if (!activeFocus) root.setValue("capture", "excluded_apps", text.split(/\r?\n/).map(value => value.trim()).filter(Boolean))
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true; visible: root.currentPage === 3; spacing: 14
                            PageHeading { heading: "Previews"; description: "Control local link cards and the separately permissioned metadata helper." }
                            SettingGroup {
                                SettingToggle { label: "Enable URL preview cards"; checked: root.draft?.url_preview?.enabled ?? true; onToggled: value => root.setValue("url_preview", "enabled", value) }
                                SettingToggle { label: "Show raw URL"; checked: root.draft?.url_preview?.show_raw_url ?? true; onToggled: value => root.setValue("url_preview", "show_raw_url", value) }
                                SettingToggle { label: "Show site badge"; checked: root.draft?.url_preview?.show_site_badge ?? true; onToggled: value => root.setValue("url_preview", "show_site_badge", value) }
                            }
                            SettingGroup {
                                SettingToggle { label: "Enable URL-preview helper"; checked: root.draft?.providers?.url_preview?.enabled ?? true; onToggled: value => { root.draft.providers.url_preview.enabled = value; root.markChanged(); } }
                                SettingToggle {
                                    label: "Allow bounded HTTPS metadata fetching"
                                    detail: "Uses public-address, redirect, time, and byte limits. Clipboard contents stay in the daemon."
                                    checked: root.draft?.providers?.url_preview?.network ?? false
                                    onToggled: value => {
                                        if (value) root.confirmAction = "network";
                                        else { root.draft.providers.url_preview.network = false; root.markChanged(); }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true; visible: root.currentPage === 4; spacing: 14
                            PageHeading { heading: "Plugins"; description: "Keep extensions isolated and permissions explicit." }
                            SettingGroup {
                                SettingToggle { label: "Enable plugins"; detail: "Plugins remain out-of-process and sandboxed with Bubblewrap."; checked: root.draft?.plugins?.enabled ?? true; onToggled: value => root.setValue("plugins", "enabled", value) }
                                SettingToggle { label: "Plugin network access"; detail: "Unavailable until per-plugin grants are implemented."; checked: false; available: false }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true; visible: root.currentPage === 5; spacing: 14
                            PageHeading { heading: "Image search"; description: "Search copied images by recognized text and visible objects—entirely offline." }
                            SettingGroup {
                                SettingToggle { label: "Enable local image analysis"; checked: root.draft?.vision?.enabled ?? true; onToggled: value => root.setValue("vision", "enabled", value) }
                                SettingToggle { label: "Recognize text with PP-OCRv5"; checked: root.draft?.vision?.ocr_enabled ?? true; onToggled: value => root.setValue("vision", "ocr_enabled", value) }
                                SettingToggle { label: "Detect COCO objects with YOLOX-Nano"; checked: root.draft?.vision?.object_detection_enabled ?? true; onToggled: value => root.setValue("vision", "object_detection_enabled", value) }
                                SettingToggle { label: "Analyze copied local image files"; detail: "Only one safely opened local PNG, JPEG, or WebP file."; checked: root.draft?.vision?.analyze_local_image_files ?? true; onToggled: value => root.setValue("vision", "analyze_local_image_files", value) }
                                SettingToggle { label: "Pause while Yobu is visible"; detail: "Keeps interaction and animation latency predictable."; checked: root.draft?.vision?.pause_while_yobu_visible ?? true; onToggled: value => root.setValue("vision", "pause_while_yobu_visible", value) }
                            }
                            SettingGroup {
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 112; radius: 17; color: "transparent"
                                    Column { anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 16; spacing: 5
                                        Text { width: parent.width; text: `OCR · ${root.visionStatus?.ocrModel ?? "embedded"}`; color: root.theme.text; font.pixelSize: 11; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                        Text { width: parent.width; text: `Objects · ${root.visionStatus?.objectModel ?? "embedded"}`; color: root.theme.text; font.pixelSize: 11; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                        Text { width: parent.width; text: `${root.visionStatus?.complete ?? 0} analyzed  ·  ${root.visionStatus?.queued ?? 0} queued  ·  ${root.visionStatus?.running ?? 0} running  ·  ${root.visionStatus?.failed ?? 0} unavailable  ·  ${root.visionStatus?.eligible ?? 0} eligible`; color: root.theme.muted; font.pixelSize: 10; wrapMode: Text.Wrap }
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 58; radius: 17; color: "transparent"
                                    Row { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 7
                                        YobuButton { label: "Reindex history"; enabled: !visionRequest.busy; onClicked: root.visionCommand("reindex") }
                                        YobuButton { label: "Cancel queue"; enabled: !visionRequest.busy && (root.visionStatus?.queued ?? 0) > 0; onClicked: root.visionCommand("cancel") }
                                        YobuButton { label: "Delete analysis"; danger: true; enabled: !visionRequest.busy; onClicked: root.confirmAction = "clearVision" }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        anchors.right: parent.right; anchors.rightMargin: 2
                        y: pageFlick.visibleArea.yPosition * pageFlick.height
                        width: 4
                        height: Math.max(30, pageFlick.visibleArea.heightRatio * pageFlick.height)
                        radius: 2
                        visible: pageFlick.contentHeight > pageFlick.height
                        color: Qt.alpha(root.theme.primary, 0.65)
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text { Layout.fillWidth: true; text: root.saving ? "Saving changes…" : root.dirty ? "Previewing unsaved changes on the open shelf." : "Saved settings are active."; color: root.theme.muted; font.pixelSize: 10 }
                    YobuButton { label: "Restore defaults"; enabled: root.defaults !== null; onClicked: { root.draft = root.clone(root.defaults); root.markChanged(); } }
                    YobuButton { label: "Reload"; onClicked: root.load() }
                    YobuButton { label: root.saving ? "Saving…" : root.dirty ? "Save" : "Saved"; filled: true; enabled: root.draft !== null && !root.saving && root.dirty; onClicked: root.save() }
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            visible: root.confirmAction !== ""
            color: Qt.rgba(0, 0, 0, 0.52)
            z: 50
            MouseArea { anchors.fill: parent; onClicked: root.confirmAction = "" }
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(470, parent.width - 64)
                implicitHeight: confirmColumn.implicitHeight + 40
                radius: 28
                color: root.theme.surfaceHigh
                border.width: 1
                border.color: root.theme.outline
                MouseArea { anchors.fill: parent }
                ColumnLayout {
                    id: confirmColumn
                    anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; anchors.margins: 20
                    spacing: 12
                    Text { Layout.fillWidth: true; text: root.confirmAction === "network" ? "Enable network metadata?" : "Delete all image analysis?"; color: root.theme.text; font.pixelSize: 20; font.weight: Font.Bold }
                    Text { Layout.fillWidth: true; text: root.confirmAction === "network" ? "The isolated helper may make bounded HTTPS requests to public addresses. Clipboard payloads remain inside the daemon." : "OCR text and object labels will be removed from encrypted storage and search. Original clipboard images are not deleted."; color: root.theme.muted; font.pixelSize: 12; wrapMode: Text.Wrap }
                    RowLayout {
                        Layout.fillWidth: true
                        Item { Layout.fillWidth: true }
                        YobuButton { label: "Cancel"; onClicked: root.confirmAction = "" }
                        YobuButton {
                            label: root.confirmAction === "network" ? "Allow HTTPS" : "Delete analysis"
                            filled: root.confirmAction === "network"
                            danger: root.confirmAction !== "network"
                            onClicked: {
                                const action = root.confirmAction;
                                root.confirmAction = "";
                                if (action === "network") {
                                    root.draft.providers.url_preview.network = true;
                                    root.markChanged();
                                } else {
                                    root.visionCommand("clear");
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
