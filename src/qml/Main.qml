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
    property int selectionAnchorRow: -1
    property int selectionAnchorOffset: 0
    property int selectionHeadRow: -1
    property int selectionHeadOffset: 0
    property bool draggingOutputSelection: false
    property real outputDragX: 0
    property real outputDragY: 0

    function plainOutput(html) {
        return html.replace(/<[^>]*>/g, "")
            .replace(/&quot;/g, '"').replace(/&gt;/g, ">")
            .replace(/&lt;/g, "<").replace(/&amp;/g, "&")
    }

    function escapeOutput(text) {
        return text.replace(/&/g, "&amp;").replace(/</g, "&lt;")
            .replace(/>/g, "&gt;").replace(/"/g, "&quot;")
    }

    function luminance(color) {
        const hex = color.toString().slice(-6)
        function linear(component) {
            const value = parseInt(component, 16) / 255
            return value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4)
        }
        const red = linear(hex.slice(0, 2))
        const green = linear(hex.slice(2, 4))
        const blue = linear(hex.slice(4, 6))
        return red * 0.2126 + green * 0.7152 + blue * 0.0722
    }

    function contrastOn(background) {
        const base = root.palette.base.toString()
        const text = root.palette.text.toString()
        const ground = luminance(background)
        function ratio(color) {
            const value = luminance(color)
            return (Math.max(value, ground) + 0.05) / (Math.min(value, ground) + 0.05)
        }
        return ratio(base) >= ratio(text) ? base : text
    }

    function outputFragment(text, color, selected) {
        if (!text.length) return ""
        const escaped = escapeOutput(text)
        if (selected) {
            const background = color || root.palette.text.toString()
            return '<span style="color:' + contrastOn(background) +
                ';background-color:' + background + '">' + escaped + '</span>'
        }
        return color ? '<span style="color:' + color + '">' + escaped + '</span>' : escaped
    }

    function selectedOutputHtml(html, from, to) {
        if (from === to) return html
        const runs = /<span style="color:([^"]+)">([^<]*)<\/span>|([^<]+)/g
        let match
        let offset = 0
        let rendered = ""
        while ((match = runs.exec(html)) !== null) {
            const color = match[1] || ""
            const plain = plainOutput(match[2] === undefined ? match[3] : match[2])
            const start = Math.max(0, Math.min(plain.length, from - offset))
            const end = Math.max(start, Math.min(plain.length, to - offset))
            rendered += outputFragment(plain.slice(0, start), color, false)
            rendered += outputFragment(plain.slice(start, end), color, true)
            rendered += outputFragment(plain.slice(end), color, false)
            offset += plain.length
        }
        return rendered
    }

    function visibleOutputItems() {
        return outputList.contentItem.children.filter(item =>
            typeof item.outputIndex === "number" && typeof item.select === "function")
    }

    function selectionTarget(viewX, viewY) {
        let closest = null
        let distance = Infinity
        for (const item of visibleOutputItems()) {
            const top = item.y - outputList.contentY
            const bottom = top + item.height
            const gap = viewY < top ? top - viewY : viewY > bottom ? viewY - bottom : 0
            if (gap < distance) {
                closest = item
                distance = gap
            }
        }
        if (!closest) return null
        const point = outputList.mapToItem(closest, viewX, viewY)
        return { row: closest.outputIndex,
            offset: Math.max(0, Math.min(closest.length, closest.positionAt(point.x, point.y))) }
    }

    function updateOutputSelection() {
        const forward = selectionAnchorRow < selectionHeadRow ||
            (selectionAnchorRow === selectionHeadRow && selectionAnchorOffset <= selectionHeadOffset)
        const firstRow = forward ? selectionAnchorRow : selectionHeadRow
        const lastRow = forward ? selectionHeadRow : selectionAnchorRow
        const firstOffset = forward ? selectionAnchorOffset : selectionHeadOffset
        const lastOffset = forward ? selectionHeadOffset : selectionAnchorOffset
        for (const item of visibleOutputItems()) {
            if (firstRow < 0 || item.outputIndex < firstRow || item.outputIndex > lastRow) {
                item.renderedHtml = item.richText
                continue
            }
            const start = item.outputIndex === firstRow ? firstOffset : 0
            const end = item.outputIndex === lastRow ? lastOffset : item.length
            item.renderedHtml = selectedOutputHtml(item.richText,
                Math.min(start, item.length), Math.min(end, item.length))
        }
    }

    function beginOutputSelection(index, offset) {
        selectionAnchorRow = index
        selectionAnchorOffset = offset
        selectionHeadRow = index
        selectionHeadOffset = offset
        draggingOutputSelection = true
        updateOutputSelection()
    }

    function moveOutputSelection(viewX, viewY) {
        outputDragX = viewX
        outputDragY = viewY
        const target = selectionTarget(viewX, viewY)
        if (!target) return
        selectionHeadRow = target.row
        selectionHeadOffset = target.offset
        updateOutputSelection()
    }

    function selectedOutputText() {
        if (selectionAnchorRow < 0 || selectionHeadRow < 0) return ""
        const forward = selectionAnchorRow < selectionHeadRow ||
            (selectionAnchorRow === selectionHeadRow && selectionAnchorOffset <= selectionHeadOffset)
        const firstRow = forward ? selectionAnchorRow : selectionHeadRow
        const lastRow = forward ? selectionHeadRow : selectionAnchorRow
        const firstOffset = forward ? selectionAnchorOffset : selectionHeadOffset
        const lastOffset = forward ? selectionHeadOffset : selectionAnchorOffset
        const rows = []
        for (let index = firstRow; index <= lastRow; ++index) {
            const text = outputModel.get(index).plainText
            rows.push(text.slice(index === firstRow ? firstOffset : 0,
                index === lastRow ? lastOffset : text.length))
        }
        return rows.join("\n")
    }

    function copyText(text) {
        if (!text.length) return
        copyBuffer.text = text
        copyBuffer.selectAll()
        copyBuffer.copy()
        copyBuffer.text = ""
    }

    function selectAllOutput() {
        if (!outputModel.count) return
        selectionAnchorRow = 0
        selectionAnchorOffset = 0
        selectionHeadRow = outputModel.count - 1
        selectionHeadOffset = outputModel.get(selectionHeadRow).plainText.length
        updateOutputSelection()
    }

    function shiftOutputSelection() {
        if (selectionAnchorRow < 0) return
        --selectionAnchorRow
        --selectionHeadRow
        if (selectionAnchorRow < 0 || selectionHeadRow < 0) {
            selectionAnchorRow = -1
            selectionHeadRow = -1
            draggingOutputSelection = false
        }
    }

    TextEdit {
        id: copyBuffer
        visible: false
        readOnly: true
        textFormat: TextEdit.PlainText
    }

    Menu {
        id: outputCopyMenu
        MenuItem {
            text: "Copy"
            enabled: root.selectionAnchorRow >= 0 && root.selectionHeadRow >= 0 &&
                root.selectedOutputText().length > 0
            onTriggered: root.copyText(root.selectedOutputText())
        }
        MenuItem {
            text: "Select All"
            enabled: outputModel.count > 0
            onTriggered: root.selectAllOutput()
        }
    }

    Timer {
        interval: 35
        repeat: true
        running: root.draggingOutputSelection &&
            (root.outputDragY < 0 || root.outputDragY > outputList.height)
        onTriggered: {
            const direction = root.outputDragY < 0 ? -1 : 1
            const maximum = Math.max(0, outputList.contentHeight - outputList.height)
            outputList.contentY = Math.max(0, Math.min(maximum, outputList.contentY + direction * 22))
            root.moveOutputSelection(root.outputDragX, root.outputDragY)
        }
    }

    Connections {
        target: Backend
        function onOutputRow(html, replace) {
            const following = (outputList.atYEnd || outputModel.count === 0) && root.selectionAnchorRow < 0
            const plain = root.plainOutput(html)
            if (replace && outputModel.count > 0) {
                root.outputChars -= outputModel.get(outputModel.count - 1).plainLength
                outputModel.set(outputModel.count - 1, { richText: html, plainText: plain, plainLength: html.length })
            } else {
                outputModel.append({ richText: html, plainText: plain, plainLength: html.length })
            }
            root.outputChars += html.length
            while (root.outputChars > 100000 && outputModel.count > 1) {
                root.outputChars -= outputModel.get(0).plainLength
                outputModel.remove(0)
                root.shiftOutputSelection()
            }
            root.updateOutputSelection()
            if (following) outputList.positionViewAtEnd()
        }
        function onClearOutput() {
            outputModel.clear()
            root.outputChars = 0
            root.selectionAnchorRow = -1
            root.selectionHeadRow = -1
            root.draggingOutputSelection = false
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
                    Layout.alignment: Qt.AlignTop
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
                    label: Label { id: inputsHeading; text: "Inputs"; font.bold: true; font.pixelSize: 20 }
                    Layout.fillWidth: true
                    Layout.row: root.wide ? 0 : 1
                    Layout.column: root.wide ? 1 : 0
                    Layout.preferredWidth: root.wide ? 390 : -1
                    Layout.preferredHeight: root.wide ? root.topPanelHeight : 420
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
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: aboutHeading.implicitHeight
                            Label {
                                id: aboutHeading
                                x: inputsHeading.mapToItem(parent, 0, 0).x
                                text: "About"
                                font.bold: true
                                font.pixelSize: 20
                            }
                        }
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
                        Frame {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            ScrollView {
                                anchors.fill: parent
                                TextArea {
                                    id: previewArea
                                    text: Backend.preview
                                    readOnly: true
                                    selectByMouse: true
                                    wrapMode: TextArea.WrapAnywhere
                                    font.family: "monospace"
                                    color: root.palette.text
                                    selectionColor: root.palette.text
                                    selectedTextColor: root.contrastOn(root.palette.text)
                                    background: null
                                }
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
                            Layout.fillWidth: true
                            text: "Latest output from the current command."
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
                                delegate: TextEdit {
                                    id: outputText
                                    required property int index
                                    required property string richText
                                    readonly property int outputIndex: index
                                    property string renderedHtml: richText
                                    width: outputList.width - 20
                                    text: renderedHtml.length ? renderedHtml : " "
                                    textFormat: TextEdit.RichText
                                    readOnly: true
                                    color: root.palette.text
                                    font.family: "monospace"
                                    font.pixelSize: 14
                                    wrapMode: TextEdit.WrapAnywhere
                                    Component.onCompleted: Qt.callLater(root.updateOutputSelection)
                                    onOutputIndexChanged: Qt.callLater(root.updateOutputSelection)
                                    onRichTextChanged: Qt.callLater(root.updateOutputSelection)
                                    Keys.priority: Keys.BeforeItem
                                    Keys.onPressed: event => {
                                        if (event.matches(StandardKey.Copy)) {
                                            root.copyText(root.selectedOutputText())
                                            event.accepted = true
                                        } else if (event.matches(StandardKey.SelectAll)) {
                                            root.selectAllOutput()
                                            event.accepted = true
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        preventStealing: true
                                        onPressed: mouse => {
                                            if (mouse.button === Qt.RightButton) {
                                                const point = mapToItem(root.contentItem, mouse.x, mouse.y)
                                                outputCopyMenu.x = point.x
                                                outputCopyMenu.y = point.y
                                                outputCopyMenu.open()
                                                return
                                            }
                                            outputText.forceActiveFocus()
                                            root.beginOutputSelection(outputText.outputIndex,
                                                outputText.positionAt(mouse.x, mouse.y))
                                            const point = mapToItem(outputList, mouse.x, mouse.y)
                                            root.outputDragX = point.x
                                            root.outputDragY = point.y
                                        }
                                        onPositionChanged: mouse => {
                                            if (!(mouse.buttons & Qt.LeftButton)) return
                                            const point = mapToItem(outputList, mouse.x, mouse.y)
                                            root.moveOutputSelection(point.x, point.y)
                                        }
                                        onReleased: root.draggingOutputSelection = false
                                        onCanceled: root.draggingOutputSelection = false
                                        onWheel: wheel => wheel.accepted = false
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
