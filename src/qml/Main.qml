pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import quiver

ApplicationWindow {
    id: root
    width: 1480
    height: 1000
    minimumWidth: 460
    minimumHeight: 480
    visible: true
    title: "Quiver"
    font.pixelSize: 16

    readonly property bool wide: width >= 1040
    readonly property int topPanelHeight: Math.max(380, Math.round((height - 150) * 0.47))
    readonly property int bottomPanelHeight: Math.max(390, Math.round((height - 150) * 0.49))
    property int outputChars: 0
    readonly property var presetNames: [
        "YouTube Video, with Cookies", "YouTube Audio, with Cookies",
        "YouTube Video, no Cookies", "YouTube Audio, no Cookies",
        "General Video, with Cookies", "General Audio, with Cookies",
        "General Video, no Cookies", "General Audio, no Cookies"
    ]
    readonly property bool cookiePreset: [0, 1, 4, 5].indexOf(Backend.selected) >= 0
    readonly property bool advancedPreset: Backend.selected === 0 || Backend.selected === 2

    Connections {
        target: Backend
        function onOutputRow(html, replace) {
            const following = outputList.atYEnd || outputModel.count === 0
            if (replace && outputModel.count > 0) {
                root.outputChars -= outputModel.get(outputModel.count - 1).plainLength
                outputModel.set(outputModel.count - 1, { richText: html, plainLength: html.length })
            } else {
                outputModel.append({ richText: html, plainLength: html.length })
            }
            root.outputChars += html.length
            while (root.outputChars > 100000 && outputModel.count > 1) {
                root.outputChars -= outputModel.get(0).plainLength
                outputModel.remove(0)
            }
            if (following) outputList.positionViewAtEnd()
        }
        function onClearOutput() {
            outputModel.clear()
            root.outputChars = 0
        }
        function onPickerFallback(directory) {
            if (directory) folderDialog.open()
            else fileDialog.open()
        }
    }

    FolderDialog {
        id: folderDialog
        title: "Choose save directory"
        onAccepted: Backend.useDirectoryUrl(selectedFolder.toString())
    }
    FileDialog {
        id: fileDialog
        title: "Choose cookies file"
        fileMode: FileDialog.OpenFile
        onAccepted: Backend.useCookiesUrl(selectedFile.toString())
    }

    ListModel { id: outputModel }
    ListModel { id: licenseModel }

    Dialog {
        id: licensesDialog
        title: "Third-party licenses"
        modal: true
        standardButtons: Dialog.Close
        width: Math.min(root.width - 40, 960)
        height: Math.min(root.height - 40, 720)
        anchors.centerIn: parent
        onOpened: {
            licenseModel.clear()
            licenseFill.next = 0
            licenseFill.start()
        }
        onClosed: licenseFill.stop()
        contentItem: ListView {
            id: licensesList
            clip: true
            model: licenseModel
            reuseItems: true
            spacing: 2
            ScrollBar.vertical: ScrollBar {}
            delegate: Text {
                id: licenseText
                required property string richText
                required property bool monospace
                width: licensesList.width - 24
                text: richText.length ? richText : " "
                textFormat: Text.RichText
                color: root.palette.text
                font.family: monospace ? "monospace" : root.font.family
                font.pixelSize: monospace ? 13 : 16
                wrapMode: Text.WrapAnywhere
                onLinkActivated: link => Qt.openUrlExternally(link)
            }
        }
    }
    Timer {
        id: licenseFill
        property int next: 0
        interval: 1
        repeat: true
        onTriggered: {
            const end = Math.min(next + 150, Backend.licenseCount())
            while (next < end) {
                licenseModel.append({ richText: Backend.licenseHtml(next), monospace: Backend.licenseMonospace(next) })
                next++
            }
            if (next >= Backend.licenseCount()) stop()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            TextField {
                id: urlField
                Layout.fillWidth: true
                placeholderText: "Paste a URL to preview the command."
                text: Backend.url
                onTextEdited: Backend.setUrl(text)
                onAccepted: if (Backend.preview.length && !Backend.running) Backend.startDownload()
            }
            Button {
                text: Backend.running ? "Downloading…" : "Download"
                leftPadding: 34
                Image {
                    x: 10; anchors.verticalCenter: parent.verticalCenter
                    width: 18; height: 18
                    source: Backend.iconUrl("download", root.palette.buttonText.toString())
                }
                enabled: Backend.preview.length > 0 && !Backend.running
                onClicked: Backend.startDownload()
            }
            Button {
                text: "Cancel"
                leftPadding: 34
                Image {
                    x: 10; anchors.verticalCenter: parent.verticalCenter
                    width: 18; height: 18
                    source: Backend.iconUrl("cancel", root.palette.buttonText.toString())
                }
                visible: Backend.running
                onClicked: Backend.cancelDownload()
            }
        }

        ScrollView {
            id: mainScroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            Component.onCompleted: Qt.callLater(function() { mainScroll.contentItem.contentY = 0 })
            GridLayout {
                width: parent.width
                columns: root.wide ? 3 : 1
                columnSpacing: 12
                rowSpacing: 12

                GroupBox {
                    title: "Presets"
                    label: Label { text: "Presets"; font.bold: true; font.pixelSize: 20 }
                    Layout.fillWidth: true
                    Layout.row: 0
                    Layout.column: 0
                    Layout.preferredWidth: root.wide ? 390 : -1
                    Layout.rowSpan: root.wide ? 2 : 1
                    Layout.preferredHeight: root.wide ? root.topPanelHeight + root.bottomPanelHeight + 12 : 550
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 8
                        Label {
                            text: "Choose the source and media type."
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                        ListView {
                            id: presetList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: root.presetNames.length
                            spacing: 4
                            ScrollBar.vertical: ScrollBar {}
                            delegate: ItemDelegate {
                                id: presetDelegate
                                required property int index
                                width: presetList.width
                                height: Math.max(48, (presetList.height - 7 * presetList.spacing) / 8)
                                text: root.presetNames[index]
                                highlighted: Backend.selected === index
                                leftPadding: 40
                                background: Rectangle {
                                    radius: 8
                                    color: presetDelegate.highlighted ? root.palette.highlight
                                        : presetDelegate.hovered ? root.palette.alternateBase : root.palette.base
                                    border.color: presetDelegate.highlighted ? root.palette.highlight : root.palette.mid
                                }
                                Image {
                                    x: 12; anchors.verticalCenter: parent.verticalCenter
                                    width: 24; height: 24
                                    source: Backend.iconUrl(presetDelegate.index % 2 === 0 ? "file-video" : "file-audio",
                                        (presetDelegate.highlighted ? root.palette.highlightedText : root.palette.text).toString())
                                }
                                onClicked: Backend.selectPreset(index)
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            CheckBox {
                                text: "Advanced Subtitle Pipeline"
                                checked: Backend.advanced
                                enabled: root.advancedPreset
                                onToggled: Backend.setAdvanced(checked)
                            }
                            ToolButton {
                                id: subtitleInfo
                                Accessible.name: "About the advanced subtitle pipeline"
                                Image {
                                    anchors.centerIn: parent
                                    width: 18; height: 18
                                    source: Backend.iconUrl("info", root.palette.buttonText.toString())
                                }
                                ToolTip.visible: hovered || activeFocus
                                ToolTip.text: "For YouTube video presets; improves subtitle conversion."
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }
                }

                GroupBox {
                    title: "Inputs"
                    label: Label { text: "Inputs"; font.bold: true; font.pixelSize: 20 }
                    Layout.fillWidth: true
                    Layout.row: root.wide ? 0 : 1
                    Layout.column: root.wide ? 1 : 0
                    Layout.preferredWidth: root.wide ? 390 : -1
                    Layout.preferredHeight: root.wide ? root.topPanelHeight : 350
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 8
                        Label { text: "Save directory" }
                        RowLayout {
                            Layout.fillWidth: true
                            TextField {
                                Layout.fillWidth: true
                                text: Backend.directory
                                onTextEdited: Backend.setDirectory(text)
                            }
                            Button {
                                leftPadding: 34
                                Image {
                                    x: 10; anchors.verticalCenter: parent.verticalCenter
                                    width: 18; height: 18
                                    source: Backend.iconUrl("directory", root.palette.buttonText.toString())
                                }
                                text: "Browse"
                                onClicked: Backend.chooseDirectory()
                            }
                        }
                        Label { text: "Defaults to ~/Downloads."; font.pixelSize: 13 }
                        Item { Layout.preferredHeight: 8 }
                        Label { text: "Cookies file" }
                        RowLayout {
                            Layout.fillWidth: true
                            TextField {
                                Layout.fillWidth: true
                                enabled: root.cookiePreset
                                text: Backend.cookies
                                onTextEdited: Backend.setCookies(text)
                            }
                            Button {
                                leftPadding: 34
                                Image {
                                    x: 10; anchors.verticalCenter: parent.verticalCenter
                                    width: 18; height: 18
                                    source: Backend.iconUrl("cookie", root.palette.buttonText.toString())
                                }
                                text: "Browse"
                                enabled: root.cookiePreset
                                onClicked: Backend.chooseCookies()
                            }
                        }
                        Label {
                            text: root.cookiePreset ? "Used for cookie-enabled presets." : "Not used by this preset."
                            font.pixelSize: 13
                        }
                        Item { Layout.fillHeight: true }
                        Label { text: "About"; font.bold: true; font.pixelSize: 20 }
                        Label {
                            text: "Quiver includes third-party open-source components."
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                        }
                        Button {
                            text: "Licenses"
                            leftPadding: 34
                            Image {
                                x: 10; anchors.verticalCenter: parent.verticalCenter
                                width: 18; height: 18
                                source: Backend.iconUrl("license", root.palette.buttonText.toString())
                            }
                            onClicked: licensesDialog.open()
                        }
                    }
                }

                GroupBox {
                    title: "Command Preview"
                    label: Label { text: "Command Preview"; font.bold: true; font.pixelSize: 20 }
                    Layout.fillWidth: true
                    Layout.row: root.wide ? 0 : 2
                    Layout.column: root.wide ? 2 : 0
                    Layout.preferredWidth: root.wide ? 390 : -1
                    Layout.preferredHeight: root.wide ? root.topPanelHeight : 320
                    ColumnLayout {
                        anchors.fill: parent
                        Label { text: "The command updates as inputs change."; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                        ScrollView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            TextArea {
                                text: Backend.preview
                                readOnly: true
                                selectByMouse: true
                                wrapMode: TextArea.WrapAnywhere
                                font.family: "monospace"
                            }
                        }
                    }
                }

                GroupBox {
                    title: "Command Output"
                    label: Label { text: "Command Output"; font.bold: true; font.pixelSize: 20 }
                    Layout.fillWidth: true
                    Layout.topMargin: root.wide ? 18 : 0
                    Layout.row: root.wide ? 1 : 3
                    Layout.column: root.wide ? 1 : 0
                    Layout.columnSpan: root.wide ? 2 : 1
                    Layout.preferredHeight: root.wide ? root.bottomPanelHeight : 420
                    ColumnLayout {
                        anchors.fill: parent
                        Label {
                            text: "Latest output from the current command."
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                        }
                        Frame {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            ListView {
                                id: outputList
                                anchors.fill: parent
                                clip: true
                                model: outputModel
                                reuseItems: true
                                ScrollBar.vertical: ScrollBar {}
                                delegate: Text {
                                    required property string richText
                                    width: outputList.width - 20
                                    text: richText.length ? richText : " "
                                    textFormat: Text.RichText
                                    color: root.palette.text
                                    font.family: "monospace"
                                    font.pixelSize: 14
                                    wrapMode: Text.WrapAnywhere
                                }
                            }
                        }
                    }
                }
            }
        }
        Label {
            Layout.fillWidth: true
            text: Backend.status
            visible: Backend.status.length > 0
            elide: Text.ElideRight
            Accessible.role: Accessible.StaticText
        }
    }
}
