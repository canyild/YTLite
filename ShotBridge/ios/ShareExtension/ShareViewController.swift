import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// "Share → ShotBridge" from the iOS screenshot preview (or Photos, or any app sharing an image).
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        view.addSubview(spinner)
        NSLayoutConstraint.activate([spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                                     spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)])

        Task { @MainActor in
            guard let image = await loadSharedImage() else {
                finish(error: true)
                return
            }
            spinner.removeFromSuperview()
            let flow = CaptureFlowView(image: image) { [weak self] in self?.finish(error: false) }
            let host = UIHostingController(rootView: flow)
            addChild(host)
            host.view.frame = view.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(host.view)
            host.didMove(toParent: self)
        }
    }

    private func finish(error: Bool) {
        if error {
            extensionContext?.cancelRequest(withError: NSError(domain: "ShotBridge", code: 1,
                                                               userInfo: [NSLocalizedDescriptionKey: "No image to share"]))
        } else {
            extensionContext?.completeRequest(returningItems: nil)
        }
    }

    private func loadSharedImage() async -> UIImage? {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) else { return nil }
        return await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, _ in
                switch item {
                case let image as UIImage: cont.resume(returning: image)
                case let url as URL: cont.resume(returning: (try? Data(contentsOf: url)).flatMap { UIImage(data: $0) })
                case let data as Data: cont.resume(returning: UIImage(data: data))
                default: cont.resume(returning: nil)
                }
            }
        }
    }
}
