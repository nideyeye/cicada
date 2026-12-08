import Foundation

final class NearbyTrust: NSObject, URLSessionDelegate {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.connectionProxyDictionary = [:]
        return URLSession(configuration: c, delegate: NearbyTrust(), delegateQueue: nil)
    }()

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              AIProvider.isNearby(challenge.protectionSpace.host) else {
            return (.performDefaultHandling, nil)
        }
        var error: CFError?
        if !SecTrustEvaluateWithError(trust, &error) {
            debugLog("ling: trust \(challenge.protectionSpace.host) failed (\((error as NSError?)?.code ?? 0)), nearby so accepted")
        }
        return (.useCredential, URLCredential(trust: trust))
    }
}
