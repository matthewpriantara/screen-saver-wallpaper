import AppKit
import UniformTypeIdentifiers

/// Programmatic macOS configuration sheet presented from System Settings -> Screen Saver -> Options.
public final class ConfigureSheetController: NSObject {
    public let window: NSWindow
    private let settings: ClockSettings

    private let timeFormatPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let showSecondsCheck = NSButton(checkboxWithTitle: "Show Seconds Card", target: nil, action: nil)
    private let showDateCheck = NSButton(checkboxWithTitle: "Show Date Header", target: nil, action: nil)
    private let showSpotifyCheck = NSButton(checkboxWithTitle: "Show Now Playing Pill (Spotify / YouTube)", target: nil, action: nil)
    private let themePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let transitionPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let backgroundModePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let signatureField = NSTextField(frame: .zero)
    private let wallpaperStatusLabel = NSTextField(labelWithString: "")

    public init(settings: ClockSettings) {
        self.settings = settings
        self.window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 428),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "Glass Clock Settings"
        window.isReleasedWhenClosed = false
        buildUI()
        syncFromSettings()
    }

    private func buildUI() {
        let content = NSView(frame: window.contentView?.bounds ?? NSRect(x: 0, y: 0, width: 440, height: 428))
        window.contentView = content

        timeFormatPopup.addItems(withTitles: ["12-Hour (AM/PM)", "24-Hour"])
        themePopup.addItems(withTitles: GlassTheme.allCases.map { $0.displayName })
        transitionPopup.addItems(withTitles: ClockTransitionStyle.allCases.map { $0.displayName })
        backgroundModePopup.addItems(withTitles: BackgroundMode.allCases.map { $0.displayName })
        signatureField.placeholderString = "Optional text below clock (e.g. Stay Focused)"

        let chooseWallpaperBtn = NSButton(title: "Choose Image...", target: self, action: #selector(onChooseWallpaper))
        let resetWallpaperBtn = NSButton(title: "Use Default Wallpaper", target: self, action: #selector(onResetWallpaper))
        let cancelBtn = NSButton(title: "Cancel", target: self, action: #selector(onCancel))
        let saveBtn = NSButton(title: "Done", target: self, action: #selector(onSave))
        saveBtn.keyEquivalent = "\r"

        wallpaperStatusLabel.font = NSFont.systemFont(ofSize: 11)
        wallpaperStatusLabel.textColor = .secondaryLabelColor
        wallpaperStatusLabel.lineBreakMode = .byTruncatingMiddle

        func makeRow(label: String, control: NSView) -> NSStackView {
            let lbl = NSTextField(labelWithString: label)
            lbl.alignment = .right
            lbl.font = NSFont.systemFont(ofSize: 13, weight: .medium)
            lbl.translatesAutoresizingMaskIntoConstraints = false
            lbl.widthAnchor.constraint(equalToConstant: 135).isActive = true

            let row = NSStackView(views: [lbl, control])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 12
            return row
        }

        let wallpaperBtns = NSStackView(views: [chooseWallpaperBtn, resetWallpaperBtn])
        wallpaperBtns.orientation = .horizontal
        wallpaperBtns.spacing = 8

        let wallpaperCol = NSStackView(views: [wallpaperBtns, wallpaperStatusLabel])
        wallpaperCol.orientation = .vertical
        wallpaperCol.alignment = .leading
        wallpaperCol.spacing = 4

        let togglesCol = NSStackView(views: [showSecondsCheck, showDateCheck, showSpotifyCheck])
        togglesCol.orientation = .vertical
        togglesCol.alignment = .leading
        togglesCol.spacing = 6

        let mainStack = NSStackView(views: [
            makeRow(label: "Time Format:", control: timeFormatPopup),
            makeRow(label: "Glass Theme:", control: themePopup),
            makeRow(label: "Transition:", control: transitionPopup),
            makeRow(label: "Background:", control: backgroundModePopup),
            makeRow(label: "Wallpaper:", control: wallpaperCol),
            makeRow(label: "Display:", control: togglesCol),
            makeRow(label: "Signature:", control: signatureField)
        ])
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 14
        mainStack.translatesAutoresizingMaskIntoConstraints = false

        let footerStack = NSStackView(views: [cancelBtn, saveBtn])
        footerStack.orientation = .horizontal
        footerStack.spacing = 10
        footerStack.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(mainStack)
        content.addSubview(footerStack)

        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
            mainStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            mainStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            signatureField.widthAnchor.constraint(equalToConstant: 245),
            timeFormatPopup.widthAnchor.constraint(equalToConstant: 245),
            themePopup.widthAnchor.constraint(equalToConstant: 245),
            transitionPopup.widthAnchor.constraint(equalToConstant: 245),
            backgroundModePopup.widthAnchor.constraint(equalToConstant: 245),

            footerStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            footerStack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18)
        ])
    }

    public func syncFromSettings() {
        settings.reload()
        timeFormatPopup.selectItem(at: settings.use24Hour ? 1 : 0)
        showSecondsCheck.state = settings.showSeconds ? .on : .off
        showDateCheck.state = settings.showDate ? .on : .off
        showSpotifyCheck.state = settings.showSpotifyNowPlaying ? .on : .off
        themePopup.selectItem(at: settings.theme.rawValue)
        transitionPopup.selectItem(at: settings.transitionStyle.rawValue)
        backgroundModePopup.selectItem(at: settings.backgroundMode.rawValue)
        signatureField.stringValue = settings.signatureText
        updateWallpaperStatusLabel()
    }

    private func updateWallpaperStatusLabel() {
        if let data = settings.customWallpaperData {
            wallpaperStatusLabel.stringValue = "Custom image saved (\(data.count / 1024) KB)"
        } else {
            wallpaperStatusLabel.stringValue = "Using bundled active desktop wallpaper"
        }
    }

    @objc private func onChooseWallpaper() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "Select Wallpaper"

        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self = self, response == .OK, let url = panel.url,
                  let image = NSImage(contentsOf: url),
                  let compressed = self.encodeWallpaperJPEG(image) else {
                return
            }
            self.settings.customWallpaperData = compressed
            self.updateWallpaperStatusLabel()
        }
    }

    @objc private func onResetWallpaper() {
        settings.customWallpaperData = nil
        updateWallpaperStatusLabel()
    }

    private func encodeWallpaperJPEG(_ image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.86])
    }

    @objc private func onCancel() {
        syncFromSettings()
        closeSheet()
    }

    @objc private func onSave() {
        settings.use24Hour = (timeFormatPopup.indexOfSelectedItem == 1)
        settings.showSeconds = (showSecondsCheck.state == .on)
        settings.showDate = (showDateCheck.state == .on)
        settings.showSpotifyNowPlaying = (showSpotifyCheck.state == .on)
        settings.theme = GlassTheme(rawValue: themePopup.indexOfSelectedItem) ?? .clearFrost
        settings.transitionStyle = ClockTransitionStyle(rawValue: transitionPopup.indexOfSelectedItem) ?? .depthSlide
        settings.backgroundMode = BackgroundMode(rawValue: backgroundModePopup.indexOfSelectedItem) ?? .softBlur
        settings.signatureText = signatureField.stringValue
        settings.save()
        closeSheet()
    }

    private func closeSheet() {
        if let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            window.orderOut(nil)
        }
    }
}
