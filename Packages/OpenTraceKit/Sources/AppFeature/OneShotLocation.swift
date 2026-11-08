import CoreLocation

@MainActor
final class OneShotLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?
    private var waitingForAuth = false

    func locate() async -> CLLocation? {
        if continuation != nil { finish(nil) }
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted { return nil }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            if status == .notDetermined {
                waitingForAuth = true
                manager.requestWhenInUseAuthorization()
            } else {
                waitingForAuth = false
                manager.requestLocation()
            }
        }
    }

    func cancel() {
        waitingForAuth = false
        manager.stopUpdatingLocation()
        finish(nil)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard self.waitingForAuth, self.continuation != nil else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                self.waitingForAuth = false
                self.manager.requestLocation()
            case .denied, .restricted:
                self.waitingForAuth = false
                self.finish(nil)
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in
            self.finish(location)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        _ = error
        Task { @MainActor in
            self.finish(nil)
        }
    }

    private func finish(_ location: CLLocation?) {
        waitingForAuth = false
        continuation?.resume(returning: location)
        continuation = nil
    }
}
