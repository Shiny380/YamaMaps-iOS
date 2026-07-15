import Foundation

protocol GoogleCredentialStateCleaning {
    func clearCredentialState() async
}

extension GoogleSignInService: GoogleCredentialStateCleaning {}
