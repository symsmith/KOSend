import KindleSendCore
import SwiftUI

enum ConnectionStatus: Equatable {
    case listenFailed(String)
    case portConflict
    case connected(deviceName: String)
    case handshaking
    case passwordRefused
    case waiting(address: String)

    init(phase: SessionPhase?, portConflict: Bool, listenError: String?, address: String) {
        if let listenError {
            self = .listenFailed(listenError)
        } else if portConflict {
            self = .portConflict
        } else {
            switch phase {
            case .connected(let deviceName): self = .connected(deviceName: deviceName)
            case .handshaking: self = .handshaking
            case .closed(.invalidPassword): self = .passwordRefused
            case .closed, nil: self = .waiting(address: address)
            }
        }
    }

    var title: String {
        switch self {
        case .listenFailed: "Impossible d'écouter le réseau"
        case .portConflict: "Port déjà utilisé"
        case .connected: "Kindle connecté"
        case .handshaking: "Connexion…"
        case .passwordRefused: "Mot de passe refusé"
        case .waiting: "En attente du Kindle"
        }
    }

    var detail: String? {
        switch self {
        case .listenFailed(let message):
            message
        case .portConflict:
            "Calibre semble ouvert sur ce Mac avec sa connexion sans fil. Ferme-la, puis relance KindleSend."
        case .connected(let deviceName):
            deviceName
        case .handshaking:
            nil
        case .passwordRefused:
            "Le mot de passe du Kindle ne correspond pas à celui des Réglages."
        case .waiting(let address) where address.isEmpty:
            "Dans KOReader : Calibre › Connect."
        case .waiting(let address):
            "Dans KOReader : Calibre › Connect. Adresse manuelle : \(address)"
        }
    }

    var shortText: String {
        switch self {
        case .listenFailed: "Erreur réseau"
        case .portConflict: "Port déjà utilisé"
        case .connected: "Connecté"
        case .handshaking: "Connexion…"
        case .passwordRefused: "Mot de passe refusé"
        case .waiting: "En attente du Kindle"
        }
    }

    var tint: Color {
        switch self {
        case .connected: .green
        case .handshaking, .waiting: .orange
        case .listenFailed, .portConflict, .passwordRefused: .red
        }
    }

    var isPending: Bool {
        switch self {
        case .handshaking, .waiting: true
        default: false
        }
    }
}

struct StatusHeader: View {
    let status: ConnectionStatus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "circle.fill")
                .font(.caption2)
                .foregroundStyle(status.tint)
                .symbolEffect(.pulse, options: .repeating, isActive: status.isPending && !reduceMotion)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.title)
                    .font(.headline)
                if let detail = status.detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
