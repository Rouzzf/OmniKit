import Foundation

public struct MockPersonRecord: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let name: String
    public let englishName: String
    public let phone: String
    public let email: String
    public let idCard: String
    public let bankCard: String
    public let ipv4: String
    public let macAddress: String
    public let birthDate: String
    public let company: String
    public let address: String
}

/// Deterministic / random QA mock data generator with valid GB 11643-1999 ID card & Luhn bank card checksums.
public enum MockDataEngine {
    private struct SplitMix64: RandomNumberGenerator {
        private var state: UInt64
        init(seed: UInt64) { self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    private enum AnyRNG {
        case seeded(SplitMix64)
        case system(SystemRandomNumberGenerator)

        mutating func nextInt(_ range: ClosedRange<Int>) -> Int {
            switch self {
            case .seeded(var g):
                let val = Int.random(in: range, using: &g)
                self = .seeded(g)
                return val
            case .system(var g):
                let val = Int.random(in: range, using: &g)
                self = .system(g)
                return val
            }
        }

        mutating func nextElement<T>(_ array: [T]) -> T {
            let idx = nextInt(0...(array.count - 1))
            return array[idx]
        }
    }

    private static let surnames = [
        "陈", "林", "张", "李", "王", "刘", "黄", "周", "吴", "徐",
        "孙", "胡", "朱", "高", "何", "郭", "马", "罗", "梁", "宋"
    ]
    private static let givenNames = [
        "子涵", "宇航", "思琪", "浩然", "雨桐", "梓轩", "一诺", "欣怡", "嘉豪", "若汐",
        "明哲", "文博", "诗涵", "俊杰", "清妍", "泽宇", "安琪", "晨曦", "知行", "致远"
    ]
    private static let enFirstNames = [
        "Alex", "Sophia", "Ethan", "Mia", "Lucas", "Olivia", "Liam", "Chloe",
        "Noah", "Emma", "Mason", "Aria", "Leo", "Grace", "Daniel", "Luna"
    ]
    private static let enLastNames = [
        "Chen", "Lin", "Zhang", "Wang", "Liu", "Zhou", "Wu", "Xu",
        "Morgan", "Bennett", "Parker", "Hayes", "Brooks", "Reed"
    ]
    private static let emailDomains = ["example.com", "testmail.dev", "omnikit.local", "qa-sandbox.org", "demo.cn"]
    private static let mobilePrefixes = ["138", "139", "150", "158", "176", "186", "188", "199", "135", "181"]
    private static let regionCodes = [
        ("110101", "北京市东城区"),
        ("310101", "上海市黄浦区"),
        ("440304", "广东省深圳市福田区"),
        ("330106", "浙江省杭州市西湖区"),
        ("510107", "四川省成都市武侯区"),
        ("320102", "江苏省南京市玄武区"),
        ("420106", "湖北省武汉市武昌区"),
        ("610113", "陕西省西安市雁塔区")
    ]
    private static let streetNames = [
        "中山路", "建国大道", "科技园南路", "天府二街", "西溪路", "高新一路", "光谷大道", "滨海西路"
    ]
    private static let companies = [
        "星澜科技有限公司", "极光云智研发中心", "云杉数据服务有限公司", "墨客互动实验室",
        "凌霄网络技术有限公司", "远景软件测试中心", "量子矩阵信息技术有限公司"
    ]

    public static func generateRecord(seed: UInt64? = nil) -> MockPersonRecord {
        generateRecords(count: 1, seed: seed)[0]
    }

    public static func generateRecords(count: Int, seed: UInt64? = nil) -> [MockPersonRecord] {
        let clamped = max(1, min(200, count))
        var rng: AnyRNG = seed.map { .seeded(SplitMix64(seed: $0)) } ?? .system(SystemRandomNumberGenerator())
        var result: [MockPersonRecord] = []
        result.reserveCapacity(clamped)

        for _ in 0..<clamped {
            let surname = rng.nextElement(surnames)
            let given = rng.nextElement(givenNames)
            let name = surname + given
            let enFirst = rng.nextElement(enFirstNames)
            let enLast = rng.nextElement(enLastNames)
            let enName = "\(enFirst) \(enLast)"

            let prefix = rng.nextElement(mobilePrefixes)
            let tailDigits = (0..<8).map { _ in String(rng.nextInt(0...9)) }.joined()
            let phone = prefix + tailDigits

            let emailSuffix = rng.nextInt(10...999)
            let email = "\(enFirst.lowercased()).\(enLast.lowercased())\(emailSuffix)@\(rng.nextElement(emailDomains))"

            let region = rng.nextElement(regionCodes)
            let year = rng.nextInt(1975...2002)
            let month = rng.nextInt(1...12)
            let day = rng.nextInt(1...28)
            let birthCompact = String(format: "%04d%02d%02d", year, month, day)
            let birthFormatted = String(format: "%04d-%02d-%02d", year, month, day)
            let seq = String(format: "%03d", rng.nextInt(1...998))
            let id17 = region.0 + birthCompact + seq
            let idCard = id17 + chineseIDCheckDigit(for17: id17)

            let useVisa = rng.nextInt(0...1) == 1
            let binPrefix = useVisa ? "4532" : "622202"
            let bodyLength = useVisa ? 11 : 12
            let cardPrefix = binPrefix + (0..<bodyLength).map { _ in String(rng.nextInt(0...9)) }.joined()
            let bankCard = cardPrefix + String(luhnCheckDigit(for: cardPrefix))

            let ipv4 = "\(rng.nextInt(10...223)).\(rng.nextInt(0...255)).\(rng.nextInt(0...255)).\(rng.nextInt(1...254))"
            let macAddress = (0..<6).map { idx in
                var byte = rng.nextInt(0...255)
                if idx == 0 { byte = (byte & 0xFE) | 0x02 } // locally administered unicast
                return String(format: "%02X", byte)
            }.joined(separator: ":")

            let street = rng.nextElement(streetNames)
            let building = rng.nextInt(10...999)
            let room = rng.nextInt(101...2809)
            let address = "\(region.1)\(street)\(building)号\(room)室"
            let company = rng.nextElement(companies)

            let recordUUID: UUID
            if seed != nil {
                var bytes: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
                withUnsafeMutableBytes(of: &bytes) { buf in
                    for i in 0..<16 {
                        buf[i] = UInt8(rng.nextInt(0...255))
                    }
                    buf[6] = (buf[6] & 0x0F) | 0x40
                    buf[8] = (buf[8] & 0x3F) | 0x80
                }
                recordUUID = UUID(uuid: bytes)
            } else {
                recordUUID = UUID()
            }

            result.append(MockPersonRecord(
                id: recordUUID,
                name: name,
                englishName: enName,
                phone: phone,
                email: email,
                idCard: idCard,
                bankCard: bankCard,
                ipv4: ipv4,
                macAddress: macAddress,
                birthDate: birthFormatted,
                company: company,
                address: address
            ))
        }
        return result
    }

    // MARK: - Checksum Implementations & Validators

    private static let idWeights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
    private static let idVerifyTable = ["1", "0", "X", "9", "8", "7", "6", "5", "4", "3", "2"]

    private static func chineseIDCheckDigit(for17 prefix17: String) -> String {
        let digits = prefix17.compactMap { Int(String($0)) }
        guard digits.count == 17 else { return "0" }
        var sum = 0
        for i in 0..<17 {
            sum += digits[i] * idWeights[i]
        }
        return idVerifyTable[sum % 11]
    }

    /// Validates an 18-digit Chinese resident ID against GB 11643-1999 check digit rules.
    public static func isValidChineseIDCard(_ idCard: String) -> Bool {
        let upper = idCard.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard upper.count == 18 else { return false }
        let prefix17 = String(upper.prefix(17))
        guard prefix17.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        let expected = chineseIDCheckDigit(for17: prefix17)
        return String(upper.suffix(1)) == expected
    }

    private static func luhnCheckDigit(for prefixDigits: String) -> Int {
        let digits = prefixDigits.compactMap { Int(String($0)) }
        var sum = 0
        for (offset, d) in digits.reversed().enumerated() {
            if offset % 2 == 0 {
                let doubled = d * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += d
            }
        }
        return (10 - (sum % 10)) % 10
    }

    /// Validates a numeric bank card string using the Luhn mod-10 checksum.
    public static func isValidLuhn(_ cardNumber: String) -> Bool {
        let digits = cardNumber.filter(\.isNumber).compactMap { Int(String($0)) }
        guard digits.count >= 12 else { return false }
        var sum = 0
        for (offset, d) in digits.reversed().enumerated() {
            if offset % 2 == 1 {
                let doubled = d * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += d
            }
        }
        return sum % 10 == 0
    }

    // MARK: - Exporters

    public static func exportJSON(records: [MockPersonRecord]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(records),
              let raw = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return (try? DevToolsEngine.formatJSON(raw, indentSpaces: 2, sortedKeys: true)) ?? raw
    }

    public static func exportCSV(records: [MockPersonRecord]) -> String {
        let header = "id,name,englishName,phone,email,idCard,bankCard,ipv4,macAddress,birthDate,company,address"
        let rows = records.map { r in
            [
                r.id.uuidString,
                r.name,
                r.englishName,
                r.phone,
                r.email,
                r.idCard,
                r.bankCard,
                r.ipv4,
                r.macAddress,
                r.birthDate,
                r.company,
                r.address
            ].map(csvEscape).joined(separator: ",")
        }
        return ([header] + rows).joined(separator: "\n")
    }

    private static func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
