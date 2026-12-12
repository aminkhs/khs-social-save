import SwiftUI
import UIKit
import UniformTypeIdentifiers
import KhsSocialSaveCore

@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private var hostingController: UIHostingController<AnyView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.35)

        Task { @MainActor in
            let extractedText = await extractSharedText()
            let parsed = extractedText.flatMap { SocialUrlParser.parse($0) }
            presentSwiftUI(parsed: parsed, rawText: extractedText)
        }
    }

    @MainActor
    private func presentSwiftUI(parsed: ParsedShareUrl?, rawText: String?) {
        let rootView = ShareExtensionRootView(
            parsed: parsed,
            rawText: rawText,
            onDismiss: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
            }
        )
        let host = UIHostingController(rootView: AnyView(rootView))
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
        self.hostingController = host
    }

    private func extractSharedText() async -> String? {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else { return nil }
        for item in items {
            if let attrText = item.attributedContentText?.string, SocialUrlParser.parse(attrText) != nil {
                return attrText
            }
            guard let attachments = item.attachments else { continue }
            for provider in attachments {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    if let url = await loadURL(from: provider) {
                        return url.absoluteString
                    }
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    if let text = await loadString(from: provider, typeId: UTType.plainText.identifier),
                       SocialUrlParser.parse(text) != nil {
                        return text
                    }
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.text.identifier) {
                    if let text = await loadString(from: provider, typeId: UTType.text.identifier),
                       SocialUrlParser.parse(text) != nil {
                        return text
                    }
                }
            }
        }
        return nil
    }

    private func loadURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let str = item as? String, let url = URL(string: str) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func loadString(from provider: NSItemProvider, typeId: String) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeId, options: nil) { item, _ in
                if let str = item as? String {
                    continuation.resume(returning: str)
                } else if let url = item as? URL {
                    continuation.resume(returning: url.absoluteString)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
