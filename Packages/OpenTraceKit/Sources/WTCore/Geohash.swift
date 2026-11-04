import Foundation

/// Geohash cells. Precision 7 is about 141 m × 152 m in Hong Kong.
public enum Geohash: Sendable {
    public static let cellPrecision = 7
    private static let alphabet = Array("0123456789bcdefghjkmnpqrstuvwxyz")
    private static let bits = [16, 8, 4, 2, 1]
    private static let indexByChar: [Character: Int] = {
        var map: [Character: Int] = [:]
        for (offset, character) in alphabet.enumerated() {
            map[character] = offset
        }
        return map
    }()

    public static func encode(latitude: Double, longitude: Double, precision: Int = cellPrecision) -> String {
        var latRange = (-90.0, 90.0)
        var lonRange = (-180.0, 180.0)
        var hash = ""
        var even = true
        var bit = 0
        var value = 0
        let precision = max(1, precision)
        while hash.count < precision {
            if even {
                let mid = (lonRange.0 + lonRange.1) / 2
                if longitude >= mid {
                    value |= bits[bit]
                    lonRange.0 = mid
                } else {
                    lonRange.1 = mid
                }
            } else {
                let mid = (latRange.0 + latRange.1) / 2
                if latitude >= mid {
                    value |= bits[bit]
                    latRange.0 = mid
                } else {
                    latRange.1 = mid
                }
            }
            even.toggle()
            if bit < 4 {
                bit += 1
            } else {
                hash.append(alphabet[value])
                bit = 0
                value = 0
            }
        }
        return hash
    }

    public static func decode(_ hash: String) -> (latitude: Double, longitude: Double, latitudeError: Double, longitudeError: Double) {
        var latRange = (-90.0, 90.0)
        var lonRange = (-180.0, 180.0)
        var even = true
        for character in hash.lowercased() {
            guard let value = indexByChar[character] else { continue }
            for mask in bits {
                if even {
                    let mid = (lonRange.0 + lonRange.1) / 2
                    if value & mask != 0 {
                        lonRange.0 = mid
                    } else {
                        lonRange.1 = mid
                    }
                } else {
                    let mid = (latRange.0 + latRange.1) / 2
                    if value & mask != 0 {
                        latRange.0 = mid
                    } else {
                        latRange.1 = mid
                    }
                }
                even.toggle()
            }
        }
        let latitude = (latRange.0 + latRange.1) / 2
        let longitude = (lonRange.0 + lonRange.1) / 2
        return (latitude, longitude, (latRange.1 - latRange.0) / 2, (lonRange.1 - lonRange.0) / 2)
    }

    public static func bounds(_ hash: String) -> (minLat: Double, maxLat: Double, minLon: Double, maxLon: Double) {
        let decoded = decode(hash)
        return (
            decoded.latitude - decoded.latitudeError,
            decoded.latitude + decoded.latitudeError,
            decoded.longitude - decoded.longitudeError,
            decoded.longitude + decoded.longitudeError
        )
    }

    /// Packs a geohash-7 (35 bits) into a `UInt64` for in-memory sets.
    public static func pack(_ hash: String) -> UInt64 {
        var packed: UInt64 = 0
        for character in hash.lowercased() {
            let index = UInt64(indexByChar[character] ?? 0)
            packed = (packed << 5) | index
        }
        return packed
    }

    public static func unpack(_ packed: UInt64, precision: Int = cellPrecision) -> String {
        var characters: [Character] = []
        var value = packed
        for _ in 0..<precision {
            let index = Int(value & 0b1_1111)
            characters.append(alphabet[index])
            value >>= 5
        }
        return String(characters.reversed())
    }

    public static func cell(latitude: Double, longitude: Double) -> UInt64 {
        pack(encode(latitude: latitude, longitude: longitude))
    }

    public static func cellHash(latitude: Double, longitude: Double) -> String {
        encode(latitude: latitude, longitude: longitude)
    }

    public static func neighbors(_ packed: UInt64) -> [UInt64] {
        let hash = unpack(packed)
        let decoded = decode(hash)
        let latStep = decoded.latitudeError * 2
        let lonStep = decoded.longitudeError * 2
        var results: [UInt64] = []
        for latSign in [-1.0, 0, 1.0] {
            for lonSign in [-1.0, 0, 1.0] where !(latSign == 0 && lonSign == 0) {
                let latitude = decoded.latitude + latSign * latStep
                let longitude = decoded.longitude + lonSign * lonStep
                results.append(cell(latitude: latitude, longitude: longitude))
            }
        }
        return results
    }
}
