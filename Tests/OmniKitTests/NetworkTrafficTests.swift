import Foundation
import XCTest
@testable import OmniKitCore

final class NetworkTrafficTests: XCTestCase {
    func testInterfaceClassification() {
        XCTAssertEqual(NetworkTrafficSampler.classifyInterface("en0"), .wifi)
        XCTAssertEqual(NetworkTrafficSampler.classifyInterface("en4"), .ethernet)
        XCTAssertEqual(NetworkTrafficSampler.classifyInterface("utun2"), .vpn)
        XCTAssertEqual(NetworkTrafficSampler.classifyInterface("lo0"), .loopback)
    }

    func testParseNettopOutput() {
        let sampleCSV = """
        time,interface,bytes_in,bytes_out,
        17:00:00.123,Google Chrome Helper.4521,1048576,262144,
        17:00:00.123,curl.9001,2048,512,
        """
        let samples = NetworkTrafficSampler.parseNettopOutput(sampleCSV)
        XCTAssertEqual(samples.count, 2)
        XCTAssertEqual(samples[0].pid, 4521)
        XCTAssertEqual(samples[0].processName, "Google Chrome Helper")
        XCTAssertEqual(samples[0].bytesIn, 1_048_576)
        XCTAssertEqual(samples[0].bytesOut, 262_144)
        XCTAssertEqual(samples[1].pid, 9001)
    }

    func testParseEstablishedConnectionsAndMerge() {
        let lsofText = """
        COMMAND   PID   USER   FD   TYPE DEVICE SIZE/OFF NODE NAME
        curl     9001 demo   5u  IPv4 0x1111      0t0  TCP 192.168.1.10:52301->93.184.216.34:443 (ESTABLISHED)
        node     7777 demo   9u  IPv4 0x2222      0t0  TCP 127.0.0.1:50000->127.0.0.1:3000 (ESTABLISHED)
        """
        let conns = NetworkTrafficSampler.parseEstablishedConnections(lsofText)
        XCTAssertEqual(conns.count, 2)
        XCTAssertEqual(conns[0].processName, "curl")
        XCTAssertEqual(conns[0].remoteEndpoint, "93.184.216.34:443")

        let sampler = NetworkTrafficSampler()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let merged1 = sampler.mergeProcessTraffic(
            nettopSamples: [NetworkTrafficSampler.RawNettopSample(pid: 9001, processName: "curl", bytesIn: 1000, bytesOut: 500)],
            connections: conns,
            now: t0
        )
        XCTAssertEqual(merged1.count, 2) // curl + fallback node from lsof
        XCTAssertEqual(merged1.first(where: { $0.pid == 9001 })?.connectionCount, 1)

        let merged2 = sampler.mergeProcessTraffic(
            nettopSamples: [NetworkTrafficSampler.RawNettopSample(pid: 9001, processName: "curl", bytesIn: 3000, bytesOut: 1500)],
            connections: conns,
            now: t0.addingTimeInterval(2.0)
        )
        let curlProc = merged2.first(where: { $0.pid == 9001 })
        XCTAssertEqual(curlProc?.downloadBps ?? 0, 1000, accuracy: 0.1)
        XCTAssertEqual(curlProc?.uploadBps ?? 0, 500, accuracy: 0.1)
    }
}
