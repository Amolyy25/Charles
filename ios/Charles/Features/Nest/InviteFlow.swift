import ContactsUI
import MessageUI
import UIKit

enum InviteOutcome: Equatable {
    case sent(phone: String)
    case cancelled, alreadyInvited, unavailable, failed
    /// Le message est parti, mais l'œuf n'a pas pu l'enregistrer.
    case notSaved
}

/// Choisir un proche, puis lui écrire. Les deux écrans sont ceux d'iOS : le sélecteur ne demande pas l'accès aux contacts
/// et ne donne que le numéro choisi ; le message ne part que si la personne appuie elle-même sur « Envoyer ».
/// Présenté depuis UIKit : `CNContactPickerViewController` se referme mal dans une `.sheet` SwiftUI.
@MainActor
final class InviteFlow: NSObject {
    /// Le numéro choisi, et tous ceux du même contact : une personne ne compte qu'une fois, quel que soit son numéro.
    private typealias Friend = (phone: String, allPhones: [String])

    private var picking: CheckedContinuation<Friend?, Never>?
    private var sending: CheckedContinuation<MessageComposeResult, Never>?

    func run(message: String, isKnown: (String) -> Bool) async -> InviteOutcome {
        guard MFMessageComposeViewController.canSendText(), let host = Self.topController else { return .unavailable }
        guard let friend = await pickFriend(from: host) else { return .cancelled }
        guard !friend.allPhones.contains(where: isKnown) else { return .alreadyInvited }
        // Le sélecteur se referme de lui-même : tant qu'il est là, rien d'autre ne peut s'ouvrir.
        for _ in 0..<40 where host.presentedViewController != nil { try? await Task.sleep(for: .milliseconds(50)) }
        guard host.presentedViewController == nil else { return .failed }
        switch await compose(message, to: friend.phone, from: host) {
        case .sent: return .sent(phone: friend.phone)
        case .cancelled: return .cancelled
        default: return .failed
        }
    }

    private func pickFriend(from host: UIViewController) async -> Friend? {
        let picker = CNContactPickerViewController()
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        // Un seul numéro : choisi d'un geste. Plusieurs : la fiche s'ouvre pour choisir lequel.
        picker.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count == 1")
        picker.delegate = self
        return await withCheckedContinuation { picking = $0; host.present(picker, animated: true) }
    }

    private func compose(_ message: String, to phone: String, from host: UIViewController) async -> MessageComposeResult {
        let composer = MFMessageComposeViewController()
        composer.recipients = [phone]
        composer.body = message
        composer.messageComposeDelegate = self
        let result = await withCheckedContinuation { sending = $0; host.present(composer, animated: true) }
        await withCheckedContinuation { done in composer.dismiss(animated: true) { done.resume() } }
        return result
    }

    private func picked(_ friend: Friend?) {
        picking?.resume(returning: friend)
        picking = nil
    }

    private func pick(_ phone: String?, of contact: CNContact) {
        guard let phone else { return picked(nil) }
        // Lire une clé que le sélecteur n'a pas fournie ferait planter l'app.
        let others = contact.isKeyAvailable(CNContactPhoneNumbersKey) ? contact.phoneNumbers.map(\.value.stringValue) : []
        picked((phone, [phone] + others))
    }

    private static var topController: UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

extension InviteFlow: @preconcurrency CNContactPickerDelegate {
    func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        pick(contact.phoneNumbers.first?.value.stringValue, of: contact)
    }
    func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
        pick((property.value as? CNPhoneNumber)?.stringValue, of: property.contact)
    }
    func contactPickerDidCancel(_ picker: CNContactPickerViewController) { picked(nil) }
}

extension InviteFlow: @preconcurrency MFMessageComposeViewControllerDelegate {
    func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
        sending?.resume(returning: result)
        sending = nil
    }
}
