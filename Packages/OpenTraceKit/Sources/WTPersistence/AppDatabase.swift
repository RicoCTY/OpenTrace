import Foundation
import GRDB
import WTCore

public final class AppDatabase: Sendable {
    public let db: DatabaseQueue

    public init(path: String?) throws {
        var config = Configuration()
        config.foreignKeysEnabled = true
        if let path {
            db = try DatabaseQueue(path: path, configuration: config)
        } else {
            db = try DatabaseQueue(configuration: config)
        }
        try Self.migrator.migrate(db)
        try importBundleIfNeeded()
    }

    public static func live() throws -> AppDatabase {
        let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let path = folder.appendingPathComponent("opentrace.sqlite").path
        return try AppDatabase(path: path)
    }

    public static func memory() throws -> AppDatabase {
        try AppDatabase(path: nil)
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("user-v1") { db in
            try db.create(table: "visited_cells") { t in
                t.column("cell", .text).primaryKey()
                t.column("first_visited_on", .text).notNull()
                t.column("synced", .boolean).notNull().defaults(to: false)
            }
            try db.create(table: "walk_sessions") { t in
                t.column("id", .text).primaryKey()
                t.column("started_at", .text).notNull()
                t.column("ended_at", .text)
                t.column("distance_m", .double).notNull().defaults(to: 0)
                t.column("new_cells", .integer).notNull().defaults(to: 0)
                t.column("path_json", .text)
            }
            try db.create(table: "outbox") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("kind", .text).notNull()
                t.column("payload", .text).notNull()
                t.column("created_at", .text).notNull()
                t.column("attempts", .integer).notNull().defaults(to: 0)
            }
            try db.create(table: "kv") { t in
                t.column("key", .text).primaryKey()
                t.column("value", .text).notNull()
            }
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS amenities (
                  id INTEGER PRIMARY KEY,
                  external_id TEXT UNIQUE,
                  kind TEXT NOT NULL,
                  subkind TEXT,
                  name_en TEXT NOT NULL,
                  name_zh TEXT NOT NULL,
                  address_en TEXT,
                  address_zh TEXT,
                  lat REAL NOT NULL,
                  lon REAL NOT NULL,
                  district_code TEXT,
                  opening_hours TEXT,
                  accessible INTEGER,
                  baby_changing INTEGER,
                  source_name TEXT NOT NULL,
                  source_updated_at TEXT
                );
                CREATE VIRTUAL TABLE IF NOT EXISTS amenities_idx USING rtree(id, minLat, maxLat, minLon, maxLon);
                CREATE TABLE IF NOT EXISTS areas (
                  id TEXT PRIMARY KEY,
                  kind TEXT NOT NULL,
                  parent_id TEXT,
                  code TEXT NOT NULL,
                  name_en TEXT NOT NULL,
                  name_zh TEXT NOT NULL,
                  geom_json TEXT NOT NULL,
                  cell_count INTEGER NOT NULL,
                  version INTEGER NOT NULL DEFAULT 1
                );
                CREATE TABLE IF NOT EXISTS area_cells (
                  area_id TEXT NOT NULL,
                  cell TEXT NOT NULL,
                  PRIMARY KEY (area_id, cell)
                );
                CREATE TABLE IF NOT EXISTS itinerary_cache (
                  id TEXT PRIMARY KEY,
                  json TEXT NOT NULL,
                  updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS feed_cache (
                  id TEXT PRIMARY KEY,
                  json TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS lists (
                  id TEXT PRIMARY KEY,
                  name TEXT NOT NULL,
                  group_id TEXT
                );
                CREATE TABLE IF NOT EXISTS list_items (
                  id TEXT PRIMARY KEY,
                  list_id TEXT NOT NULL,
                  title TEXT NOT NULL,
                  subtitle TEXT,
                  lat REAL,
                  lon REAL,
                  openrice_url TEXT,
                  deleted INTEGER NOT NULL DEFAULT 0
                );
                """)
        }
        migrator.registerMigration("area-photos-v1") { db in
            try db.create(table: "area_photos") { t in
                t.column("area_id", .text).primaryKey()
                t.column("small_url", .text).notNull()
                t.column("large_url", .text).notNull()
                t.column("author", .text)
                t.column("license", .text)
                t.column("page_url", .text)
            }
        }
        return migrator
    }

    public func recordCells(_ hashes: [String], day: String) throws -> Int {
        try db.write { db in
            var inserted = 0
            for hash in hashes {
                try db.execute(sql: "INSERT OR IGNORE INTO visited_cells (cell, first_visited_on, synced) VALUES (?, ?, 0)", arguments: [hash, day])
                inserted += db.changesCount
            }
            return inserted
        }
    }

    public func unsyncedCells(limit: Int = 500) throws -> [String] {
        try db.read { db in
            try String.fetchAll(db, sql: "SELECT cell FROM visited_cells WHERE synced = 0 LIMIT ?", arguments: [limit])
        }
    }

    public func markSynced(_ hashes: [String]) throws {
        try db.write { db in
            for hash in hashes {
                try db.execute(sql: "UPDATE visited_cells SET synced = 1 WHERE cell = ?", arguments: [hash])
            }
        }
    }

    public func visitedCount() throws -> Int {
        try db.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM visited_cells") ?? 0 }
    }

    public func visitedCellHashes() throws -> [String] {
        try db.read { db in
            try String.fetchAll(db, sql: "SELECT cell FROM visited_cells")
        }
    }

    public func districtsWithProgress() throws -> [AreaRecord] {
        try areas().filter { $0.kind == "district" }.map { area in
            var copy = area
            copy.exploredCells = try exploredCount(areaID: area.id)
            return copy
        }
    }

    public func exploredCount(areaID: String) throws -> Int {
        try db.read { db in
            try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM area_cells ac
                JOIN visited_cells vc ON vc.cell = ac.cell
                WHERE ac.area_id = ?
                """, arguments: [areaID]) ?? 0
        }
    }

    /// The fixed photo for each district, chosen once in the data pipeline so it never changes between launches.
    public func areaPhotos() throws -> [String: PhotoRef] {
        try db.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT * FROM area_photos")
            var photos: [String: PhotoRef] = [:]
            for row in rows {
                guard let small = URL(string: row["small_url"]), let large = URL(string: row["large_url"]) else { continue }
                let page: String? = row["page_url"]
                photos[row["area_id"]] = PhotoRef(
                    small: small,
                    large: large,
                    author: row["author"] ?? "",
                    license: row["license"] ?? "",
                    page: page.flatMap(URL.init(string:))
                )
            }
            return photos
        }
    }

    public func areas() throws -> [AreaRecord] {
        try db.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT * FROM areas ORDER BY kind, name_en")
            return rows.map { row in
                AreaRecord(
                    id: row["id"],
                    kind: row["kind"],
                    parentID: row["parent_id"],
                    code: row["code"],
                    nameEn: row["name_en"],
                    nameZh: row["name_zh"],
                    geomJSON: row["geom_json"],
                    cellCount: row["cell_count"]
                )
            }
        }
    }

    public func nearestAmenities(kind: String?, latitude: Double, longitude: Double, limit: Int = 8) throws -> [Amenity] {
        let delta = 0.05
        return try db.read { db in
            var sql = """
                SELECT a.* FROM amenities a
                JOIN amenities_idx i ON i.id = a.id
                WHERE i.minLat <= ? AND i.maxLat >= ? AND i.minLon <= ? AND i.maxLon >= ?
                """
            var args: [DatabaseValueConvertible] = [latitude + delta, latitude - delta, longitude + delta, longitude - delta]
            if let kind {
                sql += " AND a.kind = ?"
                args.append(kind)
            }
            sql += " ORDER BY ((a.lat - ?) * (a.lat - ?) + (a.lon - ?) * (a.lon - ?)) LIMIT ?"
            args.append(latitude)
            args.append(latitude)
            args.append(longitude)
            args.append(longitude)
            args.append(limit)
            let rows = try Row.fetchAll(db, sql: sql, arguments: StatementArguments(args))
            return rows.map(Self.amenity)
        }
    }

    public func upsertAmenities(_ items: [Amenity]) throws {
        try db.write { db in
            for item in items {
                try db.execute(sql: """
                    INSERT INTO amenities (id, external_id, kind, subkind, name_en, name_zh, address_en, address_zh, lat, lon, district_code, opening_hours, accessible, baby_changing, source_name, source_updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                      name_en = excluded.name_en, name_zh = excluded.name_zh, lat = excluded.lat, lon = excluded.lon,
                      opening_hours = excluded.opening_hours, source_updated_at = excluded.source_updated_at
                    """, arguments: [
                        item.id, item.externalID, item.kind.rawValue, item.subkind, item.nameEn, item.nameZh,
                        item.addressEn, item.addressZh, item.latitude, item.longitude, item.districtCode,
                        item.openingHours, item.accessible.map { $0 ? 1 : 0 } as Int?, item.babyChanging.map { $0 ? 1 : 0 } as Int?,
                        item.sourceName, item.sourceUpdatedAt
                    ])
                try db.execute(sql: "INSERT OR REPLACE INTO amenities_idx (id, minLat, maxLat, minLon, maxLon) VALUES (?, ?, ?, ?, ?)", arguments: [item.id, item.latitude, item.latitude, item.longitude, item.longitude])
            }
        }
    }

    public func setValue(_ value: String, for key: String) throws {
        try db.write { db in
            try db.execute(sql: "INSERT INTO kv (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", arguments: [key, value])
        }
    }

    public func value(for key: String) throws -> String? {
        try db.read { db in try String.fetchOne(db, sql: "SELECT value FROM kv WHERE key = ?", arguments: [key]) }
    }

    public func saveItinerary(_ itinerary: Itinerary) throws {
        let data = try JSONEncoder().encode(itinerary)
        let json = String(decoding: data, as: UTF8.self)
        try db.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO itinerary_cache (id, json, updated_at) VALUES (?, ?, ?)", arguments: [itinerary.id.uuidString, json, ISO8601DateFormatter().string(from: Date())])
        }
    }

    public func cachedItineraries() throws -> [Itinerary] {
        try db.read { db in
            let blobs = try String.fetchAll(db, sql: "SELECT json FROM itinerary_cache ORDER BY updated_at DESC")
            return blobs.compactMap { raw in try? JSONDecoder().decode(Itinerary.self, from: Data(raw.utf8)) }
        }
    }

    private static func amenity(_ row: Row) -> Amenity {
        Amenity(
            id: row["id"],
            externalID: row["external_id"] ?? "",
            kind: AmenityKind(rawValue: row["kind"] ?? "") ?? .toilet,
            subkind: row["subkind"],
            nameEn: row["name_en"],
            nameZh: row["name_zh"],
            addressEn: row["address_en"] ?? "",
            addressZh: row["address_zh"] ?? "",
            latitude: row["lat"],
            longitude: row["lon"],
            districtCode: row["district_code"] ?? "",
            openingHours: row["opening_hours"],
            accessible: (row["accessible"] as Int?).map { $0 == 1 },
            babyChanging: (row["baby_changing"] as Int?).map { $0 == 1 },
            sourceName: row["source_name"],
            sourceUpdatedAt: row["source_updated_at"]
        )
    }

    private func importBundleIfNeeded() throws {
        guard let url = Bundle.module.url(forResource: "offline", withExtension: "sqlite") else {
            try seedFallbackDistricts()
            return
        }
        let version = try db.read { db in
            try String.fetchOne(db, sql: "SELECT value FROM kv WHERE key = 'bundle_version'")
        }
        let bundle = try DatabaseQueue(path: url.path)
        let bundledVersion = try bundle.read { db in try String.fetchOne(db, sql: "SELECT value FROM bundle_meta WHERE key = 'version'") }
        guard bundledVersion != version else { return }
        let areas = try bundle.read { db in try Row.fetchAll(db, sql: "SELECT * FROM areas") }
        let amenities = try bundle.read { db in try Row.fetchAll(db, sql: "SELECT * FROM amenities") }
        let photos = try bundle.read { db in
            try db.tableExists("area_photos") ? Row.fetchAll(db, sql: "SELECT * FROM area_photos") : []
        }
        try db.write { db in
            for row in areas {
                try db.execute(sql: """
                    INSERT OR REPLACE INTO areas (id, kind, parent_id, code, name_en, name_zh, geom_json, cell_count, version)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [row["id"], row["kind"], row["parent_id"], row["code"], row["name_en"], row["name_zh"], row["geom_json"], row["cell_count"], row["version"]])
            }
            for row in photos {
                try db.execute(sql: """
                    INSERT OR REPLACE INTO area_photos (area_id, small_url, large_url, author, license, page_url)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """, arguments: [row["area_id"], row["small_url"], row["large_url"], row["author"], row["license"], row["page_url"]])
            }
            for row in amenities {
                try db.execute(sql: """
                    INSERT OR REPLACE INTO amenities (id, external_id, kind, subkind, name_en, name_zh, address_en, address_zh, lat, lon, district_code, opening_hours, source_name, source_updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [row["id"], row["external_id"], row["kind"], row["subkind"], row["name_en"], row["name_zh"], row["address_en"], row["address_zh"], row["lat"], row["lon"], row["district_code"], row["opening_hours"], row["source_name"], row["source_updated_at"]])
                let lat: Double = row["lat"]
                let lon: Double = row["lon"]
                let id: Int64 = row["id"]
                try db.execute(sql: "INSERT OR REPLACE INTO amenities_idx (id, minLat, maxLat, minLon, maxLon) VALUES (?, ?, ?, ?, ?)", arguments: [id, lat, lat, lon, lon])
            }
            if let bundledVersion {
                try db.execute(sql: "INSERT INTO kv (key, value) VALUES ('bundle_version', ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", arguments: [bundledVersion])
            }
        }
    }

    private func seedFallbackDistricts() throws {
        let existing = try db.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM areas") ?? 0 }
        guard existing == 0 else { return }
        let districts: [(String, String, String)] = [
            ("CW", "Central and Western", "中西區"), ("WC", "Wan Chai", "灣仔"), ("E", "Eastern", "東區"),
            ("S", "Southern", "南區"), ("YTM", "Yau Tsim Mong", "油尖旺"), ("SSP", "Sham Shui Po", "深水埗"),
            ("KC", "Kowloon City", "九龍城"), ("WTS", "Wong Tai Sin", "黃大仙"), ("KT", "Kwun Tong", "觀塘"),
            ("KTS", "Kwai Tsing", "葵青"), ("TW", "Tsuen Wan", "荃灣"), ("TM", "Tuen Mun", "屯門"),
            ("YL", "Yuen Long", "元朗"), ("N", "North", "北區"), ("TP", "Tai Po", "大埔"),
            ("ST", "Sha Tin", "沙田"), ("SK", "Sai Kung", "西貢"), ("IS", "Islands", "離島"),
        ]
        try db.write { db in
            for (index, district) in districts.enumerated() {
                let id = "district-\(district.0)"
                try db.execute(sql: """
                    INSERT INTO areas (id, kind, parent_id, code, name_en, name_zh, geom_json, cell_count, version)
                    VALUES (?, 'district', NULL, ?, ?, ?, '[]', 1000, 1)
                    """, arguments: [id, district.0, district.1, district.2])
                _ = index
            }
        }
        let samples = [
            Amenity(id: 1, externalID: "seed-toilet-central", kind: .toilet, nameEn: "Star Ferry Public Toilet", nameZh: "天星碼頭公廁", addressEn: "Central", latitude: 22.2868, longitude: 114.1610, districtCode: "CW", openingHours: "24 hours", sourceName: "Seed"),
            Amenity(id: 2, externalID: "seed-mall-ifc", kind: .airConditioned, nameEn: "IFC Mall", nameZh: "國際金融中心商場", addressEn: "8 Finance Street", latitude: 22.2850, longitude: 114.1580, districtCode: "CW", openingHours: "10:00–22:00", sourceName: "Curated"),
            Amenity(id: 3, externalID: "seed-seat-tst", kind: .seating, nameEn: "Tsim Sha Tsui Promenade", nameZh: "尖沙咀海濱花園", addressEn: "Tsim Sha Tsui", latitude: 22.2930, longitude: 114.1740, districtCode: "YTM", sourceName: "Curated"),
        ]
        try upsertAmenities(samples)
    }
}
