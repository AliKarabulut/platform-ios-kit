import XCTest
// The kit compiles inside each app's module; every app's unit-test target aliases that module as
// `AppHost` (`-module-alias AppHost=<App>`), so these files never name a product.
@testable import AppHost

final class SocketIOCodecTests: XCTestCase {
    func testEndpointUsesTheWebSocketSchemeOfTheOrigin() throws {
        let secure = try XCTUnwrap(SocketIOCodec.endpoint(origin: XCTUnwrap(URL(string: "https://api.example.test"))))
        XCTAssertEqual(secure.absoluteString, "wss://api.example.test/socket.io/?EIO=4&transport=websocket")
        let local = try XCTUnwrap(SocketIOCodec.endpoint(origin: XCTUnwrap(URL(string: "http://localhost:3200"))))
        XCTAssertEqual(local.scheme, "ws")
        XCTAssertNil(SocketIOCodec.endpoint(origin: try XCTUnwrap(URL(string: "ftp://example.test"))))
    }

    func testOutboundPacketsCarryTheNamespaceAndAckID() {
        XCTAssertEqual(SocketIOCodec.connect(namespace: "/app", auth: .object([:])), "40/app,{}")
        XCTAssertEqual(SocketIOCodec.disconnect(namespace: "/app"), "41/app,")
        XCTAssertEqual(
            SocketIOCodec.event(namespace: "/app", name: "ping", payload: .object([:]), ackID: 7),
            #"42/app,7["ping",{}]"#
        )
    }

    func testInboundFramesDecode() {
        XCTAssertEqual(
            SocketIOCodec.decode(#"0{"sid":"s","pingInterval":25000,"pingTimeout":20000}"#),
            .open(.init(sid: "s", pingInterval: .milliseconds(25_000), pingTimeout: .milliseconds(20_000)))
        )
        XCTAssertEqual(SocketIOCodec.decode("2"), .ping)
        XCTAssertEqual(SocketIOCodec.decode(#"40/app,{"sid":"x"}"#), .connected(namespace: "/app"))
        XCTAssertEqual(
            SocketIOCodec.decode(#"42/app,["game:phase",{"a":1}]"#),
            .event(namespace: "/app", name: "game:phase", payload: .object(["a": .integer(1)]), ackID: nil)
        )
        XCTAssertEqual(SocketIOCodec.decode(#"43/app,3[{"ok":true}]"#), .ack(namespace: "/app", id: 3, payload: .object(["ok": .bool(true)])))
        XCTAssertNil(SocketIOCodec.decode(""))
    }
}
