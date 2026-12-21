import BeaverCore
import SwiftUI

#if os(iOS)
import UIKit

@objc(ShareViewController)
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        Task { @MainActor in
            await presentShare()
        }
    }

    @MainActor
    private func presentShare() async {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let files = await ShareItemLoader.loadFiles(from: items)
        let root = ShareConfirmView(
            fileNames: files.map(\.lastPathComponent),
            onCancel: { [weak self] in
                self?.extensionContext?.cancelRequest(
                    withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
            },
            onOpen: { [weak self] in
                self?.finish(files: files)
            }
        )
        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    private func finish(files: [URL]) {
        do {
            if let inbox = SharedInbox.appGroup() {
                _ = try inbox.enqueue(files)
            }
            extensionContext?.completeRequest(returningItems: nil)
            extensionContext?.open(BeaverIntegration.importURL)
        } catch {
            extensionContext?.cancelRequest(withError: error)
        }
    }
}
#elseif os(macOS)
import AppKit

@objc(ShareViewController)
final class ShareViewController: NSViewController {
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 240))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Task { @MainActor in
            await presentShare()
        }
    }

    @MainActor
    private func presentShare() async {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let files = await ShareItemLoader.loadFiles(from: items)
        let root = ShareConfirmView(
            fileNames: files.map(\.lastPathComponent),
            onCancel: { [weak self] in
                self?.extensionContext?.cancelRequest(
                    withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
            },
            onOpen: { [weak self] in
                self?.finish(files: files)
            }
        )
        let host = NSHostingController(rootView: root)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.width, .height]
        view.addSubview(host.view)
    }

    private func finish(files: [URL]) {
        do {
            if let inbox = SharedInbox.appGroup() {
                _ = try inbox.enqueue(files)
            }
            extensionContext?.completeRequest(returningItems: nil)
            NSWorkspace.shared.open(BeaverIntegration.importURL)
        } catch {
            extensionContext?.cancelRequest(withError: error)
        }
    }
}
#endif
