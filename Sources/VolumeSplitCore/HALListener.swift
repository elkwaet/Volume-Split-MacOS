import CoreAudio
import Foundation

/// Calls a handler on the main queue whenever one of the given system-wide Core Audio
/// properties changes, for example the default output device or the list of audio processes.
/// The listener is removed when the object is released.
final class HALListener {
    private let selectors: [AudioObjectPropertySelector]
    private let block: AudioObjectPropertyListenerBlock

    init(selectors: [AudioObjectPropertySelector], handler: @escaping () -> Void) {
        self.selectors = selectors
        self.block = { _, _ in handler() }
        for selector in selectors {
            var address = HAL.address(selector)
            AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block
            )
        }
    }

    deinit {
        for selector in selectors {
            var address = HAL.address(selector)
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block
            )
        }
    }
}
